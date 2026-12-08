import AppKit

/// 导航按钮：返回 / 主页 / 多任务 / 设置四个 SF Symbols 按钮，放在镜像窗口标题栏右侧
/// （NSTitlebarAccessoryViewController，见 MirrorWindowController），跟 iPhone 镜像一样不另占一条底栏。
final class NavigationBar: NSView {
    var onBack: (() -> Void)?
    var onHome: (() -> Void)?
    var onRecents: (() -> Void)?
    var onSettings: (() -> Void)?

    /// 标题栏的标准高度；按钮和它一样高，标题栏不会被撑高。
    static let height: CGFloat = 28
    private static let buttonWidth: CGFloat = 30
    private static let trailingPadding: CGFloat = 6

    init() {
        let buttons = [("chevron.left", "返回"), ("house", "主页"),
                       ("square.on.square", "多任务"), ("gearshape", "设置")]
        let width = CGFloat(buttons.count) * Self.buttonWidth + Self.trailingPadding
        super.init(frame: NSRect(x: 0, y: 0, width: width, height: Self.height))

        let actions: [Selector] = [#selector(backTapped), #selector(homeTapped),
                                   #selector(recentsTapped), #selector(settingsTapped)]
        let views = zip(buttons, actions).map { item, action in
            let b = makeButton(item.0, hint: item.1)
            b.target = self
            b.action = action
            return b
        }
        let stack = NSStackView(views: views)
        stack.orientation = .horizontal
        stack.spacing = 0
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -Self.trailingPadding),
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    private func makeButton(_ symbol: String, hint: String) -> NSButton {
        let b = NSButton()
        let config = NSImage.SymbolConfiguration(pointSize: 13, weight: .medium)
        b.image = NSImage(systemSymbolName: symbol, accessibilityDescription: hint)?.withSymbolConfiguration(config)
        b.imagePosition = .imageOnly
        b.isBordered = false
        b.bezelStyle = .regularSquare
        b.contentTintColor = .secondaryLabelColor
        b.toolTip = hint
        b.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            b.widthAnchor.constraint(equalToConstant: Self.buttonWidth),
            b.heightAnchor.constraint(equalToConstant: Self.height),
        ])
        return b
    }

    @objc private func backTapped() { onBack?() }
    @objc private func homeTapped() { onHome?() }
    @objc private func recentsTapped() { onRecents?() }
    @objc private func settingsTapped() { onSettings?() }
}
