import AppKit
import CoreVideo
import Darwin
import PortholeCore

/// 一台设备的镜像会话：连接（后台重连循环）+ 解码 + 输入转发 + 窗口。
/// 生命周期 = 镜像窗口的生命周期：关窗口即断开。
/// UI 相关成员只在主线程访问；后台线程只碰 decoder 与局部捕获的 ConnectionManager。
final class MirrorSession: @unchecked Sendable {
    let device: Device

    /// 状态变化（主线程）。
    @MainActor var onStateChange: ((ConnectionState) -> Void)?
    /// 会话结束（窗口已关闭，主线程）。
    @MainActor var onEnded: (() -> Void)?
    /// 手机剪贴板有新内容（主线程）。
    @MainActor var onDeviceClipboard: ((String) -> Void)?
    /// 镜像窗口成为焦点（主线程）。
    @MainActor var onFocus: (() -> Void)?
    /// 点了标题栏的 ⚙️（主线程）。
    @MainActor var onOpenSettings: (() -> Void)?

    @MainActor private(set) var state: ConnectionState = .connecting(.pushingServer)
    @MainActor private(set) var windowController: MirrorWindowController!

    /// 当前连接（主线程读写；重试时换新实例）。
    @MainActor private var connection: ConnectionManager?
    /// 鸿蒙设备用这个连接（此时 `connection` 为 nil）。
    @MainActor private var hosConnection: HosConnectionManager?
    /// 当前这条鸿蒙视频流收到的包数（frameLock 保护）。
    private var hosPackets = 0
    private let decoder = VideoDecoder()
    /// renderer 本身线程安全（setFrame 加锁），初始化后不变，可在解码线程直接用。
    private let renderer: MetalRenderer

    /// 最新解码帧（任意线程），控制台缩略图用。
    var latestFrame: CVPixelBuffer? { renderer.latestFrame() }

    /// 是否在等第一帧（解码线程与读流线程共用，加锁）。
    private let frameLock = NSLock()
    private var awaitingFirstFrame = true
    /// 鸿蒙：开窗时没有型号（比如从离线的 USB 行开始镜像），连上后读过一次型号补标题了没有（frameLock 保护）。
    private var titleLookedUp = false

    @MainActor private var hidKeyboard = HidKeyboard()
    /// SDK 键盘模式下还按着的 AKEYCODE，失焦时要补发抬起，否则手机以为键一直按着。
    @MainActor private var pressedKeycodes: Set<UInt32> = []
    @MainActor private var currentModifiers: UInt8 = 0
    @MainActor private var clipboardSequence: UInt64 = 0
    @MainActor private var ended = false

    @MainActor
    init(device: Device, cascadeIndex: Int = 0) {
        self.device = device
        let wc = MirrorWindowController(serial: device.serial, title: device.displayName, cascadeIndex: cascadeIndex)
        windowController = wc
        renderer = wc.renderer
        wireUI()
        decoder.onFrame = { [weak self] pb in self?.handleDecodedFrame(pb) }
    }

    // MARK: - 生命周期

    /// 显示窗口并开始连接。
    @MainActor
    func start() {
        windowController.showWindow(nil)
        windowController.window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        apply(.connecting(.pushingServer))
        startConnection()
    }

    /// 失败后重试：起一个新的重连循环。
    @MainActor
    func retry() {
        guard case .failed = state else { return }
        apply(.connecting(.pushingServer))
        startConnection()
    }

    /// 断流重连（改了编码设置后调用，下次连接用新参数）。
    @MainActor
    func reconnect() {
        if case .failed = state { retry(); return }
        connection?.disconnect()
        hosConnection?.disconnect()
    }

    /// 断开并关闭窗口（会触发 onEnded）。
    @MainActor
    func close() {
        windowController.close()
    }

    /// 退出 App 时：停止并同步清理手机端 server。
    @MainActor
    func terminate() {
        if let hos = hosConnection { hos.stop(); hos.cleanup() }
        guard let conn = connection else { return }
        conn.stop()
        conn.cleanup()
    }

    /// 有新版本时在标题栏 ⚙️ 上显示小圆点。
    @MainActor
    func setUpdateBadge(_ shown: Bool) {
        windowController.navBar.showsUpdateBadge = shown
    }

    /// 窗口当前是否为键盘焦点。
    @MainActor var isKey: Bool { windowController.window?.isKeyWindow == true }

    @MainActor
    func showWindow() {
        windowController.window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    @MainActor
    private func startConnection() {
        if device.isHarmony { startHarmonyConnection(); return }
        let conn = ConnectionManager(serial: device.serial)
        conn.onState = { [weak self] s in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.connectionDidReport(s, from: conn) } }
        }
        conn.onDeviceClipboard = { [weak self] text in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.onDeviceClipboard?(text) } }
        }
        connection = conn
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            conn.run { fd in self?.videoLoop(fd: fd) ?? .noData }
        }
    }

    /// 鸿蒙：hdc + uitest 投屏组件，视频是 gRPC 流里的 H.264 包（见 HosConnectionManager）。
    @MainActor
    private func startHarmonyConnection() {
        let conn = HosConnectionManager(serial: device.serial)
        conn.onState = { [weak self] s in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.connectionDidReport(s, from: conn) } }
        }
        conn.onPendingText = { [weak self] text in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.windowController?.mirrorView.setPendingText(text) } }
        }
        hosConnection = conn
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            conn.run(onStreamStart: { [weak self] in self?.hosStreamStarted(route: conn.serial) },
                     onPacket: { [weak self] p in self?.hosPacket(p) },
                     streamResult: { [weak self] in self?.hosStreamResult() ?? .noData })
        }
    }

    private func hosStreamStarted(route: String) {
        decoder.reset()
        decoder.codec = .h264 // 鸿蒙的投屏组件只出 H.264
        frameLock.lock()
        awaitingFirstFrame = true; hosPackets = 0
        let lookUp = !titleLookedUp && (device.model ?? "").isEmpty
        if lookUp { titleLookedUp = true }
        frameLock.unlock()
        if lookUp { lookUpHarmonyTitle(route: route) }
    }

    /// 在这次走的线路上读型号，读到就更新窗口标题（后台读，不耽误出画面）。
    private func lookUpHarmonyTitle(route: String) {
        DispatchQueue.global(qos: .utility).async { [weak self] in
            guard let name = HarmonyTracker.readModel(serial: route) else { return }
            DispatchQueue.main.async { [weak self] in
                MainActor.assumeIsolated {
                    guard let self, !self.ended else { return }
                    self.windowController.setTitle(name)
                }
            }
        }
    }

    private func hosPacket(_ packet: HosCastPacket) {
        frameLock.lock(); hosPackets += 1; frameLock.unlock()
        decoder.feed(packet.data, isConfig: packet.isConfig)
    }

    private func hosStreamResult() -> ConnectionManager.VideoResult {
        frameLock.lock()
        let gotFrame = !awaitingFirstFrame
        let packets = hosPackets
        frameLock.unlock()
        if gotFrame { return .streamed }
        return packets == 0 ? .noData : .undecodable
    }

    @MainActor
    private func handleWindowClosed() {
        guard !ended else { return }
        ended = true
        connection?.stop() // 循环线程收尾时会 cleanup（reverse / pkill）
        hosConnection?.stop() // 同上（杀投屏进程、拆转发）
        apply(.stopped)
        onEnded?()
    }

    // MARK: - 状态

    @MainActor
    private func connectionDidReport(_ s: ConnectionState, from conn: AnyObject) {
        guard conn === connection || conn === hosConnection, !ended else { return } // 旧连接的迟到消息
        if case .connecting = s, state == .streaming { return }
        apply(s)
    }

    @MainActor
    private func apply(_ s: ConnectionState) {
        guard s != state else { return }
        state = s
        print("[session] \(device.serial) → \(s)")
        windowController.show(state: s)
        onStateChange?(s)
    }

    // MARK: - 视频流（后台线程）

    private func handleDecodedFrame(_ pb: CVPixelBuffer) {
        renderer.setFrame(pb)
        let w = decoder.videoWidth, h = decoder.videoHeight
        frameLock.lock()
        let first = awaitingFirstFrame
        awaitingFirstFrame = false
        frameLock.unlock()
        DispatchQueue.main.async { [weak self] in
            MainActor.assumeIsolated {
                guard let self, !self.ended else { return }
                self.windowController.setVideoSize(width: w, height: h)
                if first {
                    self.apply(.streaming)
                    // 每次连上（含断线重连）手机屏幕都是亮的，开了息屏镜像就再关一次。
                    if AppPreferences.screenOffWhileMirroring { self.setPhoneScreen(on: false) }
                }
            }
        }
    }

    /// 读视频流直到断开；返回是否出过画面 / 没收到数据 / 收到但解不了（用于给出准确的失败原因）。
    private func videoLoop(fd: Int32) -> ConnectionManager.VideoResult {
        decoder.reset()
        frameLock.lock(); awaitingFirstFrame = true; frameLock.unlock()

        var nameBuf = [UInt8](repeating: 0, count: 64)
        guard ConnectionManager.readAll(fd, &nameBuf, 64) else { return .noData }
        let name = String(bytes: nameBuf.prefix { $0 != 0 }, encoding: .utf8) ?? ""
        if !name.isEmpty {
            DispatchQueue.main.async { [weak self] in
                MainActor.assumeIsolated { self?.windowController.setTitle(name) }
            }
        }

        guard let codec = ConnectionManager.readU32(fd) else { return .noData }
        decoder.codec = (codec == 0x68323635) ? .h265 : .h264

        // 首帧看门狗：10 秒内解不出画面就判失败（收不到数据靠 recv 超时，收到但解不了靠计时）。
        // 出画面后取消超时，因为静止画面时 server 可能很久不发包。
        var tv = timeval(tv_sec: 10, tv_usec: 0)
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
        let started = Date()
        var watchdogArmed = true

        var header = [UInt8](repeating: 0, count: 12)
        var frameCount = 0
        while ConnectionManager.readAll(fd, &header, 12) {
            if watchdogArmed {
                frameLock.lock(); let gotFrame = !awaitingFirstFrame; frameLock.unlock()
                if gotFrame {
                    watchdogArmed = false
                    var off = timeval(tv_sec: 0, tv_usec: 0)
                    setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &off, socklen_t(MemoryLayout<timeval>.size))
                } else if Date().timeIntervalSince(started) > 10 {
                    print("[video] 10 秒内未解出画面，放弃本次连接")
                    break
                }
            }
            guard let fh = VideoStreamParser.parseFrameHeader(header) else { break }
            if fh.kind == .session { continue }
            guard fh.size > 0, fh.size < 4_000_000 else { break }
            var payload = [UInt8](repeating: 0, count: fh.size)
            guard ConnectionManager.readAll(fd, &payload, fh.size) else { break }
            decoder.feed(payload, isConfig: fh.isConfig)
            frameCount += 1
        }
        frameLock.lock(); let gotFrame = !awaitingFirstFrame; frameLock.unlock()
        print("[video] 流结束, 共 \(frameCount) 包, 出画面=\(gotFrame)")
        if gotFrame { return .streamed }
        return frameCount == 0 ? .noData : .undecodable
    }

    // MARK: - 输入

    @MainActor
    private func wireUI() {
        let wc = windowController!
        wc.onClose = { [weak self] in self?.handleWindowClosed() }
        wc.onResignKey = { [weak self] in self?.releaseAllKeys() }
        wc.onBecomeKey = { [weak self] in self?.onFocus?() }
        wc.overlay.onRetry = { [weak self] in self?.retry() }
        wc.overlay.onDisconnect = { [weak self] in self?.close() }
        wc.navBar.onBack = { [weak self] in self?.sendAndroidKey(KeycodeMap.back) }
        wc.navBar.onHome = { [weak self] in self?.sendAndroidKey(KeycodeMap.home) }
        wc.navBar.onRecents = { [weak self] in self?.sendAndroidKey(KeycodeMap.appSwitch) }
        wc.navBar.onSettings = { [weak self] in self?.onOpenSettings?() }
        wc.mirrorView.onTouch = { [weak self] action, point in self?.handleTouch(action: action, point: point) }
        wc.mirrorView.onScroll = { [weak self] point, v, h in self?.handleScroll(point: point, vscroll: v, hscroll: h) }
        wc.mirrorView.swipeAsTouch = device.isHarmony // 鸿蒙：双指横滑转成触摸拖动，才能翻页
        wc.mirrorView.textInputEnabled = device.isHarmony // 鸿蒙：中文用 Mac 输入法选字，上屏后整段发到手机
        wc.mirrorView.onText = { [weak self] text in self?.hosConnection?.typeText(text) }
        wc.mirrorView.onKey = { [weak self] keyCode, modifiers, isDown in
            self?.handleKey(keyCode: keyCode, modifiers: modifiers, isDown: isDown)
        }
        wc.mirrorView.onFlagsChanged = { [weak self] modifiers in self?.handleFlagsChanged(modifiers) }
        wc.mirrorView.onNavKey = { [weak self] keycode in self?.sendAndroidKey(keycode) }
    }

    @MainActor
    private func send(_ bytes: [UInt8]) {
        connection?.send(bytes)
    }

    /// Mac 剪贴板 → 手机。
    @MainActor
    func sendClipboard(_ text: String) {
        guard !device.isHarmony else { return } // 鸿蒙没有剪贴板通道，⌘V 时直接把文字输入到手机
        clipboardSequence += 1
        send(ControlMessage.setClipboard(sequence: clipboardSequence, text: text, paste: false))
    }

    /// 开关手机屏幕（息屏镜像）。只在出画面后有效；停止镜像时手机端会自己把屏幕恢复点亮。
    @MainActor
    func setPhoneScreen(on: Bool) {
        guard state == .streaming, !device.isHarmony else { return }
        send(ControlMessage.setDisplayPower(on: on))
    }

    /// 发送一个 Android 系统键（返回/主页/多任务等），按下 + 抬起。
    @MainActor
    func sendAndroidKey(_ keycode: UInt32) {
        if device.isHarmony {
            switch keycode {
            case KeycodeMap.home: hosConnection?.pressNav(HarmonyKeymap.home)
            case KeycodeMap.back: hosConnection?.pressNav(HarmonyKeymap.back)
            case KeycodeMap.appSwitch: hosConnection?.pressNav(HarmonyKeymap.recents)
            default: break
            }
            return
        }
        send(ControlMessage.keycode(action: 0, keycode: keycode))
        send(ControlMessage.keycode(action: 1, keycode: keycode))
    }

    @MainActor
    private func mapPoint(_ point: CGPoint) -> (UInt32, UInt32, UInt16, UInt16)? {
        let vw = Double(decoder.videoWidth)
        let vh = Double(decoder.videoHeight)
        let bounds = windowController.mirrorView.bounds
        guard vw > 0, vh > 0, bounds.width > 0, bounds.height > 0, state == .streaming else { return nil }
        let (x, y) = CoordinateMapper.mapToDevice(px: Double(point.x), py: Double(point.y),
            viewW: Double(bounds.width), viewH: Double(bounds.height), videoW: vw, videoH: vh,
            inset: CoordinateMapper.edgeInset)
        return (x, y, UInt16(vw), UInt16(vh))
    }

    @MainActor
    private func handleTouch(action: UInt8, point: CGPoint) {
        guard let (x, y, w, h) = mapPoint(point) else { return }
        if device.isHarmony {
            hosConnection?.touch(action: action, x: Int(x), y: Int(y), videoWidth: Int(w), videoHeight: Int(h))
            return
        }
        let actionButton: UInt32 = action == AMOTION_MOVE ? 0 : BTN_PRIMARY
        let buttons: UInt32 = action == AMOTION_UP ? 0 : BTN_PRIMARY
        send(ControlMessage.touch(action: action, x: x, y: y, width: w, height: h,
            actionButton: actionButton, buttons: buttons))
    }

    @MainActor
    private func handleScroll(point: CGPoint, vscroll: Float, hscroll: Float) {
        guard let (x, y, w, h) = mapPoint(point) else { return }
        if device.isHarmony {
            hosConnection?.scroll(x: Int(x), y: Int(y), videoWidth: Int(w), videoHeight: Int(h), vscroll: vscroll)
            return
        }
        send(ControlMessage.scroll(x: x, y: y, width: w, height: h, vscroll: vscroll, hscroll: hscroll))
    }

    /// 把 NSEvent.ModifierFlags 映射为 HID 键盘 modifier 字节（⌘ 按 Ctrl 发，见 `HidKeymap.modifiers`）。
    private func hidModifiers(from flags: NSEvent.ModifierFlags) -> UInt8 {
        HidKeymap.modifiers(control: flags.contains(.control), shift: flags.contains(.shift),
                            option: flags.contains(.option), command: flags.contains(.command))
    }

    /// 这条连接是否在用 UHID 物理键盘；手机没有可用的 `/dev/uhid` 时为 false，按键走 AKEYCODE 注入。
    @MainActor
    private var usesUhidKeyboard: Bool { !device.isHarmony && connection?.keyboardMode != .sdk }

    /// UHID 模式下按键走物理键盘（SOURCE_KEYBOARD），不弹软键盘，英文/数字/中文都可输入；
    /// 手机不支持 UHID 时退回注入 AKEYCODE，一样能打字，代价是手机会弹出软键盘。
    @MainActor
    private func handleKey(keyCode: UInt16, modifiers: NSEvent.ModifierFlags, isDown: Bool) {
        if device.isHarmony { handleHarmonyKey(keyCode: keyCode, modifiers: modifiers, isDown: isDown); return }
        guard usesUhidKeyboard else {
            handleKeyViaKeycode(keyCode: keyCode, modifiers: modifiers, isDown: isDown)
            return
        }
        currentModifiers = hidModifiers(from: modifiers)
        if let usage = HidKeymap.hidUsage(forMacKeyCode: keyCode) {
            if isDown && modifiers.contains(.command) {
                // 按住 ⌘ 时 macOS 不给窗口发 keyUp，只按下不松开的话手机会一直连发这个键。
                // 所以 ⌘ 组合键按下就立刻补一次松开；按住不放时系统的自动重复会再发 keyDown，效果一样。
                hidKeyboard.press(usage)
                sendKeyboardReport()
                hidKeyboard.release(usage)
            } else if isDown {
                hidKeyboard.press(usage)
            } else {
                hidKeyboard.release(usage)
            }
        }
        sendKeyboardReport()
    }

    /// SDK 键盘回退：Mac keyCode → HID usage → AKEYCODE，带 metaState 注入。
    /// 修饰键状态随每个事件一起发，不像 UHID 那样要拼完整报告；按下集合只用于失焦时补抬起。
    @MainActor
    private func handleKeyViaKeycode(keyCode: UInt16, modifiers: NSEvent.ModifierFlags, isDown: Bool) {
        guard let usage = HidKeymap.hidUsage(forMacKeyCode: keyCode),
              let keycode = KeycodeMap.androidKeycode(forHidUsage: usage) else { return }
        let meta = KeycodeMap.metaState(control: modifiers.contains(.control), shift: modifiers.contains(.shift),
                                        option: modifiers.contains(.option), command: modifiers.contains(.command))
        if isDown && modifiers.contains(.command) {
            // 同上：按住 ⌘ 时收不到 keyUp，按下就立刻补一次抬起。
            send(ControlMessage.keycode(action: 0, keycode: keycode, metastate: meta))
            send(ControlMessage.keycode(action: 1, keycode: keycode, metastate: meta))
        } else if isDown {
            pressedKeycodes.insert(keycode)
            send(ControlMessage.keycode(action: 0, keycode: keycode, metastate: meta))
        } else {
            pressedKeycodes.remove(keycode)
            send(ControlMessage.keycode(action: 1, keycode: keycode, metastate: meta))
        }
    }

    @MainActor
    private func handleFlagsChanged(_ modifiers: NSEvent.ModifierFlags) {
        guard usesUhidKeyboard else { return } // SDK 模式的修饰键随按键事件一起发，单独变化不用管
        currentModifiers = hidModifiers(from: modifiers)
        sendKeyboardReport()
    }

    /// 失焦时松开所有键与修饰键：keyUp 会发到新的前台窗口，手机收不到，必须主动补一份空报告。
    @MainActor
    private func releaseAllKeys() {
        guard usesUhidKeyboard else {
            for keycode in pressedKeycodes { send(ControlMessage.keycode(action: 1, keycode: keycode)) }
            pressedKeycodes.removeAll()
            return
        }
        guard hidKeyboard.hasPressedKeys || currentModifiers != 0 else { return }
        hidKeyboard.releaseAll()
        currentModifiers = 0
        sendKeyboardReport()
    }

    @MainActor
    private func sendKeyboardReport() {
        let report = hidKeyboard.report(modifiers: currentModifiers)
        send(ControlMessage.uhidInput(id: HidKeymap.keyboardId, data: report))
    }

    /// 鸿蒙键盘：每次按下发一条完整按键（`uinput -K`，修饰键一起按），自动重复由 macOS 再发 keyDown。
    /// ⌘V 把 Mac 剪贴板里的文字直接输入到手机（鸿蒙没有剪贴板通道；中文可用）。
    @MainActor
    private func handleHarmonyKey(keyCode: UInt16, modifiers: NSEvent.ModifierFlags, isDown: Bool) {
        guard isDown, let usage = HidKeymap.hidUsage(forMacKeyCode: keyCode) else { return }
        if modifiers.contains(.command), usage == 0x19 { // V
            if let text = NSPasteboard.general.string(forType: .string), !text.isEmpty { hosConnection?.typeText(text) }
            return
        }
        hosConnection?.pressKey(hidUsage: usage, control: modifiers.contains(.control), shift: modifiers.contains(.shift),
                                option: modifiers.contains(.option), command: modifiers.contains(.command))
    }
}
