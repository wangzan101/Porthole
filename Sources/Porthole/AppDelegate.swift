import AppKit
import PortholeCore

/// App 组装：控制台窗口、菜单栏图标、菜单，以及各设备镜像会话的创建与销毁。
/// 每台设备一个 MirrorSession（各自窗口、各自端口），可同时镜像多台。
/// 菜单命令与 Mac → 手机剪贴板发给「最近获得焦点」的那台。
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuItemValidation {
    private let appName = "Porthole"
    private let hubModel = HubModel()
    private var consoleWindowController: ConsoleWindowController!
    private var statusItemController: StatusItemController!
    private var clipboardMonitor: ClipboardMonitor!
    private let updateChecker = UpdateChecker()
    /// serial → 会话。
    private var sessions: [String: MirrorSession] = [:]
    /// 最近获得焦点的会话 serial。
    private var focusedSerial: String?
    /// 控制台可见时每 0.5 秒刷新一次镜像缩略图。
    private var thumbnailTimer: Timer?
    private let thumbnailQueue = DispatchQueue(label: "porthole.thumbnail", qos: .utility)
    /// 每台手机上次做缩略图用的帧：画面没变（手机不发新帧）就不重做。
    private var thumbnailSources: [String: CVPixelBuffer] = [:]

    private var focusedSession: MirrorSession? {
        if let s = sessions.values.first(where: \.isKey) { return s }
        if let serial = focusedSerial, let s = sessions[serial] { return s }
        return sessions.count == 1 ? sessions.values.first : nil
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        hubModel.onConnect = { [weak self] device in self?.connect(device) }
        hubModel.onDisconnect = { [weak self] serial in self?.sessions[serial]?.close() }
        hubModel.onShowMirror = { [weak self] serial in self?.sessions[serial]?.showWindow() }
        hubModel.onReconnect = { [weak self] serial in self?.sessions[serial]?.reconnect() }
        hubModel.onNavKey = { [weak self] serial, keycode in self?.sessions[serial]?.sendAndroidKey(keycode) }
        hubModel.onVideoConfigChanged = { [weak self] key in self?.applyVideoConfigChange(key) }
        hubModel.onUsbAttached = { [weak self] devices in self?.autoMirror(devices) }
        hubModel.onScreenOffChanged = { [weak self] off in
            self?.sessions.values.forEach { $0.setPhoneScreen(on: !off) }
        }
        consoleWindowController = ConsoleWindowController(model: hubModel)
        statusItemController = StatusItemController(model: hubModel)
        statusItemController.onShowConsole = { [weak self] in self?.showConsole() }
        statusItemController.onDisconnectAll = { [weak self] in self?.disconnectAll() }
        statusItemController.onCheckForUpdates = { [weak self] in self?.checkForUpdates() }

        // 剪贴板双向同步：Mac 复制 → 焦点会话；任一手机复制 → Mac。
        clipboardMonitor = ClipboardMonitor()
        clipboardMonitor.onChange = { [weak self] text in self?.focusedSession?.sendClipboard(text) }
        clipboardMonitor.start()

        buildMenu()
        observeConsoleVisibility()
        hubModel.start()
        consoleWindowController.showConsole()
        updateChecker.isAutoCheckEnabled = { [weak self] in self?.hubModel.autoCheckUpdates ?? false }
        updateChecker.isMirroring = { [weak self] in !(self?.sessions.isEmpty ?? true) }
        updateChecker.start()
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        updateChecker.shouldTerminate()
    }

    func applicationWillTerminate(_ notification: Notification) {
        hubModel.stop()
        for s in sessions.values { s.terminate() }
    }

    /// 点 Dock 图标：有会话回到镜像窗口，否则打开控制台。
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag {
            if let s = focusedSession ?? sessions.values.first { s.showWindow() } else { consoleWindowController.showConsole() }
        }
        return true
    }

    // MARK: - 会话

    private func connect(_ device: Device) {
        if let s = sessions[device.serial] { s.showWindow(); return }
        let session = MirrorSession(device: device, cascadeIndex: sessions.count)
        let serial = device.serial
        session.onStateChange = { [weak self, weak session] state in
            guard let self, let session, self.sessions[serial] === session else { return }
            self.hubModel.sessionStates[serial] = state
        }
        session.onEnded = { [weak self, weak session] in
            guard let self, let session, self.sessions[serial] === session else { return }
            self.sessions[serial] = nil
            self.hubModel.sessionStates[serial] = nil
            self.hubModel.thumbnails[serial] = nil
            self.thumbnailSources[serial] = nil
            if self.focusedSerial == serial { self.focusedSerial = nil }
            if self.sessions.isEmpty { self.consoleWindowController.showConsole() }
        }
        session.onFocus = { [weak self] in self?.focusedSerial = serial }
        session.onDeviceClipboard = { [weak self] text in self?.clipboardMonitor.setFromDevice(text) }
        session.onOpenSettings = { [weak self] in self?.consoleWindowController.showConsole(focusing: serial) }
        sessions[serial] = session
        focusedSerial = serial
        hubModel.sessionStates[serial] = session.state
        session.start()
    }

    /// 插上 USB 自动镜像（设置里可关）。同一台手机已经通过 WiFi 在镜像时不重复开。
    private func autoMirror(_ devices: [Device]) {
        guard hubModel.autoMirrorUsb else { return }
        for d in devices where sessions[d.serial] == nil {
            let twinMirroring = hubModel.entries.first { $0.device.serial == d.serial }?.twin
                .map { sessions[$0.serial] != nil } ?? false
            if twinMirroring { continue }
            print("[auto] 插入 USB 设备 \(d.serial)，自动镜像")
            connect(d)
        }
    }

    private func disconnectAll() {
        for s in sessions.values { s.close() }
    }

    // MARK: - 缩略图

    private func observeConsoleVisibility() {
        withObservationTracking {
            updateThumbnailTimer(visible: hubModel.consoleVisible)
        } onChange: { [weak self] in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.observeConsoleVisibility() } }
        }
    }

    private func updateThumbnailTimer(visible: Bool) {
        if visible {
            guard thumbnailTimer == nil else { return }
            refreshThumbnails()
            thumbnailTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.refreshThumbnails() }
            }
        } else {
            thumbnailTimer?.invalidate()
            thumbnailTimer = nil
        }
    }

    /// 取各会话最新帧，后台缩小成缩略图再回主线程交给控制台。
    private func refreshThumbnails() {
        for (serial, session) in sessions where session.state == .streaming {
            guard let pb = session.latestFrame, pb !== thumbnailSources[serial] else { continue }
            thumbnailSources[serial] = pb
            let frame = UncheckedFrame(pb)
            thumbnailQueue.async { [weak self] in
                guard let image = ThumbnailMaker.make(frame.buffer, maxHeight: 180) else { return }
                DispatchQueue.main.async {
                    MainActor.assumeIsolated {
                        guard let self, self.sessions[serial] === session else { return }
                        self.hubModel.thumbnails[serial] = image
                    }
                }
            }
        }
    }

    // MARK: - 窗口

    /// 编码设置变了，让用到这份设置的会话重连生效：key 为某台手机时只重连它（USB / WiFi 都算）；
    /// nil 表示默认设置变了，重连所有没单独设置过的手机。
    private func applyVideoConfigChange(_ key: String?) {
        for (serial, session) in sessions {
            let k = hubModel.settingsKey(for: serial)
            let affected = key.map { $0 == k } ?? !hubModel.hasOwnConfig(k)
            if affected { session.reconnect() }
        }
    }

    @objc func showConsole() {
        consoleWindowController.showConsole()
    }

    @objc func disconnectActive() {
        focusedSession?.close()
    }

    @objc func disconnectAllAction() {
        disconnectAll()
    }

    @objc func reconnectActive() {
        focusedSession?.reconnect()
    }

    @objc func navBack() { focusedSession?.sendAndroidKey(KeycodeMap.back) }
    @objc func navHome() { focusedSession?.sendAndroidKey(KeycodeMap.home) }
    @objc func navRecents() { focusedSession?.sendAndroidKey(KeycodeMap.appSwitch) }

    /// 息屏镜像开关（和控制台「通用」里的是同一个）。
    @objc func toggleScreenOff() {
        hubModel.screenOffWhileMirroring.toggle()
    }

    @objc func showAbout() {
        NSApp.orderFrontStandardAboutPanel(nil)
    }

    @objc func checkForUpdates() {
        updateChecker.checkNow(manual: true)
    }

    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        switch menuItem.action {
        case #selector(disconnectActive), #selector(reconnectActive),
             #selector(navBack), #selector(navHome), #selector(navRecents):
            return focusedSession != nil
        case #selector(disconnectAllAction):
            return !sessions.isEmpty
        case #selector(toggleScreenOff):
            menuItem.state = hubModel.screenOffWhileMirroring ? .on : .off
            return true
        default:
            return true
        }
    }

    // MARK: - 菜单

    private func buildMenu() {
        let mainMenu = NSMenu()

        let appMenu = addSubmenu(to: mainMenu, title: appName)
        appMenu.addItem(item("关于 \(appName)", #selector(showAbout)))
        appMenu.addItem(item("检查更新…", #selector(checkForUpdates)))
        appMenu.addItem(.separator())
        appMenu.addItem(item("设置…", #selector(showConsole), ","))
        appMenu.addItem(.separator())
        appMenu.addItem(NSMenuItem(title: "隐藏 \(appName)", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h"))
        let hideOthers = NSMenuItem(title: "隐藏其他", action: #selector(NSApplication.hideOtherApplications(_:)), keyEquivalent: "h")
        hideOthers.keyEquivalentModifierMask = [.command, .option]
        appMenu.addItem(hideOthers)
        appMenu.addItem(NSMenuItem(title: "全部显示", action: #selector(NSApplication.unhideAllApplications(_:)), keyEquivalent: ""))
        appMenu.addItem(.separator())
        appMenu.addItem(NSMenuItem(title: "退出 \(appName)", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))

        // 编辑菜单：让文本框支持 ⌘C/⌘V；镜像窗口里这些项不可用，按键会直接发给手机（⌘ 按 Ctrl 发）。
        let editMenu = addSubmenu(to: mainMenu, title: "编辑")
        editMenu.addItem(NSMenuItem(title: "撤销", action: Selector(("undo:")), keyEquivalent: "z"))
        let redo = NSMenuItem(title: "重做", action: Selector(("redo:")), keyEquivalent: "z")
        redo.keyEquivalentModifierMask = [.command, .shift]
        editMenu.addItem(redo)
        editMenu.addItem(.separator())
        editMenu.addItem(NSMenuItem(title: "剪切", action: #selector(NSText.cut(_:)), keyEquivalent: "x"))
        editMenu.addItem(NSMenuItem(title: "拷贝", action: #selector(NSText.copy(_:)), keyEquivalent: "c"))
        editMenu.addItem(NSMenuItem(title: "粘贴", action: #selector(NSText.paste(_:)), keyEquivalent: "v"))
        editMenu.addItem(NSMenuItem(title: "全选", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a"))

        let deviceMenu = addSubmenu(to: mainMenu, title: "设备")
        deviceMenu.addItem(item("返回", #selector(navBack), "["))
        deviceMenu.addItem(item("主页", #selector(navHome), "h", [.command, .shift]))
        deviceMenu.addItem(item("多任务", #selector(navRecents), "r", [.command, .shift]))
        deviceMenu.addItem(.separator())
        deviceMenu.addItem(item("息屏镜像", #selector(toggleScreenOff), "o", [.command, .shift]))
        deviceMenu.addItem(.separator())
        deviceMenu.addItem(item("重新连接", #selector(reconnectActive), "r"))
        deviceMenu.addItem(item("断开连接", #selector(disconnectActive)))
        deviceMenu.addItem(item("全部断开", #selector(disconnectAllAction)))

        let windowMenu = addSubmenu(to: mainMenu, title: "窗口")
        windowMenu.addItem(NSMenuItem(title: "最小化", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m"))
        windowMenu.addItem(NSMenuItem(title: "缩放", action: #selector(NSWindow.performZoom(_:)), keyEquivalent: ""))
        windowMenu.addItem(NSMenuItem(title: "关闭", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w"))
        windowMenu.addItem(.separator())
        windowMenu.addItem(item("控制台", #selector(showConsole), "1"))
        windowMenu.addItem(.separator())
        windowMenu.addItem(NSMenuItem(title: "前置全部窗口", action: #selector(NSApplication.arrangeInFront(_:)), keyEquivalent: ""))

        NSApp.mainMenu = mainMenu
        NSApp.windowsMenu = windowMenu
    }

    private func addSubmenu(to menu: NSMenu, title: String) -> NSMenu {
        let holder = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        let sub = NSMenu(title: title)
        holder.submenu = sub
        menu.addItem(holder)
        return sub
    }

    private func item(_ title: String, _ action: Selector, _ key: String = "",
                      _ modifiers: NSEvent.ModifierFlags = [.command]) -> NSMenuItem {
        let i = NSMenuItem(title: title, action: action, keyEquivalent: key)
        i.keyEquivalentModifierMask = modifiers
        i.target = self
        return i
    }
}
