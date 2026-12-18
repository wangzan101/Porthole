import Foundation
import PortholeCore

/// 鸿蒙手机的输入注入。
/// - 触摸：agent 的 `Gestures.touchDown/Move/Up`（每次 2–5 ms）。
/// - 滚轮：`Driver.mouseScroll`。`Gestures` 里的 Axis* 只会被当成鼠标悬停，页面不动。
/// - 键盘按键：agent 的 `Driver.triggerKey` / `triggerCombineKeys`，每键约 110 ms；agent 不可用时退回 `uinput -K`（走 hdc shell，约 310 ms）。
/// - 导航键：`uinput -K`，一次命令一个完整按键。
/// - 文字：`uitest uiInput text`（经手机剪贴板，每段约 1.1 秒），用于 ⌘V 粘贴和 Mac 输入法上屏的中文；连续上屏的文字合并成一段发。
extension HosConnectionManager {
    // MARK: 坐标

    /// 视频坐标 → 手机物理像素（触摸坐标要用物理屏幕尺寸，而不是编码后的视频尺寸）。
    private func physical(x: Int, y: Int, videoWidth: Int, videoHeight: Int) -> (Int, Int)? {
        guard let s = screenSize, videoWidth > 0, videoHeight > 0 else { return nil }
        let px = min(s.width - 1, max(0, x * s.width / videoWidth))
        let py = min(s.height - 1, max(0, y * s.height / videoHeight))
        return (px, py)
    }

    // MARK: 触摸

    func touch(action: UInt8, x: Int, y: Int, videoWidth: Int, videoHeight: Int) {
        guard let (px, py) = physical(x: x, y: y, videoWidth: videoWidth, videoHeight: videoHeight) else { return }
        switch action {
        case AMOTION_DOWN:
            closeTextBatch()
            agentQueue.async { [self] in agentSend(HosAgentRequest.gesture("touchDown", x: px, y: py)) }
        case AMOTION_MOVE:
            lock.lock()
            pendingMove = (px, py)
            let schedule = !moveScheduled
            moveScheduled = true
            lock.unlock()
            if schedule { agentQueue.async { [self] in flushMove() } }
        default:
            lock.lock(); pendingMove = nil; lock.unlock()
            agentQueue.async { [self] in agentSend(HosAgentRequest.gesture("touchUp", x: px, y: py)) }
        }
    }

    private func flushMove() {
        lock.lock()
        let move = pendingMove
        pendingMove = nil
        moveScheduled = false
        lock.unlock()
        if let move { agentSend(HosAgentRequest.gesture("touchMove", x: move.x, y: move.y)) }
    }

    // MARK: 滚轮

    /// vscroll 是 scrcpy 的约定（[-1, 1]，正数 = 往上滚）。攒成整格再发。
    func scroll(x: Int, y: Int, videoWidth: Int, videoHeight: Int, vscroll: Float) {
        guard let (px, py) = physical(x: x, y: y, videoWidth: videoWidth, videoHeight: videoHeight) else { return }
        lock.lock()
        let ticks = scrollAccumulator.add(vscroll: vscroll)
        guard ticks != 0 else { lock.unlock(); return }
        pendingTicks = max(-30, min(30, pendingTicks + ticks))
        scrollPoint = (px, py)
        let schedule = !scrollScheduled
        scrollScheduled = true
        lock.unlock()
        if schedule { agentQueue.async { [self] in flushScroll() } }
    }

    private func flushScroll() {
        lock.lock()
        let ticks = pendingTicks
        let point = scrollPoint
        pendingTicks = 0
        scrollScheduled = false
        lock.unlock()
        guard ticks != 0, ensureDriver() else { return }
        agentSend(HosAgentRequest.mouseScroll(x: point.x, y: point.y, down: ticks > 0, ticks: abs(ticks)))
    }

    /// `Driver.mouseScroll` 要先 `Driver.create` 拿到对象引用。
    private func ensureDriver() -> Bool {
        agentLock.lock(); let ready = driverReady; agentLock.unlock()
        if ready { return true }
        guard let reply = agentCall(HosAgentRequest.createDriver()), HosAgentReply.exception(reply) == nil else { return false }
        agentLock.lock(); driverReady = true; agentLock.unlock()
        return true
    }

    // MARK: 发 agent 请求（连接断了就悄悄重连，最多每 2 秒一次）

    private func agentSend(_ request: Data) {
        agentLock.lock(); let connected = agentFd >= 0; agentLock.unlock()
        if !connected {
            guard !isStopped(), Date().timeIntervalSince(lastAgentRetry) > 2 else { return }
            lastAgentRetry = Date()
            do { try setUpAgent() } catch { print("[hos] 控制通道重连失败：\((error as? HosError)?.message ?? "\(error)")"); return }
        }
        _ = agentCall(request)
    }

    // MARK: 按键与文字

    /// 返回 / 主页 / 多任务（HarmonyKeymap.back 等）。
    func pressNav(_ code: Int) {
        closeTextBatch()
        enqueueShell("uinput " + HarmonyKeymap.uinputPress(code).joined(separator: " "))
    }

    /// 一次键盘按键（只在按下时发，系统自动重复会再来一次）。⌘ 当 Ctrl 发。
    func pressKey(hidUsage: UInt8, control: Bool, shift: Bool, option: Bool, command: Bool) {
        guard let code = HarmonyKeymap.keycode(forHidUsage: hidUsage) else { return }
        closeTextBatch()
        let mods = HarmonyKeymap.modifierKeycodes(control: control, shift: shift, option: option, command: command)
        let fallback = "uinput " + HarmonyKeymap.uinputPress(code, modifiers: mods).joined(separator: " ")
        guard let request = HosAgentRequest.triggerKey(code, modifiers: mods) else { enqueueShell(fallback); return }
        lock.lock()
        guard pendingKeys < 8 else { lock.unlock(); return } // 手机跟不上，丢掉自动重复多出来的键
        pendingKeys += 1
        lock.unlock()
        agentQueue.async { [self] in
            defer { lock.lock(); pendingKeys -= 1; lock.unlock() }
            if ensureDriver(), let reply = agentCall(request), HosAgentReply.exception(reply) == nil { return }
            enqueueShell(fallback) // agent 不可用时退回 uinput
        }
    }

    /// 把一段文字输入到手机当前焦点（⌘V 粘贴、Mac 输入法上屏的中文）。
    /// 和按键走同一个串行队列，保证「先上屏的中文、后敲的英文」顺序不乱。上一段还在发时，新文字合进下一段一起发。
    func typeText(_ text: String) {
        guard !text.isEmpty else { return }
        lock.lock()
        var schedule = false
        if textBatchOpen, !textBatches.isEmpty {
            textBatches[textBatches.count - 1] += text
        } else {
            textBatches.append(text)
            textBatchOpen = true
            schedule = true
        }
        let shown = inFlightText + textBatches.joined()
        lock.unlock()
        onPendingText?(shown)
        if schedule { agentQueue.async { [self] in flushText() } }
    }

    private func flushText() {
        lock.lock()
        guard !textBatches.isEmpty else { lock.unlock(); return }
        let text = textBatches.removeFirst()
        if textBatches.isEmpty { textBatchOpen = false } // 这段已经开始发，之后的文字另起一段
        inFlightText = text
        lock.unlock()
        if let command = HosShell.textInputCommand(text) { _ = Hdc.shell(serial, command, timeout: 20) }
        lock.lock()
        inFlightText = ""
        let shown = textBatches.joined()
        lock.unlock()
        onPendingText?(shown)
    }

    /// 按键 / 触摸之前调用：之后上屏的文字另起一段，不和前面那段合并（否则会跑到这个键前面）。
    private func closeTextBatch() {
        lock.lock(); textBatchOpen = false; lock.unlock()
    }

    private func enqueueShell(_ command: String) {
        lock.lock()
        if pendingShell.count < 200 { pendingShell.append(command) }
        let start = !shellWorkerBusy
        shellWorkerBusy = true
        lock.unlock()
        if start { keyQueue.async { [self] in drainShell() } }
    }

    private func drainShell() {
        while true {
            lock.lock()
            let batch = pendingShell
            pendingShell.removeAll()
            if batch.isEmpty { shellWorkerBusy = false; lock.unlock(); return }
            lock.unlock()
            _ = Hdc.shell(serial, batch.joined(separator: "; "), timeout: 20)
        }
    }
}
