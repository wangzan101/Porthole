import AppKit
import PortholeCore

/// 自动更新的「查」和「问」：定时去 GitHub 看最新 Release，同意更新后交给 UpdateInstaller。
/// 自动检查是静默的：查到新版只通过 `onAvailableChanged` 告诉界面（控制台提示条、菜单栏和镜像窗口的小圆点），
/// 不弹窗，所以镜像时也照常查。失败（断网、限流）不打扰用户；手动「检查更新…」才弹窗说结果和错误。
@MainActor
final class UpdateChecker {
    /// 控制台里「自动检查更新」开关的当前值。
    var isAutoCheckEnabled: () -> Bool = { true }
    /// 可以更新到的新版本变了（nil = 没有，或用户跳过了这个版本）。
    var onAvailableChanged: ((ReleaseInfo?) -> Void)?
    /// 新版本已经准备好、马上要退出重开：让 AppDelegate 记下正在镜像的手机，重开后接回去。
    var onWillRelaunch: (() -> Void)? {
        get { installer.onWillRelaunch }
        set { installer.onWillRelaunch = newValue }
    }
    /// 查到的、可以更新到的新版本。
    private(set) var available: ReleaseInfo? {
        didSet { if available != oldValue { onAvailableChanged?(available) } }
    }

    static let downloadPage = URL(string: "https://github.com/wangzan101/Porthole/releases/latest")!

    /// AppDelegate 的 applicationShouldTerminate 交给这里。
    func shouldTerminate() -> NSApplication.TerminateReply { installer.shouldTerminate() }

    private let installer = UpdateInstaller()
    private var timer: Timer?
    private var checking = false

    private var currentVersionString: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
    }
    private var currentVersion: AppVersion { AppVersion(currentVersionString) ?? AppVersion("0")! }

    /// 只有正式签名（Developer ID）的版本才自动检查；开发版直接跳过。
    func start() {
        guard CodeSignature.teamIDOfRunningApp() != nil else {
            print("[update] 开发版（无 Team ID），不自动检查更新")
            return
        }
        if let outcome = UpdateInstaller.cleanUpPreviousAttempt() {
            DispatchQueue.main.async { [weak self] in self?.report(outcome) }
        }
        // 启动后总是查一次（不看上次时间）：「有新版」的提示只存在内存里，重开后要重新查出来。
        DispatchQueue.main.asyncAfter(deadline: .now() + 10) { [weak self] in self?.autoCheckIfDue(force: true) }
        // 每小时看一眼是否满 24 小时，这样睡眠唤醒后、长时间挂着也能按天检查。
        timer = Timer.scheduledTimer(withTimeInterval: 3600, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.autoCheckIfDue() }
        }
    }

    private func autoCheckIfDue(force: Bool = false) {
        guard !installer.isBusy,
              UpdatePolicy.shouldAutoCheck(enabled: isAutoCheckEnabled(),
                                           lastCheck: force ? nil : AppPreferences.lastUpdateCheck, now: Date()) else { return }
        checkNow(manual: false)
    }

    /// 直接开始更新到已经查到的新版本（控制台的「更新」按钮、菜单里的「更新到 X…」）。
    func installAvailable() {
        guard let release = available else { checkNow(manual: true); return }
        installer.install(release)
    }

    /// 跳过已经查到的这个版本：提示收起来，出下一个版本前不再提醒；手动「检查更新…」照样能看到。
    func skipAvailable() {
        guard let release = available else { return }
        AppPreferences.skippedUpdateVersion = release.version.description
        available = nil
    }

    func checkNow(manual: Bool) {
        if installer.isBusy {
            if manual { installer.bringToFront() }
            return
        }
        guard !checking else { return }
        if manual && CodeSignature.teamIDOfRunningApp() == nil {
            info("开发版不支持自动更新", "这是本地构建的开发版本，请从 GitHub 下载正式版。")
            return
        }
        checking = true
        var request = URLRequest(url: AppPreferences.updateFeedURL, timeoutInterval: 20)
        request.setValue("Porthole/\(currentVersionString)", forHTTPHeaderField: "User-Agent")
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        URLSession.shared.dataTask(with: request) { data, response, error in
            let status = (response as? HTTPURLResponse)?.statusCode
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    self.checking = false
                    self.handle(data: data, status: status, error: error, manual: manual)
                }
            }
        }.resume()
    }

    private func handle(data: Data?, status: Int?, error: Error?, manual: Bool) {
        if let error {
            print("[update] 检查失败：\(error.localizedDescription)")
            if manual { info("无法检查更新", "连不上更新服务器，请检查网络后再试。\n（\(error.localizedDescription)）") }
            return
        }
        if let status, status != 200 {
            print("[update] 检查失败：HTTP \(status)")
            if manual {
                let detail = status == 403 || status == 429 ? "请求太频繁，请稍后再试。" : "更新服务器返回了错误（HTTP \(status)）。"
                info("无法检查更新", detail)
            }
            return
        }
        guard let data, let release = ReleaseInfo.parse(data) else {
            print("[update] 检查失败：无法解析 Release 信息")
            if manual { info("无法检查更新", "没有读到有效的版本信息，请稍后再试。") }
            return
        }
        AppPreferences.lastUpdateCheck = Date()
        let current = currentVersion
        print("[update] 最新 \(release.version)，当前 \(current)")
        guard UpdatePolicy.shouldNotify(latest: release.version, current: current,
                                        skipped: AppPreferences.skippedUpdateVersion, manual: manual) else {
            available = nil
            if manual { info("已是最新版本", "Porthole \(current) 是目前最新的版本。") }
            return
        }
        available = release
        // 自动检查到此为止：界面上已经有提示了，不弹窗打断用户。手动检查才当场问。
        if manual { ask(release, current: current) }
    }

    /// 手动检查到新版：「Porthole X 已发布」，立即更新 / 稍后 / 跳过这个版本。
    private func ask(_ release: ReleaseInfo, current: AppVersion) {
        let alert = NSAlert()
        alert.messageText = "Porthole \(release.version) 已发布"
        alert.informativeText = "你现在用的是 \(current)。更新时 Porthole 会退出再自动打开，正在镜像的手机会自动接回，设置都会保留。"
        alert.addButton(withTitle: "立即更新")
        alert.addButton(withTitle: "稍后")
        alert.addButton(withTitle: "跳过这个版本")
        let notes = release.notes.trimmingCharacters(in: .whitespacesAndNewlines)
        if !notes.isEmpty { alert.accessoryView = Self.notesView(notes) }
        NSApp.activate()
        switch alert.runModal() {
        case .alertFirstButtonReturn:
            installer.install(release)
        case .alertThirdButtonReturn:
            skipAvailable()
        default:
            break  // 稍后：界面上的更新提示留着，随时可以点
        }
    }

    /// 更新说明：可滚动、只读，长说明不会把弹窗撑得很高。
    private static func notesView(_ notes: String) -> NSView {
        let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 360, height: 140))
        scroll.hasVerticalScroller = true
        scroll.borderType = .bezelBorder
        let text = NSTextView(frame: scroll.bounds)
        text.isEditable = false
        text.isSelectable = true
        text.drawsBackground = false
        text.textContainerInset = NSSize(width: 4, height: 6)
        text.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        text.string = notes
        text.autoresizingMask = [.width]
        scroll.documentView = text
        return scroll
    }

    /// 上次更新的替换脚本没成功：脚本跑的时候 Porthole 已经退出了，只能这次启动时说。
    private func report(_ outcome: UpdateOutcome) {
        let detail: String
        switch outcome {
        case .ok:
            return
        case .timeout:
            detail = "Porthole 退出得太慢，更新被取消了。你现在的版本不受影响，可以再点「检查更新…」重试。"
        case .moveFailed:
            detail = "没能替换 Porthole。可能是 macOS 不允许修改「应用程序」里的 App（系统设置 → 隐私与安全性 → App 管理）。你现在的版本不受影响，也可以下载新版后手动替换。"
        case .restoreFailed:
            detail = "替换时出了问题，Porthole 现在是从一个隐藏的临时位置打开的。请从下载页重新下载，拖进「应用程序」文件夹。"
        }
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "上次更新没有完成"
        alert.informativeText = detail + "\n详细记录在 ~/Library/Logs/Porthole/update.log。"
        alert.addButton(withTitle: "打开下载页")
        alert.addButton(withTitle: "关闭")
        NSApp.activate()
        if alert.runModal() == .alertFirstButtonReturn { NSWorkspace.shared.open(Self.downloadPage) }
    }

    private func info(_ title: String, _ message: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        NSApp.activate()
        alert.runModal()
    }
}
