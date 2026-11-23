import AppKit
import AndroidMirrorCore

/// 镜像窗口上的连接状态浮层：连接中 / 重连中 / 等待设备 / 失败（重试）。
/// 画面正常时隐藏；显示时铺满视频区并吞掉鼠标事件，避免误触发送到手机。
final class StatusOverlayView: NSView {
    var onRetry: (() -> Void)?
    var onDisconnect: (() -> Void)?

    private let spinner = NSProgressIndicator()
    private let icon = NSImageView()
    private let titleLabel = NSTextField(labelWithString: "")
    private let detailLabel = NSTextField(wrappingLabelWithString: "")
    private lazy var retryButton = NSButton(title: "重试", target: self, action: #selector(retryTapped))
    private lazy var disconnectButton = NSButton(title: "断开", target: self, action: #selector(disconnectTapped))

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.backgroundColor = NSColor.black.withAlphaComponent(0.6).cgColor

        spinner.style = .spinning
        spinner.controlSize = .regular
        spinner.appearance = NSAppearance(named: .darkAqua)

        icon.image = NSImage(systemSymbolName: "exclamationmark.triangle.fill", accessibilityDescription: "错误")
        icon.symbolConfiguration = .init(pointSize: 28, weight: .regular)
        icon.contentTintColor = .systemOrange

        titleLabel.font = .systemFont(ofSize: 15, weight: .semibold)
        titleLabel.textColor = .white
        titleLabel.alignment = .center

        detailLabel.font = .systemFont(ofSize: 12)
        detailLabel.textColor = NSColor.white.withAlphaComponent(0.75)
        detailLabel.alignment = .center
        detailLabel.preferredMaxLayoutWidth = 260

        retryButton.bezelStyle = .rounded
        retryButton.keyEquivalent = "\r"
        disconnectButton.bezelStyle = .rounded
        for b in [retryButton, disconnectButton] { b.appearance = NSAppearance(named: .darkAqua) }

        let buttons = NSStackView(views: [disconnectButton, retryButton])
        buttons.orientation = .horizontal
        buttons.spacing = 8

        let stack = NSStackView(views: [spinner, icon, titleLabel, detailLabel, buttons])
        stack.orientation = .vertical
        stack.alignment = .centerX
        stack.spacing = 10
        stack.setCustomSpacing(16, after: detailLabel)
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.centerXAnchor.constraint(equalTo: centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: centerYAnchor),
            stack.leadingAnchor.constraint(greaterThanOrEqualTo: leadingAnchor, constant: 20),
            stack.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -20),
            detailLabel.widthAnchor.constraint(lessThanOrEqualToConstant: 260),
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    /// 按连接状态更新内容；streaming 时淡出隐藏。
    func show(_ state: ConnectionState) {
        let visible = state != .streaming
        if visible {
            titleLabel.stringValue = state.title
            detailLabel.stringValue = state.detail ?? ""
            detailLabel.isHidden = (state.detail ?? "").isEmpty
            let failed: Bool = { if case .failed = state { return true } else { return false } }()
            icon.isHidden = !failed
            spinner.isHidden = !state.isBusy
            if state.isBusy { spinner.startAnimation(nil) } else { spinner.stopAnimation(nil) }
            retryButton.isHidden = !failed
            disconnectButton.title = failed ? "关闭" : "取消"
        }
        guard visible == isHidden || alphaValue != (visible ? 1 : 0) else { return }
        if visible { isHidden = false }
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.2
            animator().alphaValue = visible ? 1 : 0
        }, completionHandler: { [weak self] in
            MainActor.assumeIsolated {
                if !visible { self?.isHidden = true }
            }
        })
    }

    // 吞掉鼠标事件（按钮除外），不让点击穿透到 MirrorView。
    override func mouseDown(with event: NSEvent) {}
    override func mouseUp(with event: NSEvent) {}
    override func mouseDragged(with event: NSEvent) {}
    override func scrollWheel(with event: NSEvent) {}

    @objc private func retryTapped() { onRetry?() }
    @objc private func disconnectTapped() { onDisconnect?() }
}
