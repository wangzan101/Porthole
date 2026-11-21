import AppKit
import AndroidMirrorCore

/// 设置窗口：清晰度档位（流畅/平衡/清晰）+ 编码（H.264/H.265）。
/// 选择后立即保存到 UserDefaults 并回调重连，使新参数在下次连接生效。
final class SettingsWindowController: NSWindowController {
    /// 保存后回调（AppDelegate 用它触发 ConnectionManager.disconnect 重连）。
    var onSave: ((VideoConfig) -> Void)?

    private var preset: VideoPreset = .balanced
    private var codec: String = "h265"

    private let presetPopup = NSPopUpButton(frame: .zero, pullsDown: false)
    private let codecPopup = NSPopUpButton(frame: .zero, pullsDown: false)

    convenience init() {
        let win = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 320, height: 180),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false)
        win.title = "设置"
        win.isReleasedWhenClosed = false
        self.init(window: win)
        buildUI()
        loadCurrent()
    }

    private func buildUI() {
        guard let content = window?.contentView else { return }

        presetPopup.addItems(withTitles: Self.presetTitles)
        codecPopup.addItems(withTitles: Self.codecTitles)
        presetPopup.target = self
        presetPopup.action = #selector(controlChanged)
        codecPopup.target = self
        codecPopup.action = #selector(controlChanged)

        let hint = NSTextField(labelWithString: "保存后自动重连，新参数立即生效")
        hint.textColor = .secondaryLabelColor
        hint.font = .systemFont(ofSize: 11)

        let stack = NSStackView(views: [makeRow("清晰度", presetPopup), makeRow("编码", codecPopup), hint])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 14
        stack.edgeInsets = NSEdgeInsets(top: 20, left: 20, bottom: 20, right: 20)
        stack.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: content.topAnchor),
            stack.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            stack.bottomAnchor.constraint(lessThanOrEqualTo: content.bottomAnchor),
        ])
    }

    private func makeRow(_ label: String, _ control: NSControl) -> NSStackView {
        let l = NSTextField(labelWithString: label)
        l.translatesAutoresizingMaskIntoConstraints = false
        l.widthAnchor.constraint(equalToConstant: 80).isActive = true
        let row = NSStackView(views: [l, control])
        row.orientation = .horizontal
        row.spacing = 8
        row.alignment = .centerY
        return row
    }

    /// 从 UserDefaults 读取当前配置，回填 UI。
    private func loadCurrent() {
        let config = Settings.load()
        codec = config.codec
        preset = Self.preset(matching: config)
        codecPopup.selectItem(at: codec == "h264" ? 0 : 1)
        presetPopup.selectItem(at: Self.index(of: preset))
    }

    /// 档位或编码变化：保存并回调重连。
    @objc private func controlChanged() {
        preset = Self.preset(at: presetPopup.indexOfSelectedItem)
        codec = codecPopup.indexOfSelectedItem == 0 ? "h264" : "h265"
        let base = preset.config
        let config = VideoConfig(codec: codec, maxSize: base.maxSize, bitRate: base.bitRate, maxFps: base.maxFps)
        Settings.save(config)
        onSave?(config)
    }

    // MARK: - 档位/编码 与 UI 索引映射

    private static let presetTitles = ["流畅", "平衡", "清晰"]
    private static let codecTitles = ["H.264", "H.265"]

    private static func index(of preset: VideoPreset) -> Int {
        switch preset {
        case .fluent: return 0
        case .balanced: return 1
        case .sharp: return 2
        }
    }

    private static func preset(at index: Int) -> VideoPreset {
        switch index {
        case 0: return .fluent
        case 2: return .sharp
        default: return .balanced
        }
    }

    /// 按 maxSize/bitRate/maxFps 反推档位（忽略 codec，因为 codec 可被单独覆盖）。
    private static func preset(matching config: VideoConfig) -> VideoPreset {
        for p in [VideoPreset.fluent, VideoPreset.balanced, VideoPreset.sharp] {
            let c = p.config
            if c.maxSize == config.maxSize && c.bitRate == config.bitRate && c.maxFps == config.maxFps {
                return p
            }
        }
        return .balanced
    }
}
