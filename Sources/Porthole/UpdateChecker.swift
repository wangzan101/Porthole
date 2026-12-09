import AppKit
import PortholeCore

/// 自动更新的「查」和「问」：定时去 GitHub 看最新 Release，有新版弹窗问用户，同意了交给 UpdateInstaller。
/// 自动检查失败（断网、限流）不打扰用户；手动「检查更新…」才把结果和错误说出来。
@MainActor
final class UpdateChecker {
    /// 控制台里「自动检查更新」开关的当前值。
    var isAutoCheckEnabled: () -> Bool = { true }
    /// 有没有手机正在镜像：镜像时不自动弹窗，免得抢走键盘、一按回车就开始更新。
    var isMirroring: () -> Bool = { false }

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
        DispatchQueue.main.asyncAfter(deadline: .now() + 10) { [weak self] in self?.autoCheckIfDue() }
        // 每小时看一眼是否满 24 小时，这样睡眠唤醒后、长时间挂着也能按天检查。
        timer = Timer.scheduledTimer(withTimeInterval: 3600, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.autoCheckIfDue() }
        }
    }

    private func autoCheckIfDue() {
        guard !installer.isBusy,
              UpdatePolicy.shouldAutoCheck(enabled: isAutoCheckEnabled(), mirroring: isMirroring(),
                                           lastCheck: AppPreferences.lastUpdateCheck, now: Date()) else { return }
        checkNow(manual: false)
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
        // 查的这十几秒里用户开始镜像了：这次先不弹，也不记检查时间，下个小时再来。
        if !manual && isMirroring() { return }
        AppPreferences.lastUpdateCheck = Date()
        let current = currentVersion
        print("[update] 最新 \(release.version)，当前 \(current)")
        guard UpdatePolicy.shouldNotify(latest: release.version, current: current,
                                        skipped: AppPreferences.skippedUpdateVersion, manual: manual) else {
            if manual { info("已是最新版本", "Porthole \(current) 是目前最新的版本。") }
            return
        }
        ask(release, current: current, manual: manual)
    }

    /// 「Porthole X 已发布」：立即更新 / 稍后 / 跳过这个版本。
    private func ask(_ release: ReleaseInfo, current: AppVersion, manual: Bool) {
        let alert = NSAlert()
        alert.messageText = "Porthole \(release.version) 已发布"
        alert.informativeText = "你现在用的是 \(current)。更新时 Porthole 会退出再自动打开，正在镜像的手机会断开，设置都会保留。"
        let update = alert.addButton(withTitle: "立即更新")
        let later = alert.addButton(withTitle: "稍后")
        alert.addButton(withTitle: "跳过这个版本")
        if !manual {
            // 自动弹出的提醒不让回车直接开始更新：用户可能正在别处打字。回车不做事，Esc 等于「稍后」。
            update.keyEquivalent = ""
            later.keyEquivalent = "\u{1b}"
        }
        let notes = release.notes.trimmingCharacters(in: .whitespacesAndNewlines)
        if !notes.isEmpty { alert.accessoryView = Self.notesView(notes) }
        NSApp.activate()
        switch alert.runModal() {
        case .alertFirstButtonReturn:
            installer.install(release)
        case .alertThirdButtonReturn:
            AppPreferences.skippedUpdateVersion = release.version.description
        default:
            break  // 稍后：下一次（24 小时后）检查时再提醒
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
