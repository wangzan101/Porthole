<div align="center">

# Porthole

**在 Mac 上镜像和操控你的安卓手机。原生、跟手、插上就能用。**

基于 [scrcpy](https://github.com/Genymobile/scrcpy) 的 macOS 原生客户端

[![macOS 15+](https://img.shields.io/badge/macOS-15%2B-000000?logo=apple)](#系统要求)
[![Swift 6](https://img.shields.io/badge/Swift-6-F05138?logo=swift&logoColor=white)](Package.swift)
[![License: Apache 2.0](https://img.shields.io/badge/license-Apache%202.0-blue)](LICENSE)

简体中文 · [English](README.en.md)

</div>

<!-- 截图位：docs/images/hero.png（镜像窗口 + 控制台并排），放好后取消下一行注释
<p align="center"><img src="docs/images/hero.png" alt="Porthole 镜像窗口与控制台" width="820"></p>
-->

## 为什么做 Porthole

[scrcpy](https://github.com/Genymobile/scrcpy) 是目前最好的安卓投屏方案：延迟低、画质好、开源免费。但它是命令行工具，每次都要开终端、记参数。

Porthole 让手机端继续由 scrcpy 负责，把 Mac 端用 Swift 重写成了一个真正的 Mac App：VideoToolbox 硬件解码、Metal 渲染、原生窗口和菜单。用起来就像 macOS 自带的 iPhone 镜像，只不过对面是安卓手机。

- 不用开终端，不用记参数
- 不用另装 adb 和 scrcpy，App 里都带了
- 画面和操作只在 Mac 与手机之间传输，不经过任何服务器

## 功能

- **插上就镜像**：USB 连上手机就自动打开镜像窗口（可以关掉）
- **跟手**：H.264 / H.265 硬件解码 + Metal 渲染，最高 1920 分辨率、60 帧
- **鼠标直接操作**：点击、拖动、滚轮和触控板滚动，滚动速度可以在控制台里调；右键返回，中键回主页
- **像接了实体键盘一样打字**：模拟物理键盘，手机不弹软键盘；英文和符号直接输入，中文用手机输入法打拼音；⌘C / ⌘V 等快捷键照常用
- **剪贴板双向同步**：Mac 上复制，手机上能粘贴；反过来也一样
- **常驻导航条**：窗口底部有返回、主页、多任务，也可以用快捷键
- **多台手机同时镜像**：每台一个窗口，互不影响
- **控制台**：一个窗口管理所有手机，每台手机单独记住清晰度和编码
- **无线连接（实验性）**：一键把 USB 连着的手机切到 WiFi，之后可以拔线
- **自动重连**：手机息屏、拔插数据线后自动恢复画面
- **菜单栏图标**：随时看设备状态，一点就连

## 安装

### 系统要求

- macOS 15 Sequoia 或更新，Apple 芯片（M 系列）的 Mac
- Android 5.0 或更新的手机，并开启 USB 调试

### 下载

从 [Releases](../../releases/latest) 下载 `Porthole.dmg`，打开后把 Porthole 拖进「应用程序」文件夹。

adb 和 scrcpy-server 已经打包在 App 里，不需要另外安装。

## 快速上手

1. 在手机上打开 **USB 调试**：进入「设置 › 关于手机」，连续点「版本号」7 次打开开发者选项，再到开发者选项里打开「USB 调试」。不同品牌的菜单位置略有不同。
2. 打开 Porthole，用数据线连上手机。
3. 手机上弹出「允许 USB 调试吗？」时点允许，建议勾选「始终允许使用这台计算机进行调试」。
4. 镜像窗口自动打开，可以开始用了。

想看所有设备、调清晰度，按 <kbd>⌘</kbd><kbd>1</kbd> 打开控制台。

**无线使用**：先用数据线连上手机，在控制台里点这台手机右侧的「…」，选「切换为无线连接」，成功后就可以拔掉数据线。Mac 和手机需要在同一个 WiFi 下。

## 快捷键

镜像窗口在前台时，键盘输入会直接发给手机。⌘C、⌘V、⌘X、⌘A、⌘Z 在手机上和在 Mac 上一样用（Porthole 会把 ⌘ 换成安卓用的 Ctrl）。

鼠标**右键是返回**，**中键是主页**。

下面这些快捷键作用于最近使用的镜像窗口：

| 操作 | 快捷键 |
|---|---|
| 返回 | <kbd>⌘</kbd><kbd>[</kbd> |
| 主页 | <kbd>⇧</kbd><kbd>⌘</kbd><kbd>H</kbd> |
| 多任务 | <kbd>⇧</kbd><kbd>⌘</kbd><kbd>R</kbd> |
| 重新连接 | <kbd>⌘</kbd><kbd>R</kbd> |
| 打开控制台 | <kbd>⌘</kbd><kbd>1</kbd> 或 <kbd>⌘</kbd><kbd>,</kbd> |

## 清晰度

在控制台里可以给每台手机单独设置，也可以改默认值。改完会自动重连生效，不用重启 App。

| 档位 | 分辨率（长边） | 码率 | 帧率 | 适合 |
|---|---|---|---|---|
| 流畅 | 720 | 4 Mbps | 30 | 信号一般的 WiFi |
| 平衡（默认） | 1440 | 8 Mbps | 45 | 日常使用 |
| 清晰 | 1920 | 12 Mbps | 60 | USB 或信号好的 WiFi |

编码默认用 H.265，画面质量更好；遇到兼容问题可以换成 H.264。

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
<summary><b>一直连不上，或者黑屏没画面</b></summary>

在控制台里把这台手机的编码换成 **H.264** 再试，个别机型的 H.265 编码器有问题。Porthole 在 10 秒内收不到画面时，会在窗口里提示具体原因。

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

## 工作原理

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

Porthole 把 scrcpy-server 推送到手机上运行，手机端负责屏幕编码和注入输入。Mac 端通过 adb 建立的本地通道接收视频流，用 VideoToolbox 硬件解码、Metal 渲染，再把鼠标、键盘和剪贴板按 scrcpy 协议发回手机。键盘通过 UHID 模拟成一个真实的物理键盘，所以手机不会弹出软键盘。

更多细节（协议、状态机、踩过的坑）见 [设计文档](docs/2026-11-21-design.md)。

## 从源码构建

需要 macOS 15 和 Swift 6（Xcode 16 或 Command Line Tools）。

1. 克隆本仓库。
2. 准备两个内置依赖：`Resources/adb` 和 `Resources/scrcpy-server.jar`（必须是 scrcpy **5.0.1**）。它们不在 git 里，获取方法见 [分发文档](docs/distribution.md#0-前置)。开发时如果本机已经装了 adb 和 scrcpy，也可以先跳过这一步。
3. 构建和运行：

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

## 路线图

- [ ] 拔掉 USB 后自动切换到 WiFi 继续镜像
- [ ] 给设备起备注名
- [ ] 声音转发
- [ ] 拖入文件安装 APK、传文件
- [ ] 录屏
- [ ] 支持 Intel Mac
- [ ] 英文界面

## 参与贡献

欢迎提 Issue 和 Pull Request。

协议编解码、设备解析这类不依赖界面的逻辑都放在 `PortholeCore` 里，并配有单元测试；提交前请先跑一遍 `swift test`。改动较大的功能，建议先开 Issue 讨论一下。

## 致谢

- [scrcpy](https://github.com/Genymobile/scrcpy)（Genymobile）：Porthole 的手机端完全使用 scrcpy-server，没有它就没有这个项目。
- [Android SDK Platform-Tools](https://developer.android.com/tools/releases/platform-tools)：内置的 adb。

## 许可

Porthole 以 [Apache License 2.0](LICENSE) 发布。内置的 scrcpy-server 和 adb 同样使用 Apache License 2.0，说明见 [Resources/LICENSE](Resources/LICENSE)。

Porthole 是独立项目，与 Google、Genymobile 没有关联。Android 是 Google LLC 的商标。
