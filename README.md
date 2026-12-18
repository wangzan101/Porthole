<div align="center">

<img src="docs/images/icon.png" alt="Porthole 图标" width="128" height="128">

# Porthole

**苹果的 iPhone 镜像，安卓手机也能用上。**

不用拿起手机，在 Mac 上直接用它：回消息、刷 App、打字、复制粘贴。

<a href="https://github.com/wangzan101/Porthole/releases/latest/download/Porthole.dmg">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/download-dark.png">
    <img src="docs/images/download-light.png" alt="下载 Mac 版" width="320">
  </picture>
</a>

<a href="../../releases/latest"><img src="https://img.shields.io/github/v/release/wangzan101/Porthole?label=%E6%9C%80%E6%96%B0%E7%89%88&labelColor=3A3A3C&color=1D1D1F" alt="最新版本"></a> <img src="https://img.shields.io/badge/macOS-15%2B-1D1D1F?logo=apple&logoColor=white&labelColor=3A3A3C&color=1D1D1F" alt="macOS 15+"> <img src="https://img.shields.io/badge/%E8%8A%AF%E7%89%87-Apple_M_%E7%B3%BB%E5%88%97-1D1D1F?labelColor=3A3A3C&color=1D1D1F" alt="Apple 芯片"> <a href="LICENSE"><img src="https://img.shields.io/badge/%E5%BC%80%E6%BA%90-Apache_2.0-1D1D1F?labelColor=3A3A3C&color=1D1D1F" alt="Apache 2.0"></a>

<sub>或用 Homebrew 安装：<code>brew install --cask wangzan101/tap/porthole</code></sub>

简体中文 · [English](README.en.md)

</div>

<p align="center"><img src="docs/images/hero.jpg" alt="Mac 桌面上并排的 iPhone 镜像、Porthole 安卓镜像窗口和控制台" width="900"></p>

## 用它来做什么

- **手机放一边，专心用 Mac**：消息来了不用低头找手机，在 Mac 上看、用 Mac 键盘回，注意力不离开屏幕。
- **把只有手机版的 App 搬到大屏上**：打卡、审批、小程序、只有手机版的工作软件，在电脑上用鼠标点，比在小屏上戳方便。
- **演示和教学**：开会、录教程时把手机画面放到 Mac 上，再共享出去，大家都看得清。
- **同时管几台手机**：测试机、备用机各开一个窗口，不用来回拿起放下。

## 为什么选 Porthole

- **打开就能用**：不用开终端、敲命令，也不用另外装任何工具；连上手机，画面自己弹出来。
- **用起来像 Mac 自己的 App**：独立窗口、菜单栏图标、快捷键、剪贴板和 Mac 互通，没有「远程桌面」的别扭感。
- **跟手、清楚**：画面最高 60 帧，延迟很低，点击和滚动都跟手。
- **隐私放心**：画面和操作只在你的 Mac 和手机之间传，不经过任何服务器，不用注册账号。
- **免费开源**：没有广告、没有会员、没有水印。

## 功能

**看**
- 手机连上就自动弹出镜像窗口，USB 和 WiFi 都能用
- 三档清晰度（流畅 / 平衡 / 清晰），每台手机可以单独设置
- 手机息屏、拔插数据线后自动恢复画面
- 息屏镜像：镜像时关掉手机屏幕，在 Mac 上照常看和操作

**操作**
- 鼠标点击、拖动、滚动；右键返回，中键回主页
- 直接用 Mac 键盘打字，手机不会弹出软键盘；中文用手机输入法打拼音
- ⌘C、⌘V、⌘Z 这些快捷键在手机上照常用
- 剪贴板两边互通：Mac 上复制，手机上粘贴，反过来也行
- 返回、主页、多任务按钮常驻在窗口标题栏，像 iPhone 镜像一样不占画面

**管理**
- 多台手机同时镜像，每台一个窗口
- 控制台：一个窗口看所有手机的状态和实时缩略图，一键开始或停止
- 菜单栏图标：随时看哪些手机连着，一点就连
- 一键把 USB 连着的手机切到无线，之后可以拔线（实验性）

## 下载安装

**系统要求**：macOS 15 Sequoia 或更新、Apple 芯片（M 系列）的 Mac；Android 5.0 或更新的手机。

**鸿蒙（实验性）**：HarmonyOS NEXT 手机也能镜像，需要 Mac 上装好 [DevEco Studio](https://developer.huawei.com/consumer/cn/deveco-studio/)（提供 `hdc` 和投屏组件；Porthole 不内置华为的二进制），手机打开「USB 调试」。支持触摸、触控板滚动和双指横滑翻页、返回/主页/多任务键、键盘输入和 ⌘V 粘贴文字；暂不支持剪贴板同步、熄屏控制和鸿蒙模拟器。

从 [Releases](../../releases/latest) 下载 `Porthole.dmg`，打开后把 Porthole 拖到「应用程序」就装好了。安装包已签名并通过 Apple 公证，第一次打开不会有安全警告。

也可以用 [Homebrew](https://brew.sh) 安装：

```bash
brew install --cask wangzan101/tap/porthole
```

以后有新版本，控制台顶部会出现提示，菜单栏图标和镜像窗口的 ⚙️ 上也会多一个小圆点。点「更新」就会自动下载、替换并重新打开，正在镜像的手机会自动接回。也可以随时从菜单栏点「检查更新…」。

## 快速上手

1. **在手机上打开 USB 调试**（只需要做一次）：进入「设置 › 关于手机」，连续点「版本号」7 次打开开发者选项，再在开发者选项里打开「USB 调试」。不同品牌的菜单位置略有不同。
2. **打开 Porthole，用数据线连上手机。**
3. 手机上弹出「允许 USB 调试吗？」时点**允许**，建议勾选「始终允许使用这台计算机进行调试」。
4. 镜像窗口自动打开，可以开始用了。

**想拔掉数据线？** 按 <kbd>⌘</kbd><kbd>1</kbd> 打开控制台，点这台手机右侧的「⋯」，选「切换为无线连接」，成功后就可以拔线。Mac 和手机需要连同一个 WiFi。

## 快捷键

镜像窗口在前面时，键盘输入会直接发给手机。

| 操作 | 快捷键 |
|---|---|
| 返回 | 鼠标右键，或 <kbd>⌘</kbd><kbd>[</kbd> |
| 主页 | 鼠标中键，或 <kbd>⇧</kbd><kbd>⌘</kbd><kbd>H</kbd> |
| 多任务 | <kbd>⇧</kbd><kbd>⌘</kbd><kbd>R</kbd> |
| 息屏镜像 开 / 关 | <kbd>⇧</kbd><kbd>⌘</kbd><kbd>O</kbd> |
| 重新连接 | <kbd>⌘</kbd><kbd>R</kbd> |
| 打开控制台 | <kbd>⌘</kbd><kbd>1</kbd> 或 <kbd>⌘</kbd><kbd>,</kbd> |

## 常见问题

<details>
<summary><b>手机显示「未授权」</b></summary>

手机上的调试授权弹窗没有点允许。拔插一次数据线，在手机上点「允许」。如果一直不弹窗，到开发者选项里点「撤销 USB 调试授权」，再重新插线。

</details>

<details>
<summary><b>能看到画面，但点击和打字没反应</b></summary>

小米、Redmi 等部分机型需要在开发者选项里额外打开 **「USB 调试（安全设置）」**（允许通过 USB 调试修改权限或模拟点击），打开后重启一次手机。

</details>

<details>
<summary><b>打字时手机弹出软键盘</b></summary>

正常情况下 Porthole 让手机以为接了一个物理键盘，软键盘不会弹。少数机型（部分三星等）系统里没有这个接口，Porthole 会自动退回普通键盘模式：打字照常，只是手机上会多出软键盘。不需要做任何设置。

</details>

<details>
<summary><b>一直连不上，或者黑屏没画面</b></summary>

在控制台里点这台手机的「⋯」，把视频编码换成 **H.264** 再试，个别机型的默认编码有问题。Porthole 在 10 秒内收不到画面时，会在窗口里提示具体原因。

</details>

<details>
<summary><b>画面卡顿或模糊</b></summary>

在控制台里换一档清晰度：WiFi 信号一般选「流畅」，用数据线或 WiFi 很好时选「清晰」。改完会自动重连生效。

| 档位 | 画面 | 适合 |
|---|---|---|
| 流畅 | 720p · 30 帧 | 信号一般的 WiFi |
| 平衡（默认） | 1440p · 45 帧 | 日常使用 |
| 清晰 | 1920p · 60 帧 | 数据线，或信号好的 WiFi |

</details>

<details>
<summary><b>打出来的符号不对</b></summary>

Porthole 按美式键盘布局发送按键。在手机的「设置 › 系统 › 语言和输入法 › 实体键盘」里，把键盘布局设为「英语（美国）」。不同品牌的菜单位置略有不同。

</details>

<details>
<summary><b>无线连接失败</b></summary>

- 确认 Mac 和手机连的是同一个 WiFi，并且路由器没有开启「AP 隔离」（访客网络常见）。
- 第一次无线连接时，macOS 会询问是否允许 Porthole 访问本地网络，需要点允许。可以在「系统设置 › 隐私与安全性 › 本地网络」里检查。
- 切换失败时，Porthole 会把手机恢复成只走 USB，不影响继续使用。

</details>

## 路线图

- [ ] 拔掉数据线后自动切换到 WiFi 继续镜像
- [ ] 给手机起备注名
- [ ] 声音转发
- [ ] 拖文件进窗口：安装 APK、传文件
- [ ] 录屏
- [ ] 支持 Intel 芯片的 Mac
- [ ] 英文界面

有想要的功能，欢迎在 [Issues](../../issues) 里提。

## 给开发者

### 工作原理

Porthole 的手机端用的是开源投屏工具 [scrcpy](https://github.com/Genymobile/scrcpy) 的 scrcpy-server，Mac 端用 Swift 从头写成原生 App。

```mermaid
flowchart LR
    subgraph Phone["安卓手机 · scrcpy-server"]
        E["屏幕编码<br/>H.264 / H.265"]
        J["注入触摸<br/>模拟物理键盘"]
    end
    subgraph Mac["Mac · Porthole"]
        D["VideoToolbox<br/>硬件解码"] --> R["Metal 渲染"]
        I["鼠标 · 键盘 · 剪贴板"]
    end
    E -- "视频流（adb）" --> D
    I -- "控制消息（adb）" --> J
```

Porthole 通过 adb 把 scrcpy-server 推到手机上运行，手机端负责屏幕编码和注入输入。Mac 端接收视频流，用 VideoToolbox 硬件解码、Metal 渲染，再把鼠标、键盘和剪贴板按 scrcpy 协议发回手机。键盘通过 UHID 模拟成真实的物理键盘，所以手机不会弹软键盘。

协议、状态机和踩过的坑见 [设计文档](docs/2026-11-21-design.md)。

### 从源码构建

需要 macOS 15 和 Swift 6（Xcode 16 或 Command Line Tools）。

1. 克隆本仓库。
2. 准备两个内置依赖：`Resources/adb` 和 `Resources/scrcpy-server.jar`（必须是 scrcpy **5.0.1**）。它们不在 git 里，获取方法见 [分发文档](docs/distribution.md#0-前置)。开发时如果本机已经装了 adb 和 scrcpy，可以先跳过这一步。
3. 构建、运行、测试：

```bash
swift build
```

```bash
swift run Porthole
```

```bash
swift test
```

打包成 `.app`（产物在 `dist/Porthole.app`）：

```bash
bash scripts/package.sh
```

签名、公证、生成 DMG 的完整流程见 [分发文档](docs/distribution.md)。

### 参与贡献

欢迎提 Issue 和 Pull Request。协议编解码、设备解析这类不依赖界面的逻辑都放在 `PortholeCore` 里，配有单元测试，提交前请先跑一遍 `swift test`。改动较大的功能，建议先开 Issue 聊一下。

## 许可

Porthole 以 [Apache License 2.0](LICENSE) 发布。内置的 scrcpy-server 和 adb 同样使用 Apache License 2.0，说明见 [Resources/LICENSE](Resources/LICENSE)。
