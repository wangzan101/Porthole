# Android Mirror — macOS App 打包与设置页 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 把开发态可执行文件（`swift build` + 硬编码 `/opt/homebrew` 依赖）升级为可分发的 macOS `.app`，并把编码参数做成可配置的「设置页」。

**Architecture:** 保留 Swift Package（`AndroidMirrorCore` 纯逻辑 + `AndroidMirrorApp` GUI）。依赖（`adb`、`scrcpy-server`）内嵌进 `.app` 的 `Resources/`，运行时用 `Bundle.main` 定位，开发态 fallback 到 Homebrew 路径。编码参数抽成 `VideoConfig` 模型 + 预设档位，持久化到 `UserDefaults`。用打包脚本（不迁 Xcode）产出 `.app`，签名/公证/DMG 由脚本驱动。

**Tech Stack:** Swift 6、AppKit、Metal、VideoToolbox、XCTest（SPM）、bash 打包脚本、`hdiutil`（DMG）、`codesign` + `notarytool`（签名公证）。

**Spec:** `docs/2026-11-21-design.md`（工程结构）；本计划承接上一份 `2026-11-21-android-mirror-mvp.md` 已落地的代码，目标从「能跑」升级到「可分发 + 可配置」。

## Global Constraints

- Swift 6，macOS 27（Apple Silicon）。
- 保留现有 72 个单测全绿；新逻辑（路径解析、预设映射）同样 TDD。
- 编码默认值（本计划落地后不再写死）：`video_codec=h265 max_size=1440 bit_rate=8000000 max_fps=45`（WiFi 平衡档）。
- `adb` 与 `scrcpy-server` 打包进 bundle，license（Apache 2.0）声明保留在 app 内（`Resources/LICENSE`）。
- Core 库禁止 import AppKit/AVFoundation/Metal/CoreMedia（纯逻辑，保持可测）。
- 纯本地（USB/WiFi），不接远程。
- 分发：Developer ID 签名 + 公证 + DMG，Homebrew cask 配套；开发者账号由用户处理，本计划只产出脚本与 formula 模板。

## Review Focus

1. 开发态（`swift run`，无 bundle）与打包态（`.app` 内）的依赖路径解析都要正确 —— 优先 bundle，无则 fallback。
2. 内嵌 `adb` 二进制丢失可执行权限（`chmod +x`）导致子进程无法启动。
3. 编码参数可配置后，用户改设置需重连才生效 —— 设置保存后触发连接重建。
4. `.app` 打包后 `Bundle.main.resourceURL` 指向正确（不是工作目录）。
5. 签名后内嵌的 `adb`（作为资源）仍能被子进程执行 —— codesign 只签名 bundle，资源文件保持可执行位。

---

### Task 1: 依赖内嵌 + Bundle 定位

**Files:**
- Create: `Sources/AndroidMirrorCore/ResourceLocator.swift`
- Create: `Tests/AndroidMirrorCoreTests/ResourceLocatorTests.swift`
- Modify: `Sources/AndroidMirrorApp/ConnectionManager.swift`（`adbPath`/`serverPath` 改 Bundle 定位）
- Create: `Resources/adb`、`Resources/scrcpy-server.jar`（拷贝自 Homebrew）
- Create: `Resources/LICENSE`（scrcpy + adb 的 Apache 2.0 声明）

**Interfaces:**
- Produces:
  - `ResourceLocator.firstExisting(_ candidates: [String], fallback: String) -> String` —— 返回候选列表中第一个存在的路径，否则 fallback（供 App 端拼 Bundle 路径）。
- Consumes: 无（纯逻辑）。

- [ ] **Step 1: 写失败测试 `ResourceLocatorTests.swift`**

断言：候选 `["/nonexistent/adb", "/tmp/adb"]`（第二个预先建好临时文件）→ 返回 `/tmp/adb`；候选全不存在 → 返回 fallback；空候选 → 返回 fallback。用 `FileManager.fileExists` 决定「存在」。

- [ ] **Step 2: 运行确认失败**

Run: `swift test --filter ResourceLocatorTests` — Expected: 编译失败（类型未定义）。

- [ ] **Step 3: 实现 `ResourceLocator.swift`**

`firstExisting`：遍历 candidates，`FileManager.default.fileExists(atPath:)` 命中即返回；否则 fallback。

- [ ] **Step 4: 运行确认通过**

Run: `swift test --filter ResourceLocatorTests` — Expected: PASS。

- [ ] **Step 5: 拷贝依赖进 `Resources/` 并确认 `adb` 依赖**

```bash
mkdir -p Resources
cp /opt/homebrew/bin/adb Resources/adb
cp /opt/homebrew/Cellar/scrcpy/5.0.1/share/scrcpy/scrcpy-server Resources/scrcpy-server.jar
chmod +x Resources/adb
otool -L Resources/adb   # 确认无 Homebrew 私有 dylib 依赖（仅系统库）
```

- [ ] **Step 6: `ConnectionManager` 改 Bundle 定位**

`adbPath`/`serverPath` 由 `static let` 改为 `static var`（computed），用 `ResourceLocator.firstExisting`：优先 `Bundle.main.url(forResource:withExtension:)`，fallback 到原 `/opt/homebrew` 路径。保留原路径常量作 fallback。

- [ ] **Step 7: 编译 + 全量测试 + 真机冒烟**

Run: `swift build && swift test` — Expected: 编译通过、72+ 测试全绿；`swift run AndroidMirrorApp` 仍能连真机（开发态 fallback 生效）。

- [ ] **Step 8: Commit**

```bash
git add -A && git commit -m "feat: 依赖内嵌与 Bundle 定位（adb/scrcpy-server）"
```

---

### Task 2: .app 打包脚本 + Info.plist + 图标

**Files:**
- Create: `scripts/package.sh`
- Create: `Resources/Info.plist.template`
- Create: `Resources/AppIcon.icns`（占位，用 `iconutil` 从单色 PNG 生成）

**Interfaces:**
- Produces: 可双击启动的 `dist/AndroidMirror.app`。

- [ ] **Step 1: 写 `Info.plist.template`**

关键字段：`CFBundleName=Android Mirror`、`CFBundleExecutable=AndroidMirrorApp`、`CFBundleIdentifier=io.github.wangzan101.androidmirror`、`CFBundleShortVersionString=0.1.0`、`CFBundleIconFile=AppIcon`、`LSMinimumSystemVersion=15.0`、`NSHighResolutionCapable=true`。

- [ ] **Step 2: 生成占位 `AppIcon.icns`**

用 `iconutil`：准备一个 1024×1024 单色 PNG 放入 `AppIcon.iconset/`，`iconutil -c icns AppIcon.iconset -o Resources/AppIcon.icns`。

- [ ] **Step 3: 写 `scripts/package.sh`**

流程：`swift build -c release` → 组装 `dist/AndroidMirror.app/Contents/{MacOS,Resources}` → 拷 `adb`/`scrcpy-server.jar`/`AppIcon.icns`/`LICENSE` 进 Resources → 用模板生成 `Info.plist` → 对 `adb` 执行 `chmod +x`。

- [ ] **Step 4: 打包并启动验证**

Run: `bash scripts/package.sh && open dist/AndroidMirror.app` — Expected: `.app` 双击/`open` 能启动、连真机、画面正常（验证 Bundle 定位 + 资源拷贝 + 权限位正确）。

- [ ] **Step 5: Commit**

```bash
git add -A && git commit -m "feat: .app 打包脚本与 Info.plist/图标"
```

---

### Task 3: 设置页（编码参数可配置）

**Files:**
- Create: `Sources/AndroidMirrorCore/VideoConfig.swift`
- Create: `Tests/AndroidMirrorCoreTests/VideoConfigTests.swift`
- Modify: `Sources/AndroidMirrorApp/ConnectionManager.swift`（编码参数由 `VideoConfig` 提供，不再写死常量）
- Create: `Sources/AndroidMirrorApp/Settings.swift`（`UserDefaults` 读写）
- Create: `Sources/AndroidMirrorApp/SettingsWindowController.swift`（档位 + 编码选择 UI）

**Interfaces:**
- Consumes: 现有 `ConnectionManager` 常量。
- Produces:
  - `struct VideoConfig { let codec: String; let maxSize: String; let bitRate: String; let maxFps: String }`
  - `enum VideoPreset { case fluent, balanced, sharp; var config: VideoConfig }`（流畅 720/4M/30、平衡 1440/8M/45、清晰 1920/12M/60；codec 默认 h265）
  - `Settings.load() -> VideoConfig` / `Settings.save(_:)`（`UserDefaults`）
  - `SettingsWindowController` 提供档位 NSPopUpButton + 编码 H.264/H.265 切换，保存后回调重连。

- [ ] **Step 1: 写失败测试 `VideoConfigTests.swift`**

断言三档预设的具体值（`balanced.config.maxSize == "1440"`、`bitRate == "8000000"`、`maxFps == "45"`、`codec == "h265"`；`fluent`/`sharp` 同理）；`Settings` 的 load/save 用 `UserDefaults` 注入 suite 名做往返（save 后 load 相等）。

- [ ] **Step 2: 运行确认失败**

Run: `swift test --filter VideoConfigTests` — Expected: 编译失败。

- [ ] **Step 3: 实现 `VideoConfig.swift`**

`VideoConfig` struct + `VideoPreset` enum + `Settings`（load/save 走 `UserDefaults(suiteName:)`，默认返回 balanced）。

- [ ] **Step 4: 运行确认通过**

Run: `swift test --filter VideoConfigTests` — Expected: PASS。

- [ ] **Step 5: `ConnectionManager` 改用 `VideoConfig`**

spawn 参数从 `Self.videoCodec/maxSize/...` 改为读 `Settings.load()`，拼接 `video_codec=/max_size=/bit_rate=/max_fps=`。

- [ ] **Step 6: 实现 `SettingsWindowController`**

菜单栏加「设置…」入口，弹出窗口：档位 `NSPopUpButton`（流畅/平衡/清晰）+ 编码 `NSPopUpButton`（H.264/H.265）。选择保存到 `Settings` 并回调 AppDelegate 触发重连（新参数生效）。

- [ ] **Step 7: 编译 + 全量测试 + 手动验证**

Run: `swift build && swift test` — Expected: 全绿；运行后改档位 → 重连 → 日志显示新 `session` 分辨率 / `codec` 变化。

- [ ] **Step 8: Commit**

```bash
git add -A && git commit -m "feat: 设置页（分辨率/码率/帧率/编码档位）"
```

---

### Task 4: 打磨（菜单栏、Dock 图标、About）

**Files:**
- Modify: `Sources/AndroidMirrorApp/AppDelegate.swift`（`applicationDidFinishLaunching` 建菜单）
- Modify: `Sources/AndroidMirrorApp/main.swift`（`NSApplication` 常规启动、`setActivationPolicy(.regular)`）

**Interfaces:**
- Produces: 标准 macOS 菜单栏（App 菜单含 About/隐藏/退出）、Dock 图标显示。

- [ ] **Step 1: 建菜单栏**

在 AppDelegate 建主菜单：App 菜单（About、隐藏、退出，⌘Q）、「设置…」入口（接 Task 3 的 SettingsWindowController）。

- [ ] **Step 2: 确保 Dock 图标 + About 面板**

`main.swift` 用 `NSApplication.shared` + `setActivationPolicy(.regular)`；App 菜单「关于」用 `NSApp.orderFrontStandardAboutPanel`。

- [ ] **Step 3: 编译 + 手动验证**

Run: `swift build` — Expected: 编译通过；运行后菜单栏可退出（⌘Q）、打开设置、About 面板显示。

- [ ] **Step 4: Commit**

```bash
git add -A && git commit -m "feat: 菜单栏、Dock 图标与 About"
```

---

### Task 5: 签名 + 公证 + DMG + Homebrew cask（脚本模板）

**Files:**
- Create: `scripts/sign.sh`（codesign + 公证）
- Create: `scripts/make-dmg.sh`（hdiutil 打包 DMG）
- Create: `packaging/Homebrew/android-mirror.rb`（cask formula 模板）

**Interfaces:**
- Produces: 签名并公证的 `dist/AndroidMirror.dmg`，及 Homebrew cask 模板（账号由用户填）。

- [ ] **Step 1: 写 `scripts/sign.sh`**

`codesign --deep --force --options runtime --sign "Developer ID Application: <你的证书>" dist/AndroidMirror.app` → `notarytool submit` → `xcrun stapler staple`。证书名/团队 ID 用变量占位。

- [ ] **Step 2: 写 `scripts/make-dmg.sh`**

用 `hdiutil create -volname AndroidMirror -srcfolder dist/AndroidMirror.app` 生成 DMG（含 Applications 软链可选）。

- [ ] **Step 3: 写 `packaging/Homebrew/android-mirror.rb`**

cask 模板：`version`、`sha256`、`url`（指向 GitHub Release 的 DMG）、`app "AndroidMirror.app"`。留占位注释。

- [ ] **Step 4: 文档说明**

在 README 或 `docs/` 补「分发」说明：如何填证书跑 sign.sh、生成 DMG、上 GitHub Release、提交 cask。

- [ ] **Step 5: Commit**

```bash
git add -A && git commit -m "chore: 签名/公证/DMG/Homebrew cask 脚本模板"
```

---

## 收尾

- [ ] 更新 `docs/2026-11-21-design.md` 的「状态」与「工程结构」：记录依赖内嵌、`.app` 打包、设置页、分发脚本。
- [ ] 全量 `swift test` 全绿 + `bash scripts/package.sh` 产物可启动。
