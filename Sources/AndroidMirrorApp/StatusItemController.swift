import AppKit
import AndroidMirrorCore

/// 菜单栏图标：随时看到哪些设备在线 / 在镜像，一键连接、显示、全部断开。
/// 菜单每次打开时按 HubModel 现状重建。
@MainActor
final class StatusItemController: NSObject, NSMenuDelegate {
    var onShowDeviceList: (() -> Void)?
    var onDisconnectAll: (() -> Void)?

    private let model: HubModel
    private let statusItem: NSStatusItem

    init(model: HubModel) {
        self.model = model
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        super.init()
        statusItem.button?.image = NSImage(systemSymbolName: "iphone", accessibilityDescription: "Android Mirror")
        statusItem.button?.image?.isTemplate = true
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu
        observeMirroring()
    }

    /// 有设备在镜像时图标换成实心，一眼看出状态。
    private func observeMirroring() {
        withObservationTracking {
            updateIcon()
        } onChange: { [weak self] in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.observeMirroring() } }
        }
    }

    private func updateIcon() {
        let mirroring = !model.sessionStates.isEmpty
        let name = mirroring ? "iphone.radiowaves.left.and.right" : "iphone"
        statusItem.button?.image = NSImage(systemSymbolName: name, accessibilityDescription: "Android Mirror")
        statusItem.button?.image?.isTemplate = true
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let entries = model.entries
        if !model.hasLoaded {
            menu.addItem(disabled("正在查找设备…"))
        } else if entries.isEmpty {
            menu.addItem(disabled("未检测到设备"))
        } else {
            menu.addItem(disabled("设备"))
            for entry in entries {
                menu.addItem(deviceItem(entry.device))
            }
        }
        menu.addItem(.separator())
        menu.addItem(action("设备列表…", #selector(showDeviceList)))
        let disconnectAll = action("全部断开", #selector(disconnectAll))
        disconnectAll.isEnabled = !model.sessionStates.isEmpty
        menu.addItem(disconnectAll)
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "退出 Android Mirror", action: #selector(NSApplication.terminate(_:)), keyEquivalent: ""))
    }

    private func deviceItem(_ device: Device) -> NSMenuItem {
        let state = model.sessionStates[device.serial]
        var title = device.displayName
        if let state { title += "  —  \(state.shortLabel)" }
        else if let hint = device.unavailableHint { title += "  —  \(hint)" }
        let item = NSMenuItem(title: title, action: device.isOnline || state != nil ? #selector(deviceClicked(_:)) : nil,
                              keyEquivalent: "")
        item.target = self
        item.representedObject = device.serial
        item.state = state == .streaming ? .on : .off
        item.toolTip = "\(device.transportLabel) · \(device.serial)"
        item.image = NSImage(systemSymbolName: device.transport == .emulator ? "desktopcomputer" : "iphone",
                             accessibilityDescription: nil)
        return item
    }

    private func disabled(_ title: String) -> NSMenuItem {
        let i = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        i.isEnabled = false
        return i
    }

    private func action(_ title: String, _ sel: Selector) -> NSMenuItem {
        let i = NSMenuItem(title: title, action: sel, keyEquivalent: "")
        i.target = self
        return i
    }

    /// 点设备：在镜像就显示窗口，否则开始镜像。
    @objc private func deviceClicked(_ sender: NSMenuItem) {
        guard let serial = sender.representedObject as? String else { return }
        if model.isMirroring(serial) {
            model.onShowMirror?(serial)
        } else if let d = model.entries.first(where: { $0.device.serial == serial })?.device {
            model.onConnect?(d)
        }
    }

    @objc private func showDeviceList() { onShowDeviceList?() }
    @objc private func disconnectAll() { onDisconnectAll?() }
}
