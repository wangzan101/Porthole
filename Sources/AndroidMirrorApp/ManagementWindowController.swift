import AppKit
import AndroidMirrorCore

/// 管理窗口：一个窗口承载「设备管理」+「编码/清晰度」两个区块，淡入淡出弹出。
final class ManagementWindowController: NSWindowController, NSWindowDelegate {
    // 回调（AppDelegate 接线）
    var onSelectDevice: ((String) -> Void)?
    var onAutoSelect: (() -> Void)?
    var onManualIp: (() -> Void)?
    var onSaveConfig: ((VideoConfig) -> Void)?
    /// 返回当前目标设备（用于列表打勾），由 AppDelegate 提供。
    var currentTarget: (() -> String?)?

    private let deviceListStack = NSStackView()
    private let presetPopup = NSPopUpButton(frame: .zero, pullsDown: false)
    private let codecPopup = NSPopUpButton(frame: .zero, pullsDown: false)
    private var refreshTimer: Timer?

    convenience init() {
        let win = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 360, height: 340),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false)
        win.title = "管理"
        win.isReleasedWhenClosed = false
        win.alphaValue = 0
        self.init(window: win)
        win.delegate = self
        buildUI()
        loadConfig()
    }

    // MARK: - 弹出 / 关闭（淡入淡出）

    func present() {
        guard let win = window else { return }
        refreshDevices()
        startRefreshTimer()
        win.makeKeyAndOrderFront(nil)
        win.alphaValue = 0
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.2
            win.animator().alphaValue = 1
        }
        NSApp.activate(ignoringOtherApps: true)
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.18
            sender.animator().alphaValue = 0
        }, completionHandler: {
            MainActor.assumeIsolated {
                sender.orderOut(nil)
                sender.alphaValue = 1
                self.stopRefreshTimer()
            }
        })
        return false
    }

    // MARK: - UI

    private func buildUI() {
        guard let content = window?.contentView else { return }

        let deviceHeader = makeSectionHeader("设备")
        deviceListStack.orientation = .vertical
        deviceListStack.alignment = .leading
        deviceListStack.spacing = 2

        let autoBtn = NSButton(title: "自动选择（USB 优先）", target: self, action: #selector(autoTapped))
        autoBtn.isBordered = false
        autoBtn.contentTintColor = .controlAccentColor
        let manualBtn = NSButton(title: "手动输入 IP…", target: self, action: #selector(manualTapped))
        manualBtn.isBordered = false
        manualBtn.contentTintColor = .controlAccentColor
        let deviceActions = NSStackView(views: [autoBtn, manualBtn])
        deviceActions.orientation = .horizontal
        deviceActions.spacing = 14

        let codecHeader = makeSectionHeader("编码 / 清晰度")
        presetPopup.addItems(withTitles: ["流畅", "平衡", "清晰"])
        codecPopup.addItems(withTitles: ["H.264", "H.265"])
        presetPopup.target = self
        presetPopup.action = #selector(configChanged)
        codecPopup.target = self
        codecPopup.action = #selector(configChanged)

        let hint = NSTextField(labelWithString: "改档位/编码立即重连生效")
        hint.textColor = .secondaryLabelColor
        hint.font = .systemFont(ofSize: 11)

        let stack = NSStackView(views: [
            deviceHeader, deviceListStack, deviceActions,
            codecHeader, makeRow("清晰度", presetPopup), makeRow("编码", codecPopup), hint,
        ])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 10
        stack.setCustomSpacing(18, after: deviceActions)
        stack.edgeInsets = NSEdgeInsets(top: 18, left: 18, bottom: 18, right: 18)
        stack.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: content.topAnchor),
            stack.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            stack.bottomAnchor.constraint(lessThanOrEqualTo: content.bottomAnchor),
        ])
    }

    private func makeSectionHeader(_ title: String) -> NSTextField {
        let l = NSTextField(labelWithString: title)
        l.font = .boldSystemFont(ofSize: 13)
        return l
    }

    private func makeRow(_ label: String, _ control: NSControl) -> NSStackView {
        let l = NSTextField(labelWithString: label)
        l.translatesAutoresizingMaskIntoConstraints = false
        l.widthAnchor.constraint(equalToConstant: 72).isActive = true
        let row = NSStackView(views: [l, control])
        row.orientation = .horizontal
        row.spacing = 8
        row.alignment = .centerY
        return row
    }

    // MARK: - 设备列表

    @objc private func refreshDevices() {
        deviceListStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        let target = currentTarget?()
        let online = ConnectionManager.listDevices().filter { $0.isOnline }
        if online.isEmpty {
            let lbl = NSTextField(labelWithString: "未检测到设备")
            lbl.textColor = .secondaryLabelColor
            deviceListStack.addArrangedSubview(lbl)
            return
        }
        for d in online {
            let mark = (d.serial == target) ? "✓ " : "   "
            let title = mark + (d.isUsb ? "\(d.serial)（USB）" : "\(d.serial)（WiFi）")
            let b = NSButton(title: title, target: self, action: #selector(deviceSelected(_:)))
            b.isBordered = false
            b.alignment = .left
            b.identifier = NSUserInterfaceItemIdentifier(d.serial)
            deviceListStack.addArrangedSubview(b)
        }
    }

    @objc private func deviceSelected(_ sender: NSButton) {
        guard let serial = sender.identifier?.rawValue else { return }
        onSelectDevice?(serial)
        refreshDevices()
    }

    @objc private func autoTapped() {
        onAutoSelect?()
        refreshDevices()
    }

    @objc private func manualTapped() {
        onManualIp?()
    }

    private func startRefreshTimer() {
        stopRefreshTimer()
        let t = Timer(timeInterval: 2.0, target: self, selector: #selector(refreshDevices), userInfo: nil, repeats: true)
        RunLoop.main.add(t, forMode: .common)
        refreshTimer = t
    }

    private func stopRefreshTimer() {
        refreshTimer?.invalidate()
        refreshTimer = nil
    }

    // MARK: - 编码配置

    private func loadConfig() {
        let config = Settings.load()
        codecPopup.selectItem(at: config.codec == "h264" ? 0 : 1)
        presetPopup.selectItem(at: presetIndex(config))
    }

    @objc private func configChanged() {
        let preset = preset(at: presetPopup.indexOfSelectedItem)
        let codec = codecPopup.indexOfSelectedItem == 0 ? "h264" : "h265"
        let base = preset.config
        let config = VideoConfig(codec: codec, maxSize: base.maxSize, bitRate: base.bitRate, maxFps: base.maxFps)
        Settings.save(config)
        onSaveConfig?(config)
    }

    private func presetIndex(_ config: VideoConfig) -> Int {
        for (i, p) in [VideoPreset.fluent, VideoPreset.balanced, VideoPreset.sharp].enumerated() {
            let c = p.config
            if c.maxSize == config.maxSize && c.bitRate == config.bitRate && c.maxFps == config.maxFps {
                return i
            }
        }
        return 1
    }

    private func preset(at index: Int) -> VideoPreset {
        switch index {
        case 0: return .fluent
        case 2: return .sharp
        default: return .balanced
        }
    }
}
