import AppKit
import AndroidMirrorCore

/// 一台设备的镜像窗口：Metal 画面 + 底部导航条 + 连接状态浮层。
/// 只管界面（宽高比、常驻导航条、浮层），连接与输入逻辑在 MirrorSession。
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

    private let navBarHeight: CGFloat = 44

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
        win.title = title
        win.isReleasedWhenClosed = false
        win.backgroundColor = .black
        super.init(window: win)
        win.delegate = self

        let container = NSView(frame: initial)
        for v in [mirrorView, navBar, overlay] as [NSView] {
            v.translatesAutoresizingMaskIntoConstraints = false
            container.addSubview(v)
        }
        NSLayoutConstraint.activate([
            mirrorView.topAnchor.constraint(equalTo: container.topAnchor),
            mirrorView.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            mirrorView.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            mirrorView.bottomAnchor.constraint(equalTo: navBar.topAnchor),
            navBar.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            navBar.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            navBar.bottomAnchor.constraint(equalTo: container.bottomAnchor),
            navBar.heightAnchor.constraint(equalToConstant: navBarHeight),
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
        onClose?()
        onClose = nil
    }

    // MARK: - 宽高比

    /// 拖动缩放时保持画面比例：导航条高度固定，所以不能用 contentAspectRatio（它会连导航条一起等比缩放，画面被拉伸）。
    /// 主要拖宽度就按宽度算高度，主要拖高度就按高度算宽度。
    func windowWillResize(_ sender: NSWindow, to frameSize: NSSize) -> NSSize {
        guard videoWidth > 0, videoHeight > 0 else { return frameSize }
        let vw = CGFloat(videoWidth)
        let vh = CGFloat(videoHeight)
        let fixedH = navBarHeight + chromeHeight(sender)
        let dw = abs(frameSize.width - sender.frame.width)
        let dh = abs(frameSize.height - sender.frame.height)
        if dh > dw {
            let videoH = max(frameSize.height - fixedH, 1)
            return NSSize(width: (videoH * vw / vh).rounded(), height: frameSize.height)
        }
        return NSSize(width: frameSize.width, height: (frameSize.width * vh / vw).rounded() + fixedH)
    }

    /// 标题栏高度（窗口高度 − 内容高度）。
    private func chromeHeight(_ window: NSWindow) -> CGFloat {
        let contentH = window.contentView?.frame.height ?? 0
        return contentH > 0 ? window.frame.height - contentH : 0
    }

    /// 按当前视频尺寸重设窗口高度（顶部锚定，宽度不变）。
    private func applyVideoAspectRatio() {
        guard let window else { return }
        let vw = CGFloat(videoWidth)
        let vh = CGFloat(videoHeight)
        guard vw > 0, vh > 0 else { return }
        let curW = mirrorView.bounds.width
        guard curW > 0 else { return }
        var frame = window.frame
        let oldMaxY = frame.maxY
        frame.size.height = (curW * vh / vw).rounded() + navBarHeight + chromeHeight(window)
        frame.origin.y = oldMaxY - frame.size.height // 顶部锚定
        window.setFrame(frame, display: true)
    }
}
