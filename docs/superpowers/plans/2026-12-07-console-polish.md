# 控制台精修（方案 2）Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 把控制台重做成分组样式，镜像中的手机显示实时缩略图，低频操作收进 ⋯ 菜单。

**Architecture:** 纯逻辑（删除单独设置、档位参数文案、滚动倍率文案、状态色调、缩略图尺寸）放 PortholeCore 并测试；App 侧 `AppDelegate` 在控制台可见时每 0.5 秒从各会话的 `MetalRenderer` 取最新帧，后台缩成 CGImage 写进 `HubModel.thumbnails`；SwiftUI 视图拆成几个小文件。

**Tech Stack:** Swift 6、SwiftUI + AppKit、CoreImage、Swift Testing。

**Spec:** `docs/superpowers/specs/2026-12-07-console-polish-design.md`（对照稿 `docs/design/console-polish.html` 方案 2）

## Global Constraints

- macOS 15，Swift 6 严格并发；UI 全中文。
- 现有功能一个不能少：导航键、重连、单独画质、切换无线、通过 WiFi 镜像 / 断开 WiFi、复制序列号、提示条、⚙️ 跳转高亮、离线 / 未授权提示、切换无线进行中。
- 窗口高度仍随内容伸缩（`ConsoleWindowController.observeLayout` 机制保留）。
- 缩略图只在控制台窗口可见时刷新，约每 0.5 秒一次。
- 测试命令：`F=/Library/Developer/CommandLineTools/Library/Developer/Frameworks; L=/Library/Developer/CommandLineTools/Library/Developer/usr/lib; swift test -Xswiftc -F -Xswiftc $F -Xlinker -F -Xlinker $F -Xlinker -rpath -Xlinker $F -Xlinker -rpath -Xlinker $L`

## Review Focus

- 选「跟随默认」后，这台手机的设置真的被删掉，正在镜像的会重连用默认档 → Task 1 `removeDeviceOverride` 测试 + Task 2 手动核对。
- 横屏手机画面的缩略图不能拉伸 → Task 1 `ThumbnailSize.fit` 横屏测试。
- 会话结束后缩略图要清掉，否则再次镜像前会短暂闪旧画面 → Task 3 在 `onEnded` 里清。
- 控制台关着时不应该截帧 → Task 3 以窗口 occlusion 状态开关定时器。
- WiFi 手机的单独设置 key 是 ro.serialno（`settingsKey(for:)`），菜单里改画质必须用它 → Task 4 一律走 `model.settingsKey(for:)`。

---

### Task 1: PortholeCore 纯逻辑

**Files:**
- Modify: `Sources/PortholeCore/VideoConfig.swift`、`Sources/PortholeCore/ScrollSpeed.swift`、`Sources/PortholeCore/ConnectionState.swift`
- Create: `Sources/PortholeCore/ThumbnailSize.swift`
- Test: `Tests/PortholeCoreTests/VideoConfigTests.swift`、`ScrollSpeedTests.swift`、新建 `ConsoleDisplayTests.swift`

**Interfaces — Produces:**
- `Settings.removeDeviceOverride(_ key: String, from defaults: UserDefaults = .standard)`
- `VideoPreset.specs: String` —— "720p · 30 帧" / "1440p · 45 帧" / "1920p · 60 帧"
- `ScrollSpeed.multiplierLabel(for position: Double) -> String` —— 1 位小数 + "×"，如 0 → "1.0×"，0.5 → "1.4×"，1 → "2.0×"
- `enum StatusTone { case active, busy, warning }`；`ConnectionState.tone: StatusTone`（streaming→active；connecting/reconnecting/waitingForDevice→busy… 其中 waitingForDevice 和 failed→warning；stopped→busy）
- `enum ThumbnailSize { static func fit(width: Int, height: Int, into box: CGSize) -> CGSize }` 等比缩放进框内

- [ ] Step 1: 写失败测试：`removeOverrideFallsBackToDefault`（存 A 的单独设置→删除→`load(device:"A")` 等于默认，且 `loadDeviceOverrides` 为空，B 不受影响）；`presetSpecs`；`multiplierLabels`（0→"1.0×"、0.5→"1.4×"、-1→"0.5×"、1→"2.0×"）；`statusTones`（.streaming→.active、.connecting(.pushingServer)→.busy、.failed(reason:"x")→.warning、.waitingForDevice(hint:nil)→.warning）；`thumbnailFitPortrait`（1080×2400 进 44×90 → 高 90、宽≈40.5）；`thumbnailFitLandscape`（2400×1080 进 44×90 → 宽 44、高≈19.8）；`thumbnailFitZero`（0×0 → .zero）。
- [ ] Step 2: 跑测试，确认因未定义而失败。
- [ ] Step 3: 实现上面的接口。
- [ ] Step 4: 跑全部测试通过。
- [ ] Step 5: 提交 `feat(core): 控制台精修用到的设置删除、文案和缩略图尺寸`。

### Task 2: HubModel 新状态

**Files:** Modify `Sources/Porthole/HubModel.swift`

**Interfaces — Produces:**
- `func clearConfig(forKey key: String)`：没有单独设置时直接返回；否则删内存 + `Settings.removeDeviceOverride`，再 `onVideoConfigChanged?(key)`（AppDelegate 现有逻辑会让这台重连）。
- `var thumbnails: [String: CGImage] = [:]`（serial → 最新缩略图）
- `var consoleVisible = false`

- [ ] Step 1: 实现；`swift build` 通过。（这两项是胶水，无单测）

### Task 3: 缩略图采集

**Files:**
- Modify: `Sources/Porthole/MetalRenderer.swift`（加 `func latestFrame() -> CVPixelBuffer?`，锁内读）
- Modify: `Sources/Porthole/MirrorSession.swift`（加 `var latestFrame: CVPixelBuffer? { renderer.latestFrame() }`，nonisolated）
- Create: `Sources/Porthole/ThumbnailMaker.swift`：`enum ThumbnailMaker { static func make(_ pb: CVPixelBuffer, maxHeight: CGFloat) -> CGImage? }`，共享一个 `CIContext`，用 `ThumbnailSize.fit` 算目标尺寸，`CILanczosScaleTransform` 或 `transformed(by:)` 缩放。
- Modify: `Sources/Porthole/ConsoleWindowController.swift`：实现 `windowDidChangeOcclusionState`，以及 show / close 时把 `model.consoleVisible` 设为 `window.occlusionState.contains(.visible)`。
- Modify: `Sources/Porthole/AppDelegate.swift`：观察 `hubModel.consoleVisible`，为 true 时起 0.5 秒 `Timer`，对每个 `state == .streaming` 的会话在后台队列 `ThumbnailMaker.make(pb, maxHeight: 180)`，回主线程写 `hubModel.thumbnails[serial]`；false 时停表。`onEnded` 里 `hubModel.thumbnails[serial] = nil`。

- [ ] Step 1: 实现；`swift build` 无警告错误。
- [ ] Step 2: 提交 `feat: 控制台可见时采集镜像缩略图`（可与 Task 2 合并提交）。

### Task 4: 控制台视图重做

**Files:**
- Create: `Sources/Porthole/ConsoleComponents.swift`：`SettingsGroup<Content>`（圆角 10、`.background.secondary` 改为分组底色 + 0.5pt 描边）、`GroupRow`（左标题 + 可选副标题、右控件，最小高 40）、`SectionHeader(title:note:)`、`StatusPill(state:)`（按 `tone` 上色，busy 带小转圈）、`NavKeyGroup(enabled:onKey:)`（三个连在一起的图标按钮，tooltip 返回/主页/多任务）、`PhoneThumbnail(image:live:)`（约 44×90 圆角机身；有图时 `ThumbnailSize.fit` 居中显示，hover 出「显示」遮罩，点击回调）。
- Create: `Sources/Porthole/ConsoleDeviceRow.swift`：新的 `DeviceRow`，固定行高 `static let height: CGFloat = 114`；布局与菜单见 spec「设备行」；⋯ 菜单与右键菜单共用一个 `@ViewBuilder deviceMenu`：显示镜像窗口 / 重新连接（镜像中）、「这台手机的画质」区（跟随默认（当前默认档名）/ 流畅 / 平衡 / 清晰 打勾；视频编码子菜单 H.265 / H.264）、无线相关三项（沿用现有条件）、复制序列号。画质 key 一律 `model.settingsKey(for: device.serial)`；选档位调用 `model.setConfig`，选跟随默认调用 `model.clearConfig`；「跟随默认」只在 `hasOwnConfig` 为 false 时打勾。
- Modify: `Sources/Porthole/ConsoleWindowController.swift`：只保留窗口控制器 + `ConsoleView`（宽 520，区：设备（数量注记）→ 提示条 → 无线连接 → 通用 → 默认画质 → 尾注），删除旧 `DeviceRow`；列表高度 = 行数 × 114，上限 400。
- 文案按 spec 原样：无线输入框 placeholder「IP 地址和端口，如 192.168.1.8:5555」；说明「手机在「开发者选项 › 无线调试」里能看到 IP 和端口。已经用 USB 连着的手机，点 ⋯ 选「切换为无线连接」更省事。」；滚动速度副标题「触控板和鼠标滚轮」；默认画质标题注「新手机都用这个」；编码副标题「老机型连不上时，换成 H.264」；尾注「改了之后，正在镜像的手机会自动重连生效。」
- 滚动速度：拖动时（`Slider(onEditingChanged:)`）在滑块上方浮出 `ScrollSpeed.multiplierLabel`；不在默认值时才显示 ↺ 按钮。

- [ ] Step 1: 实现组件文件，`swift build` 通过。
- [ ] Step 2: 实现设备行，`swift build` 通过。
- [ ] Step 3: 重写 ConsoleView，`swift build` 通过、全部测试通过。
- [ ] Step 4: 真机核对（开发包 + computer-use 截图）：空闲、镜像中（缩略图在动、点缩略图跳窗口）、⋯ 菜单各项、跟随默认、深色模式、无设备、滚动倍率浮标。
- [ ] Step 5: 更新 `docs/2026-11-21-design.md` 控制台相关描述与文件树；提交 `feat: 控制台重做为分组样式，镜像中显示实时缩略图`。
