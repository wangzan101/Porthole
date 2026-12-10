import AppKit
import PortholeCore

/// 菜单栏图标：随时看到哪些设备在线 / 在镜像，一键连接、显示、全部断开。
/// 菜单每次打开时按 HubModel 现状重建。
@MainActor
final class StatusItemController: NSObject, NSMenuDelegate {
    var onShowConsole: (() -> Void)?
    var onDisconnectAll: (() -> Void)?
    var onCheckForUpdates: (() -> Void)?

    private let model: HubModel
    private let statusItem: NSStatusItem

    init(model: HubModel) {
        self.model = model
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        super.init()
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu
        observeMirroring()
    }

    /// 有设备在镜像时图标变成实心，一眼看出状态。
    private func observeMirroring() {
        withObservationTracking {
            updateIcon()
        } onChange: { [weak self] in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.observeMirroring() } }
        }
    }

    private func updateIcon() {
        statusItem.button?.image = Self.icon(mirroring: !model.sessionStates.isEmpty,
                                             updateAvailable: model.availableUpdate != nil)
    }

    /// 与 App 图标同一图形的单色模板图：圆环是舷窗，窗里偏右下一个圆点。
    /// 平时是描边圆环加实心点；镜像中整个圆填实、圆点镂空，像 circle / circle.fill 的关系。
    /// 设为模板图后由系统按菜单栏深浅着色。比例取自 scripts/make-icon.swift。
    /// 有新版本时右上角多一个小圆点。
    static func icon(mirroring: Bool, updateAvailable: Bool = false) -> NSImage {
        let side = 18.0
        let image = NSImage(size: NSSize(width: side, height: side), flipped: true) { _ in
            let c = side / 2
            let ringRadius = 6.6, ringWidth = 1.9
            let offset = ringRadius * 50 / 232, dotRadius = ringRadius * 98 / 232
            let dotRect = NSRect(x: c + offset - dotRadius, y: c + offset - dotRadius,
                                 width: dotRadius * 2, height: dotRadius * 2)
            NSColor.black.set()
            if mirroring {
                let outer = ringRadius + ringWidth / 2
                let disc = NSBezierPath(ovalIn: NSRect(x: c - outer, y: c - outer, width: outer * 2, height: outer * 2))
                disc.append(NSBezierPath(ovalIn: dotRect))
                disc.windingRule = .evenOdd
                disc.fill()
            } else {
                let ring = NSBezierPath(ovalIn: NSRect(x: c - ringRadius, y: c - ringRadius,
                                                       width: ringRadius * 2, height: ringRadius * 2))
                ring.lineWidth = ringWidth
                ring.stroke()
                NSBezierPath(ovalIn: dotRect).fill()
            }
            if updateAvailable {
                // 先擦出一圈空隙再画点，和圆环分开，小尺寸下也看得清。
                let r = 2.6, cx = side - r - 0.2, cy = r + 0.2
                NSGraphicsContext.current?.compositingOperation = .clear
                NSBezierPath(ovalIn: NSRect(x: cx - r - 1.2, y: cy - r - 1.2, width: (r + 1.2) * 2, height: (r + 1.2) * 2)).fill()
                NSGraphicsContext.current?.compositingOperation = .sourceOver
                NSBezierPath(ovalIn: NSRect(x: cx - r, y: cy - r, width: r * 2, height: r * 2)).fill()
            }
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = (mirroring ? "Porthole（镜像中）" : "Porthole") + (updateAvailable ? "，有新版本" : "")
        return image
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
        menu.addItem(action("控制台…", #selector(showConsole)))
        let disconnectAll = action("全部断开", #selector(disconnectAll))
        disconnectAll.isEnabled = !model.sessionStates.isEmpty
        menu.addItem(disconnectAll)
        menu.addItem(.separator())
        menu.addItem(action(model.availableUpdate.map { "更新到 \($0.version)…" } ?? "检查更新…", #selector(checkForUpdates)))
        menu.addItem(NSMenuItem(title: "退出 Porthole", action: #selector(NSApplication.terminate(_:)), keyEquivalent: ""))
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

    @objc private func showConsole() { onShowConsole?() }
    @objc private func disconnectAll() { onDisconnectAll?() }
    @objc private func checkForUpdates() { onCheckForUpdates?() }
}
