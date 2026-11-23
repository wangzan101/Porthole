import AppKit
import CoreVideo
import QuartzCore
import AndroidMirrorCore

/// App 组装：窗口、宽高比锁定、设备检测、串起 连接/解码/渲染/输入。
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate, @unchecked Sendable {
    var window: NSWindow!
    var view: MirrorView!
    let decoder = VideoDecoder()
    var renderer: MetalRenderer!
    var connection: ConnectionManager!
    var firstFrameLogged = false
    /// 已应用到窗口宽高比的视频尺寸，用于检测首帧/旋转触发的尺寸变化。
    var appliedWidth = 0
    var appliedHeight = 0
    /// UHID 键盘状态（当前按下的键）与 modifier 字节。
    var hidKeyboard = HidKeyboard()
    var currentModifiers: UInt8 = 0
    /// 剪贴板监听（Mac → 手机）与双向同步的递增序号。
    var clipboardMonitor: ClipboardMonitor!
    var clipboardSequence: UInt64 = 0
    /// 底部导航条（返回/主页/多任务）及其固定高度。
    var navBar: NavigationBar!
    let navBarHeight: CGFloat = 44
    /// 窗口级鼠标移动监听 token（底部 hover 浮现导航条）。
    var mouseMonitor: Any?
    /// 底栏是否展开（窗口是否包含下方 44pt 底栏）；隐藏时窗口收掉底栏，白条+图标一起消失。
    var navBarExpanded = false
    var navBarHeightConstraint: NSLayoutConstraint!
    /// 底栏弹出/收回动画状态（Timer 帧驱动）。
    var navBarAnimTimer: Timer?
    var navBarAnimStart: CFTimeInterval = 0
    var navBarAnimFromH: CGFloat = 0
    var navBarAnimToH: CGFloat = 0
    /// 设置窗口控制器（档位/编码配置）。
    var settingsWindowController: SettingsWindowController!
    /// 无画面时的占位提示（居中覆盖在视频区上方）。
    var statusLabel: NSTextField!
    /// 「设备」菜单（动态列出可连接设备）。
    var deviceMenu: NSMenu!
    /// 是否已解码出画面（仅主线程读写，驱动「已连接」状态显示）。
    var hasFrame = false
    /// 当前目标设备（仅主线程）；nil = 无可用设备。
    var lastTarget: String?
    /// 用户手动指定的设备（跨线程读写，用 deviceLock 保护）；nil = 自动选择（USB 优先）。
    private let deviceLock = NSLock()
    private var preferredSerial: String?

    func applicationDidFinishLaunching(_ notification: Notification) {
        connection = ConnectionManager(serial: "")

        let initial = NSRect(x: 0, y: 0, width: 420, height: 900)
        view = MirrorView(frame: initial)
        renderer = MetalRenderer(view: view)
        navBar = NavigationBar()
        // 三个导航键：返回 / 主页 / 多任务（Android AKEYCODE）。
        navBar.onBack = { [weak self] in self?.sendAndroidKey(KeycodeMap.back) }
        navBar.onHome = { [weak self] in self?.sendAndroidKey(KeycodeMap.home) }
        navBar.onRecents = { [weak self] in self?.sendAndroidKey(KeycodeMap.appSwitch) }

        decoder.onFrame = { [weak self] pb in
            guard let self else { return }
            self.renderer.setFrame(pb)
            if !self.firstFrameLogged {
                self.firstFrameLogged = true
                let w = CVPixelBufferGetWidth(pb)
                let h = CVPixelBufferGetHeight(pb)
                let fmt = CVPixelBufferGetPixelFormatType(pb)
                print("[frame] 第一帧: \(w)x\(h) format=0x\(String(format: "%08x", fmt))")
                // 首帧到达：状态切「已连接」，隐藏占位提示。
                Task { @MainActor [weak self] in
                    self?.hasFrame = true
                    self?.refreshStatusUI()
                }
            }
            // 尺寸变化（首帧或旋转）时重设窗口宽高比，避免画面拉伸（Review Focus 2）。
            let vw = self.decoder.videoWidth
            let vh = self.decoder.videoHeight
            guard vw > 0, vh > 0, (vw != self.appliedWidth || vh != self.appliedHeight) else { return }
            self.appliedWidth = vw
            self.appliedHeight = vh
            Task { @MainActor [weak self] in
                self?.applyVideoAspectRatio()
            }
        }

        view.onTouch = { [weak self] action, point in
            self?.handleTouch(action: action, point: point)
        }
        view.onScroll = { [weak self] point, v, h in
            self?.handleScroll(point: point, vscroll: v, hscroll: h)
        }
        view.onKey = { [weak self] keyCode, modifiers, isDown in
            self?.handleKey(keyCode: keyCode, modifiers: modifiers, isDown: isDown)
        }
        view.onFlagsChanged = { [weak self] modifiers in
            self?.handleFlagsChanged(modifiers)
        }

        // 剪贴板双向同步：Mac 复制 → 手机剪贴板；手机复制 → Mac 剪贴板。
        clipboardMonitor = ClipboardMonitor()
        clipboardMonitor.onChange = { [weak self] text in
            guard let self else { return }
            self.clipboardSequence += 1
            self.connection.send(ControlMessage.setClipboard(sequence: self.clipboardSequence, text: text, paste: false))
        }
        connection.onDeviceClipboard = { [weak self] text in
            // drain 后台线程回调，切主线程写剪贴板（NSPasteboard 需主线程）。
            Task { @MainActor [weak self] in
                self?.clipboardMonitor.setFromDevice(text)
            }
        }
        clipboardMonitor.start()

        window = NSWindow(contentRect: initial,
            styleMask: [.titled, .closable, .resizable, .miniaturizable],
            backing: .buffered, defer: false)
        window.title = "Android Mirror"
        // 容器：视频区在上，导航条区在下方（延续手机下方，不遮挡画面）。
        let container = NSView(frame: initial)
        container.addSubview(view)
        container.addSubview(navBar)
        // 占位提示：无画面时居中显示状态（覆盖在视频区之上）。
        statusLabel = NSTextField(wrappingLabelWithString: "")
        statusLabel.translatesAutoresizingMaskIntoConstraints = false
        statusLabel.alignment = .center
        statusLabel.textColor = .secondaryLabelColor
        statusLabel.font = .systemFont(ofSize: 15)
        container.addSubview(statusLabel)
        view.translatesAutoresizingMaskIntoConstraints = false
        navBar.translatesAutoresizingMaskIntoConstraints = false
        navBarHeightConstraint = navBar.heightAnchor.constraint(equalToConstant: 0) // 初始隐藏：底栏高度 0
        NSLayoutConstraint.activate([
            view.topAnchor.constraint(equalTo: container.topAnchor),
            view.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            view.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            view.bottomAnchor.constraint(equalTo: navBar.topAnchor),
            navBar.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            navBar.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            navBar.bottomAnchor.constraint(equalTo: container.bottomAnchor),
            navBarHeightConstraint,
            statusLabel.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            statusLabel.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            statusLabel.leadingAnchor.constraint(greaterThanOrEqualTo: container.leadingAnchor, constant: 16),
            statusLabel.trailingAnchor.constraint(lessThanOrEqualTo: container.trailingAnchor, constant: -16),
        ])
        window.contentView = container
        // 导航条默认隐藏（底栏高度 0，鼠标接近底部时窗口向下展开浮现）。
        navBar.alphaValue = 0
        navBar.isHidden = true
        window.acceptsMouseMovedEvents = true
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(view) // 让镜像视图接收键盘事件
        NSApp.activate(ignoringOtherApps: true)

        // 窗口级鼠标移动监听：接近底部浮现导航条。
        mouseMonitor = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged, .rightMouseDragged]) { [weak self] event in
            self?.handleMouseMoved(event)
            return event
        }

        // 设置页：保存后触发重连，使新编码参数生效。
        settingsWindowController = SettingsWindowController()
        settingsWindowController.onSave = { [weak self] _ in
            self?.connection.disconnect()
        }
        buildMenu()

        // 初始状态：无设备，显示占位提示。
        refreshStatusUI()

        DispatchQueue.global().async { [weak self] in
            guard let self else { return }
            self.connection.run(videoHandler: { [weak self] fd in
                self?.videoLoop(fd: fd)
            }, serialProvider: { [weak self] in
                self?.resolveTargetSerial()
            })
        }
    }

    // MARK: - 输入

    @MainActor
    func handleTouch(action: UInt8, point: CGPoint) {
        let vw = Double(decoder.videoWidth)
        let vh = Double(decoder.videoHeight)
        guard vw > 0, vh > 0, view.bounds.width > 0, view.bounds.height > 0 else { return }
        let (x, y) = CoordinateMapper.mapToDevice(px: Double(point.x), py: Double(point.y),
            viewW: Double(view.bounds.width), viewH: Double(view.bounds.height),
            videoW: vw, videoH: vh)
        let w = UInt16(vw), h = UInt16(vh)
        let actionButton: UInt32 = action == AMOTION_MOVE ? 0 : BTN_PRIMARY
        let buttons: UInt32 = action == AMOTION_UP ? 0 : BTN_PRIMARY
        let msg = ControlMessage.touch(action: action, x: x, y: y, width: w, height: h,
            actionButton: actionButton, buttons: buttons)
        connection.send(msg)
    }

    /// 把 NSEvent.ModifierFlags 映射为 HID 键盘 modifier 字节。
    func hidModifiers(from flags: NSEvent.ModifierFlags) -> UInt8 {
        var mod: UInt8 = 0
        if flags.contains(.control) { mod |= HidKeymap.modLeftCtrl }
        if flags.contains(.shift) { mod |= HidKeymap.modLeftShift }
        if flags.contains(.option) { mod |= HidKeymap.modLeftAlt }
        if flags.contains(.command) { mod |= HidKeymap.modLeftGui }
        return mod
    }

    /// 普通键按下/松开：更新 modifier 字节 + 维护当前按下键集合，再上报完整 HID 报告。
    /// UHID 模式下按键走物理键盘（SOURCE_KEYBOARD），不弹软键盘，英文/数字/中文都可输入。
    @MainActor
    func handleKey(keyCode: UInt16, modifiers: NSEvent.ModifierFlags, isDown: Bool) {
        currentModifiers = hidModifiers(from: modifiers)
        if let usage = HidKeymap.hidUsage(forMacKeyCode: keyCode) {
            if isDown { hidKeyboard.press(usage) } else { hidKeyboard.release(usage) }
        }
        sendKeyboardReport()
    }

    /// 修饰键（Shift/Ctrl/Option/Cmd/CapsLock）状态变化：只更新 modifier 字节并上报。
    @MainActor
    func handleFlagsChanged(_ modifiers: NSEvent.ModifierFlags) {
        currentModifiers = hidModifiers(from: modifiers)
        sendKeyboardReport()
    }

    /// 上报当前键盘状态（8 字节 HID 输入报告）。
    @MainActor
    func sendKeyboardReport() {
        let report = hidKeyboard.report(modifiers: currentModifiers)
        connection.send(ControlMessage.uhidInput(id: HidKeymap.keyboardId, data: report))
    }

    @MainActor
    func handleScroll(point: CGPoint, vscroll: Float, hscroll: Float) {
        let vw = Double(decoder.videoWidth)
        let vh = Double(decoder.videoHeight)
        guard vw > 0, vh > 0, view.bounds.width > 0, view.bounds.height > 0 else { return }
        let (x, y) = CoordinateMapper.mapToDevice(px: Double(point.x), py: Double(point.y),
            viewW: Double(view.bounds.width), viewH: Double(view.bounds.height),
            videoW: vw, videoH: vh)
        let w = UInt16(vw), h = UInt16(vh)
        let msg = ControlMessage.scroll(x: x, y: y, width: w, height: h, vscroll: vscroll, hscroll: hscroll)
        connection.send(msg)
    }

    /// 发送一个 Android 系统键（返回/主页/多任务等），按下 + 抬起。
    @MainActor
    func sendAndroidKey(_ keycode: UInt32) {
        connection.send(ControlMessage.keycode(action: 0, keycode: keycode))
        connection.send(ControlMessage.keycode(action: 1, keycode: keycode))
    }

    /// 展开/收起底部导航条：启动帧动画，窗口高度、底栏高度、图标透明度同步缓动。
    @MainActor
    func setNavBarVisible(_ visible: Bool) {
        guard visible != navBarExpanded else { return }
        navBarExpanded = visible
        navBar.isHidden = false
        navBarAnimFromH = navBarHeightConstraint.constant
        navBarAnimToH = visible ? navBarHeight : 0
        navBarAnimStart = CACurrentMediaTime()
        if navBarAnimTimer == nil {
            let timer = Timer(timeInterval: 1.0 / 60.0, target: self, selector: #selector(navBarTick), userInfo: nil, repeats: true)
            RunLoop.main.add(timer, forMode: .common)
            navBarAnimTimer = timer
        }
    }

    /// 每帧更新底栏高度 + 窗口高度 + 图标透明度（easeInOutCubic，250ms，可中断）。
    @objc @MainActor
    func navBarTick() {
        let duration: TimeInterval = 0.25
        let elapsed = CACurrentMediaTime() - navBarAnimStart
        let t = min(1.0, elapsed / duration)
        let e: Double = t < 0.5 ? (4 * t * t * t) : (1 - pow(-2 * t + 2, 3) / 2)
        let navH = navBarAnimFromH + (navBarAnimToH - navBarAnimFromH) * CGFloat(e)
        navBarHeightConstraint.constant = navH
        navBar.alphaValue = navBarAnimToH == 0 ? CGFloat(1 - e) : CGFloat(e)
        applyVideoAspectRatio(navH: navH)
        if t >= 1.0 {
            navBarAnimTimer?.invalidate()
            navBarAnimTimer = nil
            if navBarAnimToH == 0 { navBar.isHidden = true }
        }
    }

    /// 按当前视频尺寸 + 底栏高度重设窗口宽高比与高度（顶部锚定，底部随底栏伸缩）。
    @MainActor
    func applyVideoAspectRatio(navH: CGFloat? = nil) {
        let vw = CGFloat(decoder.videoWidth)
        let vh = CGFloat(decoder.videoHeight)
        guard vw > 0, vh > 0 else { return }
        let h = navH ?? (navBarExpanded ? navBarHeight : 0)
        window.contentAspectRatio = NSSize(width: vw, height: vh + h)
        let curW = view.bounds.width
        guard curW > 0 else { return }
        let targetVideoH = curW * vh / vw
        var frame = window.frame
        let contentH = window.contentView?.frame.height ?? 0
        let chrome = contentH > 0 ? frame.height - contentH : 0
        let oldMaxY = frame.maxY
        frame.size.height = targetVideoH + h + chrome
        frame.origin.y = oldMaxY - frame.size.height // 顶部锚定
        window.setFrame(frame, display: true)
    }

    /// 窗口级鼠标移动：判断是否接近底部 hover 区（滞回防窗口高度变化抖动）。
    @MainActor
    func handleMouseMoved(_ event: NSEvent) {
        guard event.window === window else { return }
        let p = event.locationInWindow
        // 收起时：鼠标进入底部 28pt 内才展开（真正靠近底部）。
        // 展开时：鼠标离开底部 92pt 外才收回（底栏 44 + 余量，覆盖展开后坐标上移 44 的偏移，防抖）。
        let showThreshold: CGFloat = 28
        let hideThreshold: CGFloat = navBarHeight + 48
        let threshold = navBarExpanded ? hideThreshold : showThreshold
        setNavBarVisible(p.y >= 0 && p.y <= threshold)
    }

    // MARK: - 菜单与设置

    /// 建主菜单：App 菜单（关于/设置/隐藏/退出）+ 标准快捷键。
    @MainActor func buildMenu() {
        let mainMenu = NSMenu()
        let appMenuItem = NSMenuItem()
        mainMenu.addItem(appMenuItem)
        let appMenu = NSMenu()
        appMenuItem.submenu = appMenu
        let appName = "Android Mirror"

        let about = NSMenuItem(title: "关于 \(appName)", action: #selector(showAbout), keyEquivalent: "")
        about.target = self
        appMenu.addItem(about)

        appMenu.addItem(.separator())

        let settings = NSMenuItem(title: "设置…", action: #selector(showSettings), keyEquivalent: ",")
        settings.target = self
        appMenu.addItem(settings)

        appMenu.addItem(.separator())

        appMenu.addItem(NSMenuItem(title: "隐藏 \(appName)", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h"))
        appMenu.addItem(NSMenuItem(title: "退出 \(appName)", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))

        // 设备菜单：动态列出可连接设备，支持切换。
        let deviceMenuItem = NSMenuItem(title: "设备", action: nil, keyEquivalent: "")
        deviceMenu = NSMenu(title: "设备")
        deviceMenu.delegate = self
        deviceMenuItem.submenu = deviceMenu
        mainMenu.addItem(deviceMenuItem)

        NSApp.mainMenu = mainMenu
    }

    /// 打开设置窗口（⌘,）。
    @objc @MainActor func showSettings() {
        settingsWindowController.showWindow(nil)
        settingsWindowController.window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    /// 打开标准 About 面板。
    @objc @MainActor func showAbout() {
        NSApp.orderFrontStandardAboutPanel(nil)
    }

    // MARK: - 视频流

    func videoLoop(fd: Int32) {
        // 新连接开始：清空上一个流的解码状态，避免残留旧 session/format 误解码。
        decoder.reset()
        var nameBuf = [UInt8](repeating: 0, count: 64)
        guard ConnectionManager.readAll(fd, &nameBuf, 64) else { print("[video] 读设备名失败"); return }
        let name = String(bytes: nameBuf.prefix { $0 != 0 }, encoding: .utf8) ?? "?"
        print("[video] 设备名: \(name)")

        guard let codec = ConnectionManager.readU32(fd) else { print("[video] 读 codec 失败"); return }
        decoder.codec = (codec == 0x68323635) ? .h265 : .h264
        print("[video] codec: \(String(format: "%08x", codec)) (\(decoder.codec))")

        var header = [UInt8](repeating: 0, count: 12)
        var frameCount = 0
        while ConnectionManager.readAll(fd, &header, 12) {
            guard let fh = VideoStreamParser.parseFrameHeader(header) else { break }
            if fh.kind == .session {
                print("[video] session \(fh.width)x\(fh.height)")
                continue
            }
            guard fh.size > 0, fh.size < 4_000_000 else { break }
            var payload = [UInt8](repeating: 0, count: fh.size)
            guard ConnectionManager.readAll(fd, &payload, fh.size) else { break }
            decoder.feed(payload, isConfig: fh.isConfig)
            frameCount += 1
            if frameCount % 300 == 0 { print("[video] 已解码 \(frameCount) 帧") }
        }
        print("[video] 流结束, 共 \(frameCount) 帧")
        // 流断开：回主线程把状态切回「连接中」，恢复占位提示。
        Task { @MainActor [weak self] in
            self?.hasFrame = false
            self?.refreshStatusUI()
        }
    }

    // MARK: - 设备选择与连接状态

    /// 解析当前要连接的设备：手动指定优先（若在线）→ USB → WiFi → 无。
    /// 由 ConnectionManager 的重连循环在后台线程反复调用（每 0.5~2s），实现「插上自动连」。
    func resolveTargetSerial() -> String? {
        let pref = currentPreferredSerial()
        let devices = ConnectionManager.listDevices()
        let target = DeviceSelector.preferred(devices: devices, preferredSerial: pref)
        Task { @MainActor [weak self] in
            self?.applyTarget(target)
        }
        return target
    }

    private func currentPreferredSerial() -> String? {
        deviceLock.lock(); defer { deviceLock.unlock() }
        return preferredSerial
    }

    /// 主线程：目标设备变化时刷新状态 UI。
    @MainActor
    func applyTarget(_ target: String?) {
        guard target != lastTarget else { return }
        lastTarget = target
        refreshStatusUI()
    }

    /// 按「目标设备 + 是否有画面」刷新窗口标题与占位提示。
    @MainActor
    func refreshStatusUI() {
        if let t = lastTarget {
            if hasFrame {
                window.title = "Android Mirror — \(t)"
                statusLabel.isHidden = true
            } else {
                window.title = "Android Mirror — 连接中…"
                statusLabel.stringValue = "正在连接 \(t)…"
                statusLabel.isHidden = false
            }
        } else {
            window.title = "Android Mirror — 未连接"
            statusLabel.stringValue = "未检测到设备\n请插入安卓手机并开启 USB 调试"
            statusLabel.isHidden = false
        }
    }

    /// 设置手动指定的设备（nil = 恢复自动选择），并触发重连。
    func setPreferredSerial(_ serial: String?) {
        deviceLock.lock()
        preferredSerial = serial
        deviceLock.unlock()
        connection.disconnect()
    }

    /// NSMenuDelegate：设备菜单打开前重建（AppKit 主线程回调）。
    @MainActor func menuNeedsUpdate(_ menu: NSMenu) {
        rebuildDeviceMenu(menu)
    }

    /// 重建「设备」菜单：在线设备 + 自动/手动选项，当前目标打勾。
    @MainActor
    func rebuildDeviceMenu(_ menu: NSMenu) {
        menu.removeAllItems()

        let online = ConnectionManager.listDevices().filter { $0.isOnline }
        if online.isEmpty {
            let none = NSMenuItem(title: "未检测到设备", action: nil, keyEquivalent: "")
            none.isEnabled = false
            menu.addItem(none)
        } else {
            for d in online {
                let label = d.isUsb ? "USB" : "WiFi"
                let item = NSMenuItem(title: "\(d.serial)（\(label)）", action: #selector(selectDevice(_:)), keyEquivalent: "")
                item.target = self
                item.representedObject = d.serial
                if d.serial == lastTarget { item.state = .on }
                menu.addItem(item)
            }
        }

        menu.addItem(.separator())

        let auto = NSMenuItem(title: "自动选择（USB 优先）", action: #selector(clearPreferredDevice), keyEquivalent: "")
        auto.target = self
        if currentPreferredSerial() == nil { auto.state = .on }
        menu.addItem(auto)

        let manual = NSMenuItem(title: "手动输入 IP…", action: #selector(promptManualIp), keyEquivalent: "")
        manual.target = self
        menu.addItem(manual)
    }

    /// 菜单选中某台设备 → 设为手动指定并重连。
    @objc @MainActor func selectDevice(_ sender: NSMenuItem) {
        guard let serial = sender.representedObject as? String else { return }
        setPreferredSerial(serial)
    }

    /// 恢复自动选择（USB 优先）。
    @objc @MainActor func clearPreferredDevice() {
        setPreferredSerial(nil)
    }

    /// 手动输入 IP:端口 连接（`adb connect` 后设为指定设备并重连）。
    @objc @MainActor func promptManualIp() {
        let alert = NSAlert()
        alert.messageText = "连接设备"
        alert.informativeText = "输入手机 IP:端口（如 192.168.33.232:5555）"
        alert.addButton(withTitle: "连接")
        alert.addButton(withTitle: "取消")
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 24))
        field.placeholderString = "192.168.33.232:5555"
        alert.accessoryView = field
        alert.window.initialFirstResponder = field
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let input = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !input.isEmpty else { return }
        if let connected = ConnectionManager.connectWifi(host: input) {
            setPreferredSerial(connected)
        }
    }
}
