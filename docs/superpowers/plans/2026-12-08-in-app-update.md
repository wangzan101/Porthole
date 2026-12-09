# 应用内自动更新 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Porthole 自动检查 GitHub Release 上的新版本，弹窗提醒；用户确认后下载 DMG，校验签名和公证，然后替换自身并重启。

**Architecture:** 纯逻辑放在 `PortholeCore/AppUpdate.swift`，负责版本比较、Release JSON 解析、提醒判断和安装位置判断，都有单元测试。App 层分两块：`UpdateChecker` 负责定时、网络请求、弹窗和菜单入口；`UpdateInstaller` 负责下载进度窗口、挂载、校验、替换脚本。设置放在 `AppPreferences`，开关放在控制台「通用」分组。

**Tech Stack:** Swift 6 / SwiftPM（只用 CLT），AppKit + SwiftUI，Security 框架，swift-testing。

**Spec:** `docs/superpowers/specs/2026-12-08-in-app-update-design.md`

## Global Constraints

- 零第三方依赖；`Package.swift` 不加 dependency。
- 检查地址：`https://api.github.com/repos/wangzan101/Porthole/releases/latest`。请求只带 `User-Agent: Porthole/<版本>`，不发送任何用户或设备信息。
- DMG 附件名固定为 `Porthole.dmg`，tag 格式为 `v<版本>`。
- 检查间隔 24 小时，启动后延迟约 10 秒做第一次检查。
- 校验时 Team ID 取自正在运行的 App 自己的签名，不写死。自身没有 Team ID（开发版、ad-hoc）就完全不自动检查。
- 所有界面文案用中文。
- 测试命令（CLT 环境）：
  `F=/Library/Developer/CommandLineTools/Library/Developer/Frameworks; L=/Library/Developer/CommandLineTools/Library/Developer/usr/lib; swift test -Xswiftc -F -Xswiftc $F -Xlinker -F -Xlinker $F -Xlinker -rpath -Xlinker $F -Xlinker -rpath -Xlinker $L`
- 提交身份：`git -c user.name="wangzan101" -c user.email="102038245+wangzan101@users.noreply.github.com" commit`。只在用户要求时提交，所以本计划里**不包含提交步骤**。

## Review Focus

1. **版本号格式不规范**：例如 `v1.1`、`1.0.0-beta`、空 tag。应当比较正确或者被忽略，不能误报新版，也不能崩溃。
2. **替换中途失败**：例如磁盘满、旧 App 改名失败。必须恢复旧版，不能留下没有 App 的状态。
3. **App 运行位置特殊**：从 DMG 里运行、被系统隔离运行（translocation）、所在目录不可写。这些情况不尝试替换，改为提供下载页。
4. **下载回来的是别人签的或未公证的 App**：必须拒绝安装，旧版不受影响。
5. **断网或 GitHub 限流**：自动检查时静默，手动检查时提示原因。

---

### Task 1: 核心逻辑（PortholeCore/AppUpdate.swift）

**Files:**
- Create: `Sources/PortholeCore/AppUpdate.swift`
- Test: `Tests/PortholeCoreTests/AppUpdateTests.swift`

**Interfaces:**
- Produces:
  - `public struct AppVersion: Comparable, Sendable, CustomStringConvertible`
    - `init?(_ string: String)`：去掉开头的 `v`/`V`，按 `.` 拆成非负整数，缺的段补 0。有任何非数字段（比如 `1.0.0-beta`）或者是空串，就返回 nil。
    - `description` 返回规范化后的形式，例如 `"1.1.0"`。
  - `public struct ReleaseInfo: Equatable, Sendable`
    - 字段：`version: AppVersion`、`dmgURL: URL`、`notes: String`、`pageURL: URL`
    - `static func parse(_ data: Data) -> ReleaseInfo?`
  - `public enum UpdatePolicy`
    - `static let checkInterval: TimeInterval = 24 * 3600`
    - `static func isCheckDue(lastCheck: Date?, now: Date) -> Bool`
    - `static func shouldNotify(latest: AppVersion, current: AppVersion, skipped: String?, manual: Bool) -> Bool`
  - `public enum InstallLocation: Equatable { case replaceable, runningFromDiskImage, notWritable }`
    - `static func evaluate(appPath: String, parentWritable: Bool) -> InstallLocation`

- [ ] **Step 1: 写失败的测试** `AppUpdateTests`（`@Suite`），测试用例：
  - `versionParsing`：
    - `AppVersion("v1.2.3")?.description == "1.2.3"`
    - `AppVersion("1.1") == AppVersion("1.1.0")`
    - `AppVersion("1.0.0-beta") == nil`、`AppVersion("") == nil`、`AppVersion("v") == nil`
  - `versionOrdering`：
    - `AppVersion("1.0.10")! > AppVersion("1.0.9")!`
    - `AppVersion("2.0")! > AppVersion("1.9.9")!`
    - `!(AppVersion("1.0.0")! < AppVersion("1.0")!)`
  - `parsesRelease`：
    - 输入一段 JSON：`tag_name` 为 `"v1.1.0"`，`html_url`、`body` 为 `"修复若干问题"`，`assets` 里有 `Porthole.zip` 和 `Porthole.dmg` 两项（各带 `browser_download_url`）；
    - 期望：`version` 为 1.1.0、`dmgURL` 指向 dmg 那一项、`notes == "修复若干问题"`。
  - `rejectsBadRelease`：以下情况 `parse` 都返回 nil：
    - 没有 `Porthole.dmg` 附件；
    - `draft: true`；
    - `prerelease: true`；
    - `tag_name` 为 `"nightly"`；
    - 输入不是 JSON。
  - `parseToleratesNullBody`：`body` 为 null 时，`notes == ""`。
  - `checkDue`：
    - `lastCheck` 为 nil → true；
    - 距离现在 23 小时 → false；
    - 距离现在 25 小时 → true；
    - `lastCheck` 在未来（时钟被调过）→ true。
  - `notifyRules`：
    - 新版本比当前高 → true；
    - 版本相同 → false；
    - 新版本比当前低 → false；
    - `skipped == "1.1.0"`、新版本是 1.1.0、`manual` 为 false → false；
    - 同样情况但 `manual` 为 true → true；
    - `skipped == "1.1.0"`、新版本是 1.2.0 → true。
  - `installLocation`：
    - `/Applications/Porthole.app` 且可写 → `.replaceable`；
    - `/Volumes/Porthole/Porthole.app` → `.runningFromDiskImage`；
    - `/private/var/folders/x/AppTranslocation/ABC/d/Porthole.app` → `.runningFromDiskImage`；
    - `/Applications/Porthole.app` 且不可写 → `.notWritable`。

- [ ] **Step 2: 运行测试，确认失败**
  运行测试命令。Expected：编译失败，提示 `AppVersion` 等符号未定义。

- [ ] **Step 3: 实现** `AppUpdate.swift`
  - 用 `JSONSerialization` 解析（字段不多，不另外定义 Codable 结构）。
  - 先判断 `runningFromDiskImage`，再判断可写性。

- [ ] **Step 4: 运行全部测试**
  Expected：原有 109 个测试加上新增测试全部通过。

### Task 2: 偏好设置、检查器、弹窗与入口

**Files:**
- Modify:
  - `Sources/Porthole/AppPreferences.swift`：新增 `autoCheckUpdates`（默认 true）、`lastUpdateCheck: Date?`、`skippedUpdateVersion: String?`、`updateFeedURL: URL`。最后一项读 UserDefaults 的 `UpdateFeedURL`，供端到端测试指向本地文件；没设置时用 GitHub 地址。
  - `Sources/Porthole/HubModel.swift`：新增 `autoCheckUpdates`，`didSet` 时写入 `AppPreferences`，写法和 `autoMirrorUsb` 一样。
  - `Sources/Porthole/ConsoleWindowController.swift`：在 `GeneralGroup` 里加一行开关 `GroupRow(title: "自动检查更新")`。
  - `Sources/Porthole/StatusItemController.swift`：新增 `var onCheckForUpdates: (() -> Void)?`，在「控制台…」下面加一个「检查更新…」菜单项。
  - `Sources/Porthole/AppDelegate.swift`：创建 `UpdateChecker`；在 app 菜单「关于」下面加「检查更新…」；连上状态栏的回调；在 `applicationDidFinishLaunching` 里调用 `updateChecker.start()`。
- Create:
  - `Sources/Porthole/CodeSignature.swift`：
    - `static func teamID(ofRunningApp: Void) -> String?`：通过 `SecCodeCopySelf` 和 `SecCodeCopySigningInformation` 读出 `kSecCodeInfoTeamIdentifier`；
    - `static func verify(appAt url: URL, teamID: String, bundleID: String) -> Bool`：用 `SecStaticCodeCreateWithPath` 加上 requirement `anchor apple generic and identifier "<bundleID>" and certificate leaf[subject.OU] = "<teamID>"`，以及 `kSecCSCheckAllArchitectures | kSecCSStrictValidate | kSecCSCheckNestedCode` 做校验；
    - `static func isNotarized(appAt url: URL) -> Bool`：运行 `/usr/sbin/spctl --assess --type execute <path>`，以退出码为准。
  - `Sources/Porthole/UpdateChecker.swift`（`@MainActor final class`）：
    - `start()`：如果 `teamID` 为 nil，就直接返回；否则延迟 10 秒后检查一次，再挂一个每小时触发的 Timer，每次先看 `isCheckDue` 和 `autoCheckUpdates`。
    - `checkNow(manual: Bool)`：用 `URLSession` 拉取 feed，解析出 `ReleaseInfo`，记录 `lastUpdateCheck`，按 `shouldNotify` 决定是否弹窗。
      - 手动检查时，没有新版要提示「已是最新版本」，出错要提示原因（网络失败；HTTP 403 时说明「请求太频繁，稍后再试」）。
      - 自动检查出错时静默。
      - 开发版（没有 Team ID）手动检查时提示「开发版不支持自动更新」。
    - 弹窗（`NSAlert`）：
      - 标题：「Porthole X 已发布」；
      - 正文：「你现在用的是 Y。」加上更新说明，说明较长时放进可滚动的 accessoryView；
      - 按钮：「立即更新」「稍后」「跳过这个版本」。选「跳过」就写入 `skippedUpdateVersion`；选「立即更新」就交给 `UpdateInstaller.install(release)`。
    - 弹窗前调用 `NSApp.activate()`。菜单栏 App 弹窗不激活的话，弹窗会藏在别的窗口后面。

- [ ] **Step 1:** 按上面的文件清单实现。App 层没有单元测试框架，验证放在 Task 4 的端到端测试里（Ruling）。
- [ ] **Step 2:** `swift build`，Expected：没有错误，也没有新增警告。
- [ ] **Step 3:** 运行全部测试，Expected：通过。

### Task 3: 安装器

**Files:**
- Create: `Sources/Porthole/UpdateInstaller.swift`（`@MainActor final class`）

**Interfaces:**
- Consumes：`ReleaseInfo`、`InstallLocation.evaluate`、`CodeSignature.verify/isNotarized/teamID`
- Produces：`func install(_ release: ReleaseInfo)`

- [ ] **Step 1: 实现**
  1. 用 `InstallLocation.evaluate(appPath: Bundle.main.bundlePath, parentWritable: FileManager.isWritableFile(atPath: 父目录))` 判断能否原地升级。
     - 结果不是 `.replaceable` 时，弹窗说明原因：
       - `.runningFromDiskImage`：「请先把 Porthole 拖进「应用程序」文件夹，再打开它」；
       - `.notWritable`：「没有权限替换当前的 Porthole」。
     - 弹窗带「打开下载页」按钮，点了用 `NSWorkspace` 打开 `pageURL`。
  2. 进度窗口：一个小 `NSPanel`，包含标题「正在下载 Porthole X…」、`NSProgressIndicator` 和「取消」按钮。用 `URLSessionDownloadTask` 加 delegate 更新进度。取消或失败都要清理临时文件。
  3. 下载到临时目录 `FileManager.default.temporaryDirectory/PortholeUpdate-<uuid>/Porthole.dmg`。
  4. 挂载：`hdiutil attach -nobrowse -readonly -noautoopen -mountrandom <tmp> -plist <dmg>`，从输出的 plist 里取 `mount-point`。
  5. 校验挂载点里的 `Porthole.app`：
     - `CodeSignature.verify(teamID: 自身的 Team ID, bundleID: Bundle.main.bundleIdentifier)`；
     - `isNotarized`；
     - 它的 `CFBundleShortVersionString` 解析后必须大于当前版本。
     - 任何一项不过：卸载 DMG，弹窗「更新包校验失败，已取消安装。你现在的版本不受影响。」，并附「打开下载页」按钮。
  6. 用 `ditto` 把新 App 复制到 `<父目录>/.Porthole-update-<uuid>.app`，然后卸载 DMG。
  7. 把替换脚本写进临时目录，再用 `/bin/bash <脚本> <pid> <旧路径> <新临时路径>` 启动，脚本要脱离父进程。脚本逻辑：
     1. 等待 pid 退出，最多 30 秒；
     2. `mv 旧 旧.bak`，失败就 `rm -rf 新临时路径` 后退出；
     3. `mv 新 旧`，失败就 `mv 旧.bak 旧`；
     4. 成功就 `rm -rf 旧.bak`；
     5. 最后 `open 旧路径`，并删除临时目录。
  8. 启动脚本后调用 `NSApp.terminate(nil)`。`applicationWillTerminate` 会照常断开会话。
- [ ] **Step 2:** `swift build` 并运行全部测试，Expected：通过。

### Task 4: Homebrew、文档与端到端实测

**Files:**
- Modify:
  - `packaging/Homebrew/porthole.rb`：加 `auto_updates true`。
  - `docs/distribution.md`：在发布流程里写明 tag 格式和附件名的约定，以及更新说明会显示在弹窗里。

- [ ] **Step 1: 改 cask 和文档**
- [ ] **Step 2: 端到端实测「正常升级」**
  1. 用当前代码以 1.0.0 打包、签名，放到可写的测试目录，例如 `scratchpad/apps/Porthole.app`。
  2. 把版本号临时改成 1.0.1，跑一遍 release 流程，得到公证过的测试 DMG，再把版本号改回 1.0.0。
  3. 写一份本地 feed JSON：`tag_name` 为 `v1.0.1`，dmg 地址是 `file://`。用 `defaults write io.github.wangzan101.porthole UpdateFeedURL file://…` 让 App 指向它。
  4. 打开 1.0.0，菜单里点「检查更新…」。Expected：弹窗显示 1.0.1 → 下载 → 自动重启，测试目录里 App 的版本变成 1.0.1，偏好设置（比如滚动速度）还在。
- [ ] **Step 3: 端到端实测「拒绝」**
  - feed 指向一个用 ad-hoc 签名 App 做成的 DMG。Expected：校验失败弹窗，旧 App 不变。
  - feed 指向不存在的文件，并且是自动检查。Expected：不弹窗。
- [ ] **Step 4: 清理**
  - `defaults delete io.github.wangzan101.porthole UpdateFeedURL`；
  - 删除测试 App 和 DMG；
  - 确认 `Info.plist.template` 里的版本号是 1.0.0。
