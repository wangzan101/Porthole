import AppKit
import AndroidMirrorCore

/// App 组装：设备列表窗口、设置窗口、菜单，以及当前镜像会话的创建与销毁。
/// 镜像相关逻辑（连接 / 解码 / 输入 / 窗口）都在 MirrorSession 里。
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuItemValidation {
    private let appName = "Android Mirror"
    private let hubModel = HubModel()
    private var homeWindowController: HomeWindowController!
    private var settingsWindowController: SettingsWindowController?
    private var clipboardMonitor: ClipboardMonitor!
    /// 当前镜像会话（第一步只支持同时镜像一台）。
    private var activeSession: MirrorSession?

    func applicationDidFinishLaunching(_ notification: Notification) {
        hubModel.onConnect = { [weak self] device in self?.connect(device) }
        hubModel.onDisconnect = { [weak self] in self?.activeSession?.close() }
        hubModel.onShowMirror = { [weak self] in self?.activeSession?.showWindow() }
        hubModel.onOpenSettings = { [weak self] in self?.showSettings() }
        homeWindowController = HomeWindowController(model: hubModel)

        // 剪贴板双向同步：Mac 复制 → 当前会话；手机复制 → Mac。
        clipboardMonitor = ClipboardMonitor()
        clipboardMonitor.onChange = { [weak self] text in self?.activeSession?.sendClipboard(text) }
        clipboardMonitor.start()

        buildMenu()
        homeWindowController.showHome()
    }

    func applicationWillTerminate(_ notification: Notification) {
        activeSession?.terminate()
    }

    /// 点 Dock 图标：有会话回到镜像窗口，否则打开设备列表。
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag {
            if let s = activeSession { s.showWindow() } else { homeWindowController.showHome() }
        }
        return true
    }

    // MARK: - 会话

    private func connect(_ device: Device) {
        if let s = activeSession {
            if s.device.serial == device.serial { s.showWindow(); return }
            s.close() // 切换设备：先关掉旧会话
        }
        let session = MirrorSession(device: device)
        session.onStateChange = { [weak self, weak session] state in
            guard let self, let session, self.activeSession === session else { return }
            self.hubModel.activeState = state
        }
        session.onEnded = { [weak self, weak session] in
            guard let self, let session, self.activeSession === session else { return }
            self.activeSession = nil
            self.hubModel.activeSerial = nil
            self.hubModel.activeState = nil
            self.homeWindowController.showHome()
        }
        session.onDeviceClipboard = { [weak self] text in self?.clipboardMonitor.setFromDevice(text) }
        session.onOpenSettings = { [weak self] in self?.showSettings() }
        activeSession = session
        hubModel.activeSerial = device.serial
        hubModel.activeState = session.state
        homeWindowController.hideHome()
        session.start()
    }

    // MARK: - 窗口

    @objc func showSettings() {
        if settingsWindowController == nil {
            settingsWindowController = SettingsWindowController { [weak self] _ in
                self?.activeSession?.reconnect()
            }
        }
        settingsWindowController?.present()
    }

    @objc func showDeviceList() {
        homeWindowController.showHome()
    }

    @objc func showMirrorWindow() {
        activeSession?.showWindow()
    }

    @objc func disconnectActive() {
        activeSession?.close()
    }

    @objc func reconnectActive() {
        activeSession?.reconnect()
    }

    @objc func navBack() { activeSession?.sendAndroidKey(KeycodeMap.back) }
    @objc func navHome() { activeSession?.sendAndroidKey(KeycodeMap.home) }
    @objc func navRecents() { activeSession?.sendAndroidKey(KeycodeMap.appSwitch) }

    @objc func showAbout() {
        NSApp.orderFrontStandardAboutPanel(nil)
    }

    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        switch menuItem.action {
        case #selector(showMirrorWindow), #selector(disconnectActive), #selector(reconnectActive),
             #selector(navBack), #selector(navHome), #selector(navRecents):
            return activeSession != nil
        default:
            return true
        }
    }

    // MARK: - 菜单

    private func buildMenu() {
        let mainMenu = NSMenu()

        let appMenu = addSubmenu(to: mainMenu, title: appName)
        appMenu.addItem(item("关于 \(appName)", #selector(showAbout)))
        appMenu.addItem(.separator())
        appMenu.addItem(item("设置…", #selector(showSettings), ","))
        appMenu.addItem(.separator())
        appMenu.addItem(NSMenuItem(title: "隐藏 \(appName)", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h"))
        let hideOthers = NSMenuItem(title: "隐藏其他", action: #selector(NSApplication.hideOtherApplications(_:)), keyEquivalent: "h")
        hideOthers.keyEquivalentModifierMask = [.command, .option]
        appMenu.addItem(hideOthers)
        appMenu.addItem(NSMenuItem(title: "全部显示", action: #selector(NSApplication.unhideAllApplications(_:)), keyEquivalent: ""))
        appMenu.addItem(.separator())
        appMenu.addItem(NSMenuItem(title: "退出 \(appName)", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))

        // 编辑菜单：让文本框支持 ⌘C/⌘V；镜像窗口里这些项不可用，按键会直接发给手机。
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
        deviceMenu.addItem(item("重新连接", #selector(reconnectActive), "r"))
        deviceMenu.addItem(item("断开连接", #selector(disconnectActive)))

        let windowMenu = addSubmenu(to: mainMenu, title: "窗口")
        windowMenu.addItem(NSMenuItem(title: "最小化", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m"))
        windowMenu.addItem(NSMenuItem(title: "缩放", action: #selector(NSWindow.performZoom(_:)), keyEquivalent: ""))
        windowMenu.addItem(NSMenuItem(title: "关闭", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w"))
        windowMenu.addItem(.separator())
        windowMenu.addItem(item("设备列表", #selector(showDeviceList), "1"))
        windowMenu.addItem(item("镜像窗口", #selector(showMirrorWindow), "2"))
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
