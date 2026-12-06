import AppKit

/// 底部导航条：返回 / 主页 / 多任务 / 设置四个 SF Symbols 按钮。
/// 外观跟窗口标题栏一致（标题栏材质，随浅色 / 深色模式和窗口是否激活变化），顶部一条分隔线。
/// 由 MirrorWindowController 控制显隐（默认隐藏，鼠标接近底部浮现）。
final class NavigationBar: NSVisualEffectView {
    var onBack: (() -> Void)?
    var onHome: (() -> Void)?
    var onRecents: (() -> Void)?
    var onSettings: (() -> Void)?

    init() {
        super.init(frame: .zero)
        material = .titlebar
        blendingMode = .behindWindow
        state = .followsWindowActiveState
        wantsLayer = true
        layer?.masksToBounds = true

        let separator = NSBox()
        separator.boxType = .separator
        separator.translatesAutoresizingMaskIntoConstraints = false
        addSubview(separator)
        NSLayoutConstraint.activate([
            separator.topAnchor.constraint(equalTo: topAnchor),
            separator.leadingAnchor.constraint(equalTo: leadingAnchor),
            separator.trailingAnchor.constraint(equalTo: trailingAnchor),
        ])

        let back = makeButton("chevron.left", hint: "返回")
        let home = makeButton("house.fill", hint: "主页")
        let recents = makeButton("square.on.square", hint: "多任务")
        let settings = makeButton("gearshape", hint: "设置")
        back.target = self
        back.action = #selector(backTapped)
        home.target = self
        home.action = #selector(homeTapped)
        recents.target = self
        recents.action = #selector(recentsTapped)
        settings.target = self
        settings.action = #selector(settingsTapped)

        let stack = NSStackView(views: [back, home, recents, settings])
        stack.orientation = .horizontal
        stack.distribution = .fillEqually
        stack.spacing = 0
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor),
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    private func makeButton(_ symbol: String, hint: String) -> NSButton {
        let b = NSButton()
        b.image = NSImage(systemSymbolName: symbol, accessibilityDescription: hint)
        b.imagePosition = .imageOnly
        b.isBordered = false
        b.bezelStyle = .regularSquare
        b.contentTintColor = .labelColor
        b.imageScaling = .scaleProportionallyDown
        b.toolTip = hint
        b.translatesAutoresizingMaskIntoConstraints = false
        let minW = b.widthAnchor.constraint(greaterThanOrEqualToConstant: 44)
        minW.priority = .defaultHigh
        minW.isActive = true
        let minH = b.heightAnchor.constraint(greaterThanOrEqualToConstant: 40)
        minH.priority = .defaultHigh
        minH.isActive = true
        return b
    }

    @objc private func backTapped() { onBack?() }
    @objc private func homeTapped() { onHome?() }
    @objc private func recentsTapped() { onRecents?() }
    @objc private func settingsTapped() { onSettings?() }
}
