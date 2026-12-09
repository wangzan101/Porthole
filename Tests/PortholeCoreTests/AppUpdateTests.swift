import Foundation
import Testing
@testable import PortholeCore

@Suite struct AppUpdateTests {
    // MARK: - 版本号

    @Test func versionParsing() {
        #expect(AppVersion("v1.2.3")?.description == "1.2.3")
        #expect(AppVersion("V2")?.description == "2.0.0")
        #expect(AppVersion("1.1") == AppVersion("1.1.0"))
        #expect(AppVersion("1.0.0-beta") == nil)
        #expect(AppVersion("") == nil)
        #expect(AppVersion("v") == nil)
        #expect(AppVersion("1..2") == nil)
    }

    @Test func versionOrdering() {
        #expect(AppVersion("1.0.10")! > AppVersion("1.0.9")!)
        #expect(AppVersion("2.0")! > AppVersion("1.9.9")!)
        #expect(!(AppVersion("1.0.0")! < AppVersion("1.0")!))
        #expect(!(AppVersion("1.0")! < AppVersion("1.0.0")!))
    }

    // MARK: - Release 解析

    private func json(_ object: [String: Any]) -> Data {
        try! JSONSerialization.data(withJSONObject: object)
    }

    private func release(tag: String = "v1.1.0", draft: Bool = false, prerelease: Bool = false,
                         body: Any = "修复若干问题", assets: [String] = ["Porthole.zip", "Porthole.dmg"]) -> Data {
        json([
            "tag_name": tag,
            "draft": draft,
            "prerelease": prerelease,
            "html_url": "https://github.com/wangzan101/Porthole/releases/tag/\(tag)",
            "body": body,
            "assets": assets.map { ["name": $0, "browser_download_url": "https://example.com/dl/\($0)"] },
        ])
    }

    @Test func parsesRelease() {
        let r = ReleaseInfo.parse(release())
        #expect(r?.version == AppVersion("1.1.0"))
        #expect(r?.dmgURL == URL(string: "https://example.com/dl/Porthole.dmg"))
        #expect(r?.notes == "修复若干问题")
        #expect(r?.pageURL == URL(string: "https://github.com/wangzan101/Porthole/releases/tag/v1.1.0"))
    }

    @Test func rejectsBadRelease() {
        #expect(ReleaseInfo.parse(release(assets: ["Porthole.zip"])) == nil)
        #expect(ReleaseInfo.parse(release(draft: true)) == nil)
        #expect(ReleaseInfo.parse(release(prerelease: true)) == nil)
        #expect(ReleaseInfo.parse(release(tag: "nightly")) == nil)
        #expect(ReleaseInfo.parse(Data("not json".utf8)) == nil)
    }

    @Test func parseToleratesNullBody() {
        #expect(ReleaseInfo.parse(release(body: NSNull()))?.notes == "")
    }

    // MARK: - 提醒规则

    @Test func checkDue() {
        let now = Date()
        #expect(UpdatePolicy.isCheckDue(lastCheck: nil, now: now))
        #expect(!UpdatePolicy.isCheckDue(lastCheck: now.addingTimeInterval(-23 * 3600), now: now))
        #expect(UpdatePolicy.isCheckDue(lastCheck: now.addingTimeInterval(-25 * 3600), now: now))
        #expect(UpdatePolicy.isCheckDue(lastCheck: now.addingTimeInterval(3600), now: now))
    }

    @Test func notifyRules() {
        let v100 = AppVersion("1.0.0")!, v110 = AppVersion("1.1.0")!, v120 = AppVersion("1.2.0")!
        #expect(UpdatePolicy.shouldNotify(latest: v110, current: v100, skipped: nil, manual: false))
        #expect(!UpdatePolicy.shouldNotify(latest: v100, current: v100, skipped: nil, manual: false))
        #expect(!UpdatePolicy.shouldNotify(latest: v100, current: v110, skipped: nil, manual: true))
        #expect(!UpdatePolicy.shouldNotify(latest: v110, current: v100, skipped: "1.1.0", manual: false))
        #expect(UpdatePolicy.shouldNotify(latest: v110, current: v100, skipped: "1.1.0", manual: true))
        #expect(UpdatePolicy.shouldNotify(latest: v120, current: v100, skipped: "1.1.0", manual: false))
    }

    // MARK: - 安装位置

    @Test func installLocation() {
        #expect(InstallLocation.evaluate(appPath: "/Applications/Porthole.app", parentWritable: true) == .replaceable)
        #expect(InstallLocation.evaluate(appPath: "/Volumes/Porthole/Porthole.app", parentWritable: false) == .runningFromDiskImage)
        // 装在可写外接盘上照常替换。
        #expect(InstallLocation.evaluate(appPath: "/Volumes/Data/Apps/Porthole.app", parentWritable: true) == .replaceable)
        #expect(InstallLocation.evaluate(appPath: "/private/var/folders/x/AppTranslocation/ABC/d/Porthole.app",
                                         parentWritable: false) == .runningFromDiskImage)
        #expect(InstallLocation.evaluate(appPath: "/Applications/Porthole.app", parentWritable: false) == .notWritable)
    }

    // MARK: - 自动检查时机

    @Test func autoCheckWaitsWhileMirroring() {
        let now = Date()
        #expect(UpdatePolicy.shouldAutoCheck(enabled: true, mirroring: false, lastCheck: nil, now: now))
        #expect(!UpdatePolicy.shouldAutoCheck(enabled: true, mirroring: true, lastCheck: nil, now: now))
        #expect(!UpdatePolicy.shouldAutoCheck(enabled: false, mirroring: false, lastCheck: nil, now: now))
        #expect(!UpdatePolicy.shouldAutoCheck(enabled: true, mirroring: false, lastCheck: now, now: now))
    }

    // MARK: - 残留清理

    @Test func leftoverNames() {
        #expect(UpdateLeftovers.isLeftover(".Porthole-update-1F2E.app"))
        #expect(UpdateLeftovers.isLeftover(".Porthole-old-4242.app"))
        #expect(!UpdateLeftovers.isLeftover("Porthole.app"))
        #expect(!UpdateLeftovers.isLeftover(".Porthole-update-1F2E"))
        #expect(!UpdateLeftovers.isLeftover("Other.app"))
        #expect(!UpdateLeftovers.isLeftover(".Porthole-update-.app/../x.app"))
    }

    // MARK: - 替换脚本（真的用 bash 跑）

    private struct SwapFixture {
        let root: URL
        var old: URL { root.appendingPathComponent("Porthole.app") }
        var new: URL { root.appendingPathComponent(".Porthole-update-T.app") }
        var work: URL { root.appendingPathComponent("work") }
        var result: URL { root.appendingPathComponent("cache/update-result") }

        init(withNew: Bool = true) throws {
            root = FileManager.default.temporaryDirectory.appendingPathComponent("swap-\(UUID().uuidString)")
            let fm = FileManager.default
            try fm.createDirectory(at: old, withIntermediateDirectories: true)
            try "old".write(to: old.appendingPathComponent("marker"), atomically: true, encoding: .utf8)
            if withNew {
                try fm.createDirectory(at: new, withIntermediateDirectories: true)
                try "new".write(to: new.appendingPathComponent("marker"), atomically: true, encoding: .utf8)
            }
            try fm.createDirectory(at: work, withIntermediateDirectories: true)
        }

        /// 跑脚本；opener 用 /usr/bin/true，免得测试真的去打开 App。
        func run(pid: Int32, waitSeconds: Int = 5) throws -> Int32 {
            let script = root.appendingPathComponent("swap.sh")
            try UpdateSwap.script.write(to: script, atomically: true, encoding: .utf8)
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/bin/bash")
            p.arguments = [script.path, String(pid), old.path, new.path, work.path, result.path,
                           String(waitSeconds), "/usr/bin/true"]
            try p.run()
            p.waitUntilExit()
            return p.terminationStatus
        }

        func marker() -> String? { try? String(contentsOf: old.appendingPathComponent("marker"), encoding: .utf8) }
        func outcome() -> String? {
            (try? String(contentsOf: result, encoding: .utf8))?.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        func siblings() -> [String] {
            ((try? FileManager.default.contentsOfDirectory(atPath: root.path)) ?? []).filter { $0.hasSuffix(".app") }.sorted()
        }
    }

    /// 一个肯定已经退出的进程号。
    private func deadPID() throws -> Int32 {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/true")
        try p.run()
        p.waitUntilExit()
        return p.processIdentifier
    }

    @Test func swapReplacesOldApp() throws {
        let f = try SwapFixture()
        #expect(try f.run(pid: try deadPID()) == 0)
        #expect(f.marker() == "new")
        #expect(f.outcome() == UpdateOutcome.ok.rawValue)
        #expect(f.siblings() == ["Porthole.app"])
        #expect(!FileManager.default.fileExists(atPath: f.work.path))
    }

    @Test func swapKeepsOldAppWhenNewIsMissing() throws {
        let f = try SwapFixture(withNew: false)
        #expect(try f.run(pid: try deadPID()) != 0)
        #expect(f.marker() == "old")
        #expect(f.outcome() == UpdateOutcome.moveFailed.rawValue)
        #expect(f.siblings() == ["Porthole.app"])
    }

    @Test func swapRejectsSymlinkedNewApp() throws {
        let f = try SwapFixture(withNew: false)
        let elsewhere = f.root.appendingPathComponent("elsewhere")
        try FileManager.default.createDirectory(at: elsewhere, withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: f.new, withDestinationURL: elsewhere)
        #expect(try f.run(pid: try deadPID()) != 0)
        #expect(f.marker() == "old")
        #expect(f.outcome() == UpdateOutcome.moveFailed.rawValue)
    }

    @Test func swapReportsTimeoutAndLeavesOldApp() throws {
        let f = try SwapFixture()
        let sleeper = Process()
        sleeper.executableURL = URL(fileURLWithPath: "/bin/sleep")
        sleeper.arguments = ["10"]
        try sleeper.run()
        defer { sleeper.terminate() }
        #expect(try f.run(pid: sleeper.processIdentifier, waitSeconds: 1) != 0)
        #expect(f.marker() == "old")
        #expect(f.outcome() == UpdateOutcome.timeout.rawValue)
        #expect(f.siblings() == ["Porthole.app"])
    }
}
