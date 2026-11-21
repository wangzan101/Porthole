# Android Mirror MVP Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 把已验证的 spike（单文件 `main.swift`）重构为正式的 Swift Package 工程，产出可运行、可测试的 Mac 原生安卓镜像 MVP。

**Architecture:** 拆成 `AndroidMirrorCore`（纯逻辑库：协议解析/控制编码/坐标换算，可单元测试）+ `AndroidMirrorApp`（GUI：连接/硬解/Metal 渲染/窗口/输入）。Core 不依赖任何 GUI 框架，App 依赖 Core。

**Tech Stack:** Swift 6（swiftc 6.4）、AppKit、Metal、VideoToolbox、XCTest（Swift Package）。

**Spec:** `docs/2026-11-21-design.md`（本计划从 spec 推导，执行者两份都读）

## Global Constraints

- Swift 6，macOS 27（Apple Silicon）。
- 复用 scrcpy-server 5.0.1：`/opt/homebrew/Cellar/scrcpy/5.0.1/share/scrcpy/scrcpy-server`。
- adb：`/opt/homebrew/bin/adb`。
- 协议全大端字节序。
- Core 库禁止 import AppKit/AVFoundation/Metal/CoreMedia（纯逻辑，保持可测）。
- 纯本地（USB），不接远程。

## Review Focus

1. media packet 先于 config packet 到达（解码器未初始化）→ 应丢弃该帧而非崩溃。
2. 设备旋转触发新 session packet（宽高变化）→ 坐标换算与渲染尺寸随之更新。
3. 窗口缩放时坐标越界 → 换算结果 clamp 到 `[0, size-1]`。
4. 断线重连后旧 decoder session 残留 → 每次 config packet 重建 session。
5. `scrollingDeltaY` 极值（快速甩动）→ 滚动值 clamp 到 `[-1, 1]`。

---

### Task 1: Swift Package 脚手架 + Binary 大端读写

**Files:**
- Create: `Package.swift`
- Create: `Sources/AndroidMirrorCore/Binary.swift`
- Create: `Tests/AndroidMirrorCoreTests/BinaryTests.swift`
- Create: `.gitignore`（忽略 `.build/`、`scrcpy-spike`）

**Interfaces:**
- Produces:
  - `Binary.readU16be(_ b: [UInt8], _ off: Int) -> UInt16`
  - `Binary.readU32be(_ b: [UInt8], _ off: Int) -> UInt32`
  - `Binary.writeU16be(_ buf: inout [UInt8], _ off: Int, _ v: UInt16)`
  - `Binary.writeU32be(_ buf: inout [UInt8], _ off: Int, _ v: UInt32)`
  - `Binary.writeU64be(_ buf: inout [UInt8], _ off: Int, _ v: UInt64)`
  - `Binary.writeI16fp(_ buf: inout [UInt8], _ off: Int, _ f: Float)`

- [ ] **Step 1: 初始化 git 仓库**

```bash
cd ~/scrcpy-native && git init && git add -A && git commit -m "chore: spike 原型与设计文档"
```

- [ ] **Step 2: 写 `Package.swift`**

三个 target：`AndroidMirrorCore`（library）、`AndroidMirrorApp`（executable，依赖 Core）、`AndroidMirrorCoreTests`（test，依赖 Core）。平台 `.macOS(.v15)`。

- [ ] **Step 3: 写失败测试 `BinaryTests.swift`**

断言（含字节序）：`readU32be([0x68,0x32,0x36,0x34], 0) == 0x68323634`；`writeI16fp` 写 `1.0` 后 `readU16be == 0x7FFF`，写 `-1.0` 后 `readU16be == 0x8001`；`writeU64be` 写 `UInt64.max` 后前 8 字节全 `0xFF`。

- [ ] **Step 4: 运行测试确认失败**

Run: `swift test` — Expected: 编译失败（`Binary` 未定义）。

- [ ] **Step 5: 实现 `Binary.swift`**

按上述签名实现大端读写与 `writeI16fp`（float `[-1,1]` → `Int16(c * 32767)`）。

- [ ] **Step 6: 运行测试确认通过**

Run: `swift test` — Expected: PASS。

- [ ] **Step 7: Commit**

```bash
git add -A && git commit -m "feat: Binary 大端读写与定点数"
```

---

### Task 2: VideoStreamParser（帧头解析 + Annex-B/AVCC + SPS/PPS）

**Files:**
- Create: `Sources/AndroidMirrorCore/VideoStreamParser.swift`
- Test: `Tests/AndroidMirrorCoreTests/VideoStreamParserTests.swift`

**Interfaces:**
- Consumes: `Binary.readU32be`
- Produces:
  - `enum FrameKind { case session, media }`
  - `struct FrameHeader { let kind: FrameKind; let isConfig: Bool; let isKeyframe: Bool; let size: Int; let width: Int; let height: Int }`
  - `VideoStreamParser.parseFrameHeader(_ header: [UInt8]) -> FrameHeader?`（header 恒 12 字节）
  - `VideoStreamParser.splitAnnexB(_ data: [UInt8]) -> [[UInt8]]`
  - `VideoStreamParser.annexBToAVCC(_ data: [UInt8]) -> Data`
  - `VideoStreamParser.extractSPSPPS(_ configData: [UInt8]) -> (sps: [UInt8], pps: [UInt8])?`

- [ ] **Step 1: 写失败测试**

`testParseSessionPacket`：`[0x80,0,0,0, 0,0,4,0xEC, 0,0,0x0A,0xF0]` → `kind == .session, width == 1260, height == 2800`。
`testParseMediaPacket`：首字节 `0x60`（config+keyframe），后 4 字节 size `0x00000010` → `isConfig && isKeyframe && size == 16`。
`testAnnexBToAVCC`：`[0,0,0,1, 0x65, 1,2,3]` → 输出 `[0,0,0,4, 0x65,1,2,3]`。
`testExtractSPSPPS`：config 含 NAL type 7 与 8 → 返回非空且 `sps[0]&0x1F == 7`、`pps[0]&0x1F == 8`。
`testParseHeaderWrongSize`：`[0x80]`（不足 12 字节）→ `nil`。

- [ ] **Step 2: 运行确认失败**

Run: `swift test` — Expected: FAIL（类型未定义）。

- [ ] **Step 3: 实现 `VideoStreamParser.swift`**

`parseFrameHeader` 用 `byte0 & 0x80` 区分 session/media；media 用 `& 0x40`（config）、`& 0x20`（keyframe），size 读 `readU32be(header, 8)`。`splitAnnexB` 先匹配 4 字节 `00 00 00 01` 再 3 字节 `00 00 01`，去 start code。`extractSPSPPS` 用 `splitAnnexB` 后按 `nal[0]&0x1F` 找 7/8。

- [ ] **Step 4: 运行确认通过**

Run: `swift test` — Expected: PASS。

- [ ] **Step 5: Commit**

```bash
git add -A && git commit -m "feat: 视频流帧头解析与 Annex-B/AVCC 转换"
```

---

### Task 3: ControlMessage 编码

**Files:**
- Create: `Sources/AndroidMirrorCore/ControlMessage.swift`
- Test: `Tests/AndroidMirrorCoreTests/ControlMessageTests.swift`

**Interfaces:**
- Consumes: `Binary.writeU16be/U32be/U64be/I16fp`
- Produces:
  - `ControlMessage.touch(action: UInt8, x: UInt32, y: UInt32, width: UInt16, height: UInt16, actionButton: UInt32, buttons: UInt32) -> [UInt8]`（32 字节，type=2，pointer_id=`UInt64.max`，pressure=`0xFFFF`）
  - `ControlMessage.scroll(x: UInt32, y: UInt32, width: UInt16, height: UInt16, vscroll: Float, hscroll: Float) -> [UInt8]`（21 字节，type=3）
  - `ControlMessage.screenWake(action: UInt8) -> [UInt8]`（2 字节，type=4）

- [ ] **Step 1: 写失败测试**

`testTouchLayout`：`touch(...)` 输出 `count == 32`，`[0]==2`，`[1]==action`，`Binary.readU64be` 于 offset 2 `== UInt64.max`，offset 10/14 为 x/y，`[22]==0xFF,[23]==0xFF`。
`testScrollLayout`：`scroll(...)` 输出 `count == 21`，`[0]==3`，vscroll=1.0 时 offset 15 读 `0x7FFF`。
`testScreenWake`：`screenWake(0)` 输出 `[4, 0]`。

- [ ] **Step 2: 运行确认失败**

Run: `swift test` — Expected: FAIL。

- [ ] **Step 3: 实现 `ControlMessage.swift`**

按 spec 5.1 字节布局实现三个静态方法。

- [ ] **Step 4: 运行确认通过**

Run: `swift test` — Expected: PASS。

- [ ] **Step 5: Commit**

```bash
git add -A && git commit -m "feat: 控制消息编码（touch/scroll/唤醒）"
```

---

### Task 4: CoordinateMapper（坐标换算 + 滚动增益）

**Files:**
- Create: `Sources/AndroidMirrorCore/CoordinateMapper.swift`
- Test: `Tests/AndroidMirrorCoreTests/CoordinateMapperTests.swift`

**Interfaces:**
- Produces:
  - `CoordinateMapper.mapToDevice(px: Double, py: Double, viewW: Double, viewH: Double, videoW: Double, videoH: Double) -> (x: UInt32, y: UInt32)`（Y 翻转：`y = (1 - py/viewH) * videoH`，结果 clamp 到 `[0, size-1]`）
  - `CoordinateMapper.scrollValue(fromDeltaY dy: Double, scale: Double) -> Float`（`dy * scale / 16`，clamp `[-1,1]`）

- [ ] **Step 1: 写失败测试**

`testMapCenter`：`mapToDevice(px:210, py:450, viewW:420, viewH:900, videoW:1260, videoH:2800)` → `x == 630, y == 1400`。
`testMapTopLeftCorner`：`(0,0)` → `x == 0, y == 2799`（Y 翻转）。
`testMapClamp`：`px = 9999` → `x == 1259`（clamp）。
`testScrollValue`：`scrollValue(fromDeltaY: 8, scale: 1.0/3.0)` 约等于 `0.166`（容差 0.001）；`fromDeltaY: 10000` → `1.0`（clamp 上界）。

- [ ] **Step 2: 运行确认失败**

Run: `swift test` — Expected: FAIL。

- [ ] **Step 3: 实现 `CoordinateMapper.swift`**

按上述公式实现，注意 `max(0, min(size-1, ...))` 与浮点取整。

- [ ] **Step 4: 运行确认通过**

Run: `swift test` — Expected: PASS。

- [ ] **Step 5: Commit**

```bash
git add -A && git commit -m "feat: 坐标换算与滚动增益"
```

---

### Task 5: ConnectionManager（adb + socket + 断线重连）

**Files:**
- Create: `Sources/AndroidMirrorApp/ConnectionManager.swift`

**Interfaces:**
- Consumes: `VideoStreamParser.parseFrameHeader`、`ControlMessage.*`
- Produces:
  - `final class ConnectionManager { func connectAndRun(videoHandler: (Int32) -> Void) -> Bool; func cleanup() }`
  - `videoHandler` 在 video socket 就绪后被调用（接收方用 `recv` 读流并回调）。
  - 关键参数写死为常量：`SERIAL`（运行时可注入）、`PORT=27183`、`SCRCPY_VERSION="5.0.1"`、`ADB`、`SERVER_PATH`。

- [ ] **Step 1: 实现 `ConnectionManager.swift`**

把 spike `main.swift` 的 `startConnection/connectAndRun/cleanupDevice` 逻辑迁入，接口改为注入式：`push → reverse → listen → spawn(stay_awake=true) → accept(video,control) → 回调 videoHandler`，循环重连（`connectAndRun` 返回 `false` 时 sleep 2s 重试，正常断开 sleep 1s）。保留 `signal(SIGPIPE, SIG_IGN)`。

- [ ] **Step 2: 编译验证**

Run: `swift build` — Expected: 编译通过。

- [ ] **Step 3: 手动验证（连真机）**

Run: `swift run AndroidMirrorApp` — Expected: 日志显示 `push 成功 → 监听 → accept video/control → 解码帧数增长`；锁屏后自动重连日志出现 `连接断开，自动重连`。

- [ ] **Step 4: Commit**

```bash
git add -A && git commit -m "feat: 连接管理与断线重连"
```

---

### Task 6: VideoDecoder（VideoToolbox 硬解）

**Files:**
- Create: `Sources/AndroidMirrorApp/VideoDecoder.swift`

**Interfaces:**
- Consumes: `VideoStreamParser.extractSPSPPS`、`annexBToAVCC`
- Produces:
  - `final class VideoDecoder { var onFrame: ((CVPixelBuffer) -> Void)?; func feed(_ data: [UInt8], isConfig: Bool) }`
  - config 时用 `extractSPSPPS` → `CMVideoFormatDescriptionCreateFromH264ParameterSets` → `VTDecompressionSessionCreate`（输出 `kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange` + Metal 兼容）。

- [ ] **Step 1: 实现 `VideoDecoder.swift`**

迁入 spike 解码逻辑。config packet 每次重建 session（覆盖旧 session，满足 Review Focus 4）。media packet 在 `session == nil` 时直接丢弃（不崩溃，满足 Review Focus 1）。media packet 经 `annexBToAVCC` → `CMSampleBuffer` → `VTDecompressionSessionDecodeFrame`（flags 用 `._EnableAsynchronousDecompression, ._EnableTemporalProcessing`），回调 `onFrame`。

- [ ] **Step 2: 编译验证**

Run: `swift build` — Expected: 编译通过。

- [ ] **Step 3: 手动验证**

Run: `swift run AndroidMirrorApp` — Expected: 日志 `[decoder] 就绪 1260x2800`，帧数持续增长，无崩溃。

- [ ] **Step 4: Commit**

```bash
git add -A && git commit -m "feat: VideoToolbox 硬解"
```

---

### Task 7: MetalRenderer（NV12 渲染）

**Files:**
- Create: `Sources/AndroidMirrorApp/MetalRenderer.swift`

**Interfaces:**
- Produces:
  - `final class MetalRenderer: NSObject, MTKViewDelegate { init?(view: MTKView); func setFrame(_ pb: CVPixelBuffer); func mtkView(_:drawableSizeWillChange:); func draw(in view: MTKView) }`
  - shader 用 `makeLibrary(source:)` 运行时编译；单三角形 uv 用 `{(0,1),(2,1),(0,-1)}`（Y 翻转，见 spec 5.4 坑 1）；Y 纹理 `r8Unorm`、UV 纹理 `rg8Unorm`。

- [ ] **Step 1: 实现 `MetalRenderer.swift`**

迁入 spike 渲染逻辑（含内嵌 shader、`CVMetalTextureCache`、`setFrame` 线程安全存最新帧）。

- [ ] **Step 2: 编译验证**

Run: `swift build` — Expected: 编译通过。

- [ ] **Step 3: 手动验证**

Run: `swift run AndroidMirrorApp` — Expected: 窗口显示清晰画面，比例正确，无花屏/糊。

- [ ] **Step 4: Commit**

```bash
git add -A && git commit -m "feat: Metal NV12 渲染"
```

---

### Task 8: App 组装（窗口 + 输入事件 + 设备检测）

**Files:**
- Create: `Sources/AndroidMirrorApp/main.swift`
- Create: `Sources/AndroidMirrorApp/AppDelegate.swift`
- Create: `Sources/AndroidMirrorApp/MirrorView.swift`

**Interfaces:**
- Consumes: `ConnectionManager`、`VideoDecoder`、`MetalRenderer`、`CoordinateMapper`、`ControlMessage`
- Produces: 可运行 App。`MirrorView` 回调 `onTouch(action: CGPoint)` / `onScroll(point: Float, Float)`；`AppDelegate` 负责窗口、宽高比锁定（`contentAspectRatio`）、设备序列号注入、串起各组件。

- [ ] **Step 1: 实现三个文件**

迁入 spike 的 `AppDelegate/MirrorView/main` 逻辑。输入处理改用 `CoordinateMapper.mapToDevice` 与 `ControlMessage` 生成消息。滚动增益用 `CoordinateMapper.scrollValue(fromDeltaY:scale:)`，`scale = 1.0/3.0`。

- [ ] **Step 2: 编译验证**

Run: `swift build` — Expected: 编译通过。

- [ ] **Step 3: 手动验证（全链路）**

Run: `swift run AndroidMirrorApp` — Expected: 插真机一键连接 → 镜像清晰实时 → 点击/拖动/滚动生效 → 宽高比正确 → 息屏后自动重连。

- [ ] **Step 4: Commit**

```bash
git add -A && git commit -m "feat: App 组装与输入事件"
```

---

## 收尾

- [ ] 删除 spike 遗留：`main.swift`、`scrcpy-spike`（已由 git 历史保留）。
- [ ] 更新 `docs/2026-11-21-design.md` 的「状态」与「工程结构」小节，记录最终结构。
