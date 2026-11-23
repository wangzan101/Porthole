import AppKit
import QuartzCore
import AndroidMirrorCore

/// 一台设备的镜像窗口：Metal 画面 + 底部导航条 + 连接状态浮层。
/// 只管界面（宽高比、底栏动画、浮层），连接与输入逻辑在 MirrorSession。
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
    private var navBarExpanded = false
    private var navBarHeightConstraint: NSLayoutConstraint!
    private var navBarAnimTimer: Timer?
    private var navBarAnimStart: CFTimeInterval = 0
    private var navBarAnimFromH: CGFloat = 0
    private var navBarAnimToH: CGFloat = 0
    private var mouseMonitor: Any?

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
        win.acceptsMouseMovedEvents = true
        win.backgroundColor = .black
        super.init(window: win)
        win.delegate = self

        let container = NSView(frame: initial)
        for v in [mirrorView, navBar, overlay] as [NSView] {
            v.translatesAutoresizingMaskIntoConstraints = false
            container.addSubview(v)
        }
        navBarHeightConstraint = navBar.heightAnchor.constraint(equalToConstant: 0)
        NSLayoutConstraint.activate([
            mirrorView.topAnchor.constraint(equalTo: container.topAnchor),
            mirrorView.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            mirrorView.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            mirrorView.bottomAnchor.constraint(equalTo: navBar.topAnchor),
            navBar.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            navBar.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            navBar.bottomAnchor.constraint(equalTo: container.bottomAnchor),
            navBarHeightConstraint,
            overlay.topAnchor.constraint(equalTo: mirrorView.topAnchor),
            overlay.bottomAnchor.constraint(equalTo: mirrorView.bottomAnchor),
            overlay.leadingAnchor.constraint(equalTo: mirrorView.leadingAnchor),
            overlay.trailingAnchor.constraint(equalTo: mirrorView.trailingAnchor),
        ])
        win.contentView = container
        navBar.alphaValue = 0
        navBar.isHidden = true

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

        mouseMonitor = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged, .rightMouseDragged]) { [weak self] event in
            MainActor.assumeIsolated { self?.handleMouseMoved(event) }
            return event
        }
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
        if let m = mouseMonitor { NSEvent.removeMonitor(m) }
        mouseMonitor = nil
        navBarAnimTimer?.invalidate()
        navBarAnimTimer = nil
        onClose?()
        onClose = nil
    }

    // MARK: - 宽高比

    /// 按当前视频尺寸 + 底栏高度重设窗口宽高比与高度（顶部锚定，底部随底栏伸缩）。
    private func applyVideoAspectRatio(navH: CGFloat? = nil) {
        guard let window else { return }
        let vw = CGFloat(videoWidth)
        let vh = CGFloat(videoHeight)
        guard vw > 0, vh > 0 else { return }
        let h = navH ?? (navBarExpanded ? navBarHeight : 0)
        window.contentAspectRatio = NSSize(width: vw, height: vh + h)
        let curW = mirrorView.bounds.width
        guard curW > 0 else { return }
        let targetVideoH = curW * vh / vw
        var frame = window.frame
        let contentH = window.contentView?.frame.height ?? 0
        let chrome = contentH > 0 ? frame.height - contentH : 0
        let oldMaxY = frame.maxY
        frame.size.height = targetVideoH + h + chrome
        frame.origin.y = oldMaxY - frame.size.height // 顶部锚定
        window.setFrame(frame, display: true)
    }

    // MARK: - 底部导航条

    /// 鼠标接近底部时展开导航条（滞回防窗口高度变化抖动）。
    private func handleMouseMoved(_ event: NSEvent) {
        guard event.window === window else { return }
        let p = event.locationInWindow
        let showThreshold: CGFloat = 28
        let hideThreshold: CGFloat = navBarHeight + 48
        let threshold = navBarExpanded ? hideThreshold : showThreshold
        setNavBarVisible(p.y >= 0 && p.y <= threshold)
    }

    private func setNavBarVisible(_ visible: Bool) {
        guard visible != navBarExpanded else { return }
        navBarExpanded = visible
        navBar.isHidden = false
        navBarAnimFromH = navBarHeightConstraint.constant
        navBarAnimToH = visible ? navBarHeight : 0
        navBarAnimStart = CACurrentMediaTime()
        if navBarAnimTimer == nil {
            let timer = Timer(timeInterval: 1.0 / 60.0, target: self, selector: #selector(navBarTick), userInfo: nil, repeats: true)
            RunLoop.main.add(timer, forMode: .common)
            navBarAnimTimer = timer
        }
    }

    /// 每帧更新底栏高度 + 窗口高度 + 图标透明度（easeInOutCubic，250ms，可中断）。
    @objc private func navBarTick() {
        let duration: TimeInterval = 0.25
        let t = min(1.0, (CACurrentMediaTime() - navBarAnimStart) / duration)
        let e: Double = t < 0.5 ? (4 * t * t * t) : (1 - pow(-2 * t + 2, 3) / 2)
        let navH = navBarAnimFromH + (navBarAnimToH - navBarAnimFromH) * CGFloat(e)
        navBarHeightConstraint.constant = navH
        navBar.alphaValue = navBarAnimToH == 0 ? CGFloat(1 - e) : CGFloat(e)
        applyVideoAspectRatio(navH: navH)
        if t >= 1.0 {
            navBarAnimTimer?.invalidate()
            navBarAnimTimer = nil
            if navBarAnimToH == 0 { navBar.isHidden = true }
        }
    }
}
