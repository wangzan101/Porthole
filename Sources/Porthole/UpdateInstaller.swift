import AppKit
import PortholeCore

/// 自动更新的「装」：下载 DMG → 挂载 → 校验签名和公证 → 复制到旁边 → 退出后由小脚本换掉旧 App 并重新打开。
///
/// 底线：校验不过绝不安装；替换失败要把旧版放回原处，用户手里始终有一个能用的 Porthole。
@MainActor
final class UpdateInstaller: NSObject {
    private enum Phase { case idle, downloading, preparing, swapping }
    private var phase = Phase.idle
    var isBusy: Bool { phase != .idle }
    /// 准备阶段用户要退出：等准备结束（不装）再退，免得在「应用程序」里留下复制了一半的 App。
    private var quitRequested = false
    private var panel: NSPanel?
    private var statusLabel: NSTextField?
    private var progressBar: NSProgressIndicator?
    private var downloadTask: URLSessionDownloadTask?
    private var progressObservation: NSKeyValueObservation?
    private var workDir: URL?
    /// 新版本已就位、马上要退出重开时调用一次。
    var onWillRelaunch: (() -> Void)?

    func bringToFront() {
        NSApp.activate()
        panel?.makeKeyAndOrderFront(nil)
    }

    func install(_ release: ReleaseInfo) {
        guard !isBusy else { bringToFront(); return }
        let appURL = Bundle.main.bundleURL
        let parent = appURL.deletingLastPathComponent()
        switch InstallLocation.evaluate(appPath: appURL.path,
                                        parentWritable: FileManager.default.isWritableFile(atPath: parent.path)) {
        case .runningFromDiskImage:
            fail("请先把 Porthole 拖进「应用程序」文件夹",
                 "现在 Porthole 是直接从安装盘或临时位置运行的，没法原地更新。把它拖进「应用程序」文件夹后再打开，就能自动更新了。也可以直接下载新版。",
                 release)
            return
        case .notWritable:
            fail("没有权限替换当前的 Porthole",
                 "Porthole 所在的文件夹（\(parent.path)）不允许写入。可以下载新版后手动替换。",
                 release)
            return
        case .replaceable:
            break
        }
        guard let teamID = CodeSignature.teamIDOfRunningApp(), let bundleID = Bundle.main.bundleIdentifier else {
            fail("开发版不支持自动更新", "这是本地构建的开发版本，请从 GitHub 下载正式版。", release)
            return
        }

        phase = .downloading
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("PortholeUpdate-\(UUID().uuidString)")
        workDir = dir
        showPanel(version: release.version)

        let task = URLSession.shared.downloadTask(with: release.dmgURL) { location, response, error in
            // 临时文件在回调返回后就会被删，必须在这里同步挪走。
            var result: Result<URL, UpdateError>
            if let error {
                result = .failure((error as? URLError)?.code == .cancelled ? .cancelled : .download(error.localizedDescription))
            } else if let http = response as? HTTPURLResponse, http.statusCode != 200 {
                result = .failure(.download("服务器返回 HTTP \(http.statusCode)"))
            } else if let location {
                do {
                    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
                    let dmg = dir.appendingPathComponent("Porthole.dmg")
                    try FileManager.default.moveItem(at: location, to: dmg)
                    result = .success(dmg)
                } catch {
                    result = .failure(.download(error.localizedDescription))
                }
            } else {
                result = .failure(.download("没有收到文件"))
            }
            let final = result
            DispatchQueue.main.async {
                MainActor.assumeIsolated { self.downloaded(final, release: release, teamID: teamID, bundleID: bundleID) }
            }
        }
        downloadTask = task
        progressObservation = task.progress.observe(\.fractionCompleted) { [weak self] progress, _ in
            let fraction = progress.fractionCompleted
            DispatchQueue.main.async {
                MainActor.assumeIsolated { self?.progressBar?.doubleValue = fraction }
            }
        }
        task.resume()
    }

    private func downloaded(_ result: Result<URL, UpdateError>, release: ReleaseInfo, teamID: String, bundleID: String) {
        progressObservation = nil
        downloadTask = nil
        switch result {
        case .failure(.cancelled):
            finish()
        case .failure(let e):
            finish()
            fail("下载更新失败", "\(e.message)\n你现在的版本不受影响。", release)
        case .success(let dmg):
            phase = .preparing
            setStatus("正在校验更新包…", indeterminate: true)
            let current = Bundle.main.bundleURL
            let dir = workDir!
            Task.detached {
                let staged = Self.prepare(dmg: dmg, workDir: dir, replacing: current, teamID: teamID,
                                          bundleID: bundleID, expected: release.version)
                await MainActor.run { self.prepared(staged, release: release) }
            }
        }
    }

    private func prepared(_ result: Result<URL, UpdateError>, release: ReleaseInfo) {
        if quitRequested {
            // 准备期间用户点了退出：不装了，清理后按用户的意思退出。
            if case .success(let staged) = result { try? FileManager.default.removeItem(at: staged) }
            finish()
            NSApp.reply(toApplicationShouldTerminate: true)
            return
        }
        switch result {
        case .failure(let e):
            finish()
            fail("更新包校验失败，已取消安装", "\(e.message)\n你现在的版本不受影响。", release)
        case .success(let staged):
            setStatus("即将重新打开 Porthole…", indeterminate: true)
            phase = .swapping
            do {
                try launchSwapScript(newApp: staged)
            } catch {
                phase = .preparing
                try? FileManager.default.removeItem(at: staged)
                finish()
                fail("无法完成更新", "\(error.localizedDescription)\n你现在的版本不受影响。", release)
                return
            }
            onWillRelaunch?()
            // 脚本等这个进程退出后再替换；正常退出流程会断开所有镜像。
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { NSApp.terminate(nil) }
        }
    }

    // MARK: - 挂载、校验、复制（后台）

    /// 挂载 DMG，校验里面的 Porthole.app，复制到旧 App 旁边一个隐藏的临时名字（同一卷，之后 mv 是原子改名）。
    nonisolated private static func prepare(dmg: URL, workDir: URL, replacing current: URL, teamID: String,
                                            bundleID: String, expected: AppVersion) -> Result<URL, UpdateError> {
        // 安装盘本身也签名公证过：先验盘，来路不明的盘根本不挂载。
        guard CodeSignature.verify(diskImageAt: dmg, teamID: teamID) else {
            return .failure(.verify("下载的安装盘不是同一个开发者发布的，或没有通过 Apple 公证。"))
        }
        let mountPoint = workDir.appendingPathComponent("mnt")
        try? FileManager.default.createDirectory(at: mountPoint, withIntermediateDirectories: true)
        let attach = run("/usr/bin/hdiutil", ["attach", "-nobrowse", "-readonly", "-noautoopen", "-noverify",
                                              "-mountpoint", mountPoint.path, dmg.path])
        guard attach.status == 0 else { return .failure(.verify("无法打开下载的安装盘。")) }
        defer { _ = run("/usr/bin/hdiutil", ["detach", mountPoint.path, "-force"]) }

        let newApp = mountPoint.appendingPathComponent("Porthole.app")
        let kind = try? newApp.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
        guard kind?.isDirectory == true, kind?.isSymbolicLink != true else {
            return .failure(.verify("安装盘里没有找到 Porthole.app。"))
        }
        guard CodeSignature.verify(appAt: newApp, teamID: teamID, bundleID: bundleID) else {
            return .failure(.verify("新版本的签名和当前版本不是同一个开发者。"))
        }
        guard CodeSignature.isNotarized(appAt: newApp) else {
            return .failure(.verify("新版本没有通过 Apple 公证。"))
        }
        let newVersion = (Bundle(url: newApp)?.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String)
            .flatMap(AppVersion.init)
        let currentVersion = (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String)
            .flatMap(AppVersion.init)
        guard let newVersion, newVersion == expected, currentVersion.map({ newVersion > $0 }) ?? true else {
            return .failure(.verify("安装盘里的版本号和发布信息对不上。"))
        }

        let staged = current.deletingLastPathComponent().appendingPathComponent(".Porthole-update-\(UUID().uuidString).app")
        let copy = run("/usr/bin/ditto", [newApp.path, staged.path])
        guard copy.status == 0 else {
            try? FileManager.default.removeItem(at: staged)
            return .failure(.verify("复制新版本失败（磁盘空间不足？）。"))
        }
        // 复制后再验一次，防止复制过程中出问题。
        guard CodeSignature.verify(appAt: staged, teamID: teamID, bundleID: bundleID) else {
            try? FileManager.default.removeItem(at: staged)
            return .failure(.verify("复制后的新版本签名校验失败。"))
        }
        return .success(staged)
    }

    nonisolated private static func run(_ path: String, _ args: [String]) -> (status: Int32, output: Data) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = args
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return (-1, Data()) }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return (p.terminationStatus, data)
    }

    // MARK: - 替换脚本

    /// 替换脚本写结果的地方：下次启动时读出来，失败了要告诉用户（脚本跑的时候 Porthole 已经退出，没法当场说）。
    static var resultFile: URL {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        return caches.appendingPathComponent(Bundle.main.bundleIdentifier ?? "io.github.wangzan101.porthole")
            .appendingPathComponent("update-result")
    }

    private static var logFile: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/Porthole/update.log")
    }

    private func launchSwapScript(newApp: URL) throws {
        let dir = workDir!
        let script = dir.appendingPathComponent("swap.sh")
        try UpdateSwap.script.write(to: script, atomically: true, encoding: .utf8)
        try? FileManager.default.removeItem(at: Self.resultFile)
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/bash")
        p.arguments = [script.path, String(ProcessInfo.processInfo.processIdentifier),
                       Bundle.main.bundleURL.path, newApp.path, dir.path, Self.resultFile.path]
        p.standardInput = FileHandle.nullDevice
        p.standardOutput = FileHandle.nullDevice
        p.standardError = Self.openLog() ?? FileHandle.nullDevice
        try p.run()
    }

    /// 脚本的报错追加到 ~/Library/Logs/Porthole/update.log，方便事后排查。
    private static func openLog() -> FileHandle? {
        let url = logFile
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        if !FileManager.default.fileExists(atPath: url.path) {
            FileManager.default.createFile(atPath: url.path, contents: nil)
        }
        guard let handle = try? FileHandle(forWritingTo: url) else { return nil }
        handle.seekToEndOfFile()
        handle.write(Data("--- \(Date()) 更新到 \(Bundle.main.bundleURL.path)\n".utf8))
        return handle
    }

    // MARK: - 进度窗口

    private func showPanel(version: AppVersion) {
        let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 360, height: 112),
                            styleMask: [.titled], backing: .buffered, defer: false)
        panel.title = "更新 Porthole"
        panel.isReleasedWhenClosed = false
        panel.level = .floating
        panel.hidesOnDeactivate = false  // 切到别的 App 时进度窗口也要留着，不然 Porthole 突然退出会很突兀

        let label = NSTextField(labelWithString: "正在下载 Porthole \(version)…")
        let bar = NSProgressIndicator()
        bar.isIndeterminate = false
        bar.minValue = 0
        bar.maxValue = 1
        bar.style = .bar
        let cancel = NSButton(title: "取消", target: self, action: #selector(cancelDownload))
        cancel.keyEquivalent = "\u{1b}"

        let stack = NSStackView(views: [label, bar, cancel])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 10
        stack.edgeInsets = NSEdgeInsets(top: 16, left: 20, bottom: 16, right: 20)
        stack.translatesAutoresizingMaskIntoConstraints = false
        panel.contentView = stack
        bar.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -40).isActive = true
        cancel.trailingAnchor.constraint(equalTo: bar.trailingAnchor).isActive = true

        self.panel = panel
        statusLabel = label
        progressBar = bar
        panel.center()
        NSApp.activate()
        panel.makeKeyAndOrderFront(nil)
    }

    private func setStatus(_ text: String, indeterminate: Bool) {
        statusLabel?.stringValue = text
        progressBar?.isIndeterminate = indeterminate
        if indeterminate { progressBar?.startAnimation(nil) }
        // 校验和替换阶段不能取消：半途停下反而容易留下垃圾。
        (panel?.contentView as? NSStackView)?.views.compactMap { $0 as? NSButton }.forEach { $0.isEnabled = false }
    }

    @objc private func cancelDownload() {
        downloadTask?.cancel()
    }

    /// 关闭进度窗口、清理临时文件，回到空闲状态。
    private func finish() {
        panel?.orderOut(nil)
        panel = nil
        statusLabel = nil
        progressBar = nil
        if let workDir { try? FileManager.default.removeItem(at: workDir) }
        workDir = nil
        phase = .idle
    }

    // MARK: - 退出和上次的结果

    /// AppDelegate 的 applicationShouldTerminate 交给这里决定。
    func shouldTerminate() -> NSApplication.TerminateReply {
        switch phase {
        case .idle, .swapping:
            return .terminateNow
        case .downloading:
            downloadTask?.cancel()
            finish()
            return .terminateNow
        case .preparing:
            quitRequested = true
            setStatus("正在停止更新…", indeterminate: true)
            return .terminateLater
        }
    }

    /// 启动时：清掉上次中途退出留下的隐藏临时 App，读出替换脚本的结果。
    static func cleanUpPreviousAttempt() -> UpdateOutcome? {
        let me = Bundle.main.bundleURL.standardizedFileURL
        let parent = me.deletingLastPathComponent()
        if FileManager.default.isWritableFile(atPath: parent.path),
           let names = try? FileManager.default.contentsOfDirectory(atPath: parent.path) {
            for name in names where UpdateLeftovers.isLeftover(name) {
                let url = parent.appendingPathComponent(name)
                if url.standardizedFileURL != me { try? FileManager.default.removeItem(at: url) }
            }
        }
        defer { try? FileManager.default.removeItem(at: resultFile) }
        guard let text = try? String(contentsOf: resultFile, encoding: .utf8) else { return nil }
        return UpdateOutcome(rawValue: text.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    /// 出错或不能原地更新时的兜底：说明原因，可以打开下载页手动更新。
    private func fail(_ title: String, _ message: String, _ release: ReleaseInfo) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = title
        alert.informativeText = message
        alert.addButton(withTitle: "打开下载页")
        alert.addButton(withTitle: "关闭")
        NSApp.activate()
        if alert.runModal() == .alertFirstButtonReturn {
            NSWorkspace.shared.open(release.pageURL)
        }
    }
}

enum UpdateError: Error, Sendable {
    case cancelled
    case download(String)
    case verify(String)

    var message: String {
        switch self {
        case .cancelled: "已取消。"
        case .download(let m): "下载出错：\(m)"
        case .verify(let m): m
        }
    }
}
