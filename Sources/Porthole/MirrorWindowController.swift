import AppKit
import PortholeCore

/// 一台设备的镜像窗口：Metal 画面 + 标题栏右侧的导航按钮 + 连接状态浮层。
/// 只管界面（宽高比、导航按钮、浮层），连接与输入逻辑在 MirrorSession。
final class MirrorWindowController: NSWindowController, NSWindowDelegate {
    let mirrorView: MirrorView
    let renderer: MetalRenderer
    let navBar = NavigationBar()
    let overlay = StatusOverlayView(frame: .zero)

    /// 窗口被关闭（红色按钮 / ⌘W / 断开）时回调。
    var onClose: (() -> Void)?
    /// 窗口失去键盘焦点（切到别的窗口 / App）时回调。
    var onResignKey: (() -> Void)?
    /// 窗口成为键盘焦点时回调（AppDelegate 据此决定菜单 / 剪贴板发给哪台设备）。
    var onBecomeKey: (() -> Void)?

    /// 已应用到窗口宽高比的视频尺寸。
    private var videoWidth = 0
    private var videoHeight = 0

    /// 没有记住位置的新窗口按已打开窗口数错开，避免多台设备叠在一起。
    init(serial: String, title: String, cascadeIndex: Int = 0) {
        let initial = NSRect(x: 0, y: 0, width: 360, height: 780)
        mirrorView = MirrorView(frame: initial)
        guard let r = MetalRenderer(view: mirrorView) else { fatalError("Metal 不可用") }
        renderer = r

        let win = NSWindow(contentRect: initial,
            styleMask: [.titled, .closable, .resizable, .miniaturizable],
            backing: .buffered, defer: false)
        win.title = title // 不显示在标题栏（让位给导航按钮），但「窗口」菜单和辅助功能仍用它
        win.titleVisibility = .hidden
        // 红绿灯 + 四个按钮放得下的最小宽度。
        win.minSize = NSSize(width: 100 + navBar.frame.width, height: 200)
        win.isReleasedWhenClosed = false
        win.backgroundColor = .black
        super.init(window: win)
        win.delegate = self

        let accessory = NSTitlebarAccessoryViewController()
        accessory.view = navBar
        accessory.layoutAttribute = .trailing
        win.addTitlebarAccessoryViewController(accessory)

        let container = NSView(frame: initial)
        for v in [mirrorView, overlay] as [NSView] {
            v.translatesAutoresizingMaskIntoConstraints = false
            container.addSubview(v)
        }
        NSLayoutConstraint.activate([
            mirrorView.topAnchor.constraint(equalTo: container.topAnchor),
            mirrorView.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            mirrorView.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            mirrorView.bottomAnchor.constraint(equalTo: container.bottomAnchor),
            overlay.topAnchor.constraint(equalTo: mirrorView.topAnchor),
            overlay.bottomAnchor.constraint(equalTo: mirrorView.bottomAnchor),
            overlay.leadingAnchor.constraint(equalTo: mirrorView.leadingAnchor),
            overlay.trailingAnchor.constraint(equalTo: mirrorView.trailingAnchor),
        ])
        win.contentView = container

        // 按设备记住窗口位置与宽度（高度随宽高比自动算）。
        win.setFrameAutosaveName("mirror-\(serial)")
        if win.frame.origin == .zero {
            win.center()
            if cascadeIndex > 0 {
                win.setFrameOrigin(NSPoint(x: win.frame.minX + CGFloat(cascadeIndex) * 40,
                                           y: win.frame.minY - CGFloat(cascadeIndex) * 30))
            }
        }
        win.makeFirstResponder(mirrorView)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func setTitle(_ title: String) {
        window?.title = title
    }

    func show(state: ConnectionState) {
        overlay.show(state)
    }

    /// 视频尺寸变化（首帧 / 旋转）时重设窗口宽高比。
    func setVideoSize(width: Int, height: Int) {
        guard width > 0, height > 0, width != videoWidth || height != videoHeight else { return }
        videoWidth = width
        videoHeight = height
        applyVideoAspectRatio()
    }

    // MARK: - NSWindowDelegate

    func windowDidBecomeKey(_ notification: Notification) {
        onBecomeKey?()
    }

    func windowDidResignKey(_ notification: Notification) {
        onResignKey?()
    }

    func windowWillClose(_ notification: Notification) {
        mirrorView.cancelActiveGestures()
        onClose?()
        onClose = nil
    }

    // MARK: - 宽高比

    /// 内容区只有画面，直接让系统在拖动缩放时保持视频比例；再按当前宽度把高度调到位（顶部锚定）。
    private func applyVideoAspectRatio() {
        guard let window, videoWidth > 0, videoHeight > 0 else { return }
        let vw = CGFloat(videoWidth)
        let vh = CGFloat(videoHeight)
        window.contentAspectRatio = NSSize(width: vw, height: vh)
        let curW = mirrorView.bounds.width
        guard curW > 0 else { return }
        let content = NSRect(x: 0, y: 0, width: curW, height: (curW * vh / vw).rounded())
        var frame = window.frameRect(forContentRect: content)
        frame.origin.x = window.frame.minX
        frame.origin.y = window.frame.maxY - frame.height // 顶部锚定
        window.setFrame(frame, display: true)
    }
}
