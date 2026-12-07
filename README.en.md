<div align="center">

# Porthole

**Mirror and control your Android phone on your Mac. Native, responsive, plug and play.**

A native macOS client for [scrcpy](https://github.com/Genymobile/scrcpy)

[![macOS 15+](https://img.shields.io/badge/macOS-15%2B-000000?logo=apple)](#requirements)
[![Swift 6](https://img.shields.io/badge/Swift-6-F05138?logo=swift&logoColor=white)](Package.swift)
[![License: Apache 2.0](https://img.shields.io/badge/license-Apache%202.0-blue)](LICENSE)

[简体中文](README.md) · English

</div>

<!-- Screenshot: docs/images/hero.png (mirror window next to the console). Uncomment once it exists.
<p align="center"><img src="docs/images/hero.png" alt="Porthole mirror window and console" width="820"></p>
-->

> [!NOTE]
> The app's interface is currently in Simplified Chinese only. An English UI is on the roadmap.

## Why Porthole

[scrcpy](https://github.com/Genymobile/scrcpy) is the best way to mirror an Android phone: low latency, sharp image, free and open source. But it is a command-line tool, so you open a terminal and remember flags every time.

Porthole keeps scrcpy on the phone side and rebuilds the Mac side as a real Mac app in Swift: VideoToolbox hardware decoding, Metal rendering, native windows and menus. It feels like macOS's built-in iPhone Mirroring, only with an Android phone on the other end.

- No terminal, no flags
- No need to install adb or scrcpy: both are bundled
- Video and input travel only between your Mac and your phone, never through a server

## Features

- **Plug in and mirror**: connect a phone over USB and its mirror window opens automatically (can be turned off)
- **Responsive**: hardware-decoded H.264 / H.265 rendered with Metal, up to 1920 px at 60 fps
- **Mouse control**: click, drag, scroll wheel and trackpad scrolling, with adjustable scroll speed in the console; right-click goes Back, middle-click goes Home
- **Type like a real keyboard**: Porthole appears to the phone as a physical keyboard, so the on-screen keyboard stays hidden; ⌘C / ⌘V and friends work as usual
- **Two-way clipboard**: copy on the Mac, paste on the phone, and the other way round
- **Navigation bar**: Back, Home and Recents always at the bottom of the window, plus keyboard shortcuts
- **Several phones at once**: one window per phone, each independent
- **Console**: one window to manage every phone, with quality and codec remembered per phone
- **Wireless (experimental)**: switch a USB-connected phone to Wi-Fi in one click, then unplug
- **Auto-reconnect**: the picture comes back after the screen sleeps or the cable is replugged
- **Menu bar icon**: device status at a glance, one click to connect

## Installation

### Requirements

- macOS 15 Sequoia or later on an Apple silicon Mac
- An Android 5.0+ phone with USB debugging enabled

### Download

Download `Porthole.dmg` from [Releases](../../releases/latest), open it and drag Porthole into Applications.

adb and scrcpy-server are bundled inside the app; nothing else to install.

## Getting started

1. Enable **USB debugging** on the phone: in Settings › About phone, tap Build number seven times to unlock Developer options, then turn on USB debugging there. Menu locations vary by brand.
2. Open Porthole and connect the phone with a cable.
3. When the phone asks "Allow USB debugging?", tap Allow (ticking "Always allow from this computer" is recommended).
4. The mirror window opens on its own. That's it.

Press <kbd>⌘</kbd><kbd>1</kbd> to open the console, where you can see every device and adjust quality.

**Going wireless**: with the phone connected by cable, click the "…" next to it in the console and choose "切换为无线连接" (Switch to wireless). Once it succeeds you can unplug. The Mac and the phone must be on the same Wi-Fi network.

## Keyboard shortcuts

While a mirror window is in front, typing goes straight to the phone. ⌘C, ⌘V, ⌘X, ⌘A and ⌘Z work on the phone just as on the Mac (Porthole sends ⌘ as the Ctrl key Android expects).

**Right-click is Back** and **middle-click is Home**.

These shortcuts act on the most recently used mirror window:

| Action | Shortcut |
|---|---|
| Back | <kbd>⌘</kbd><kbd>[</kbd> |
| Home | <kbd>⇧</kbd><kbd>⌘</kbd><kbd>H</kbd> |
| Recents | <kbd>⇧</kbd><kbd>⌘</kbd><kbd>R</kbd> |
| Reconnect | <kbd>⌘</kbd><kbd>R</kbd> |
| Open console | <kbd>⌘</kbd><kbd>1</kbd> or <kbd>⌘</kbd><kbd>,</kbd> |

## Quality presets

Set per phone in the console, or change the default. Changes reconnect automatically; no restart needed.

| Preset | Long edge | Bitrate | Frame rate | Good for |
|---|---|---|---|---|
| Smooth (流畅) | 720 | 4 Mbps | 30 | Weak Wi-Fi |
| Balanced (平衡, default) | 1440 | 8 Mbps | 45 | Everyday use |
| Sharp (清晰) | 1920 | 12 Mbps | 60 | USB or strong Wi-Fi |

H.265 is the default codec for better quality; switch to H.264 if a device has trouble with it.

## Troubleshooting

<details>
<summary><b>The phone shows as "unauthorized"</b></summary>

The debugging prompt on the phone was not accepted. Replug the cable and tap Allow on the phone. If the prompt never appears, use "Revoke USB debugging authorizations" in Developer options and plug in again.

</details>

<details>
<summary><b>I can see the screen but clicks and typing do nothing</b></summary>

Some devices, notably Xiaomi and Redmi, need an extra option in Developer options: **USB debugging (Security settings)**. Turn it on, then reboot the phone once.

</details>

<details>
<summary><b>It never connects, or the screen stays black</b></summary>

Switch that phone's codec to **H.264** in the console and try again; a few devices have a faulty H.265 encoder. If no picture arrives within 10 seconds, Porthole shows the reason in the window.

</details>

<details>
<summary><b>Symbols come out wrong</b></summary>

Porthole sends keys using the US keyboard layout. On the phone, go to Settings › System › Languages & input › Physical keyboard and set the layout to English (US). Menu locations vary by brand.

</details>

<details>
<summary><b>Wireless connection fails</b></summary>

- Make sure the Mac and the phone are on the same Wi-Fi network and the router does not isolate clients (common on guest networks).
- The first time, macOS asks whether Porthole may access the local network; allow it. You can check under System Settings › Privacy & Security › Local Network.
- If switching fails, Porthole puts the phone back on USB so you can keep going.

</details>

## How it works

```mermaid
flowchart LR
    subgraph Phone["Android phone · scrcpy-server"]
        E["Screen encoder<br/>H.264 / H.265"]
        J["Touch injection<br/>virtual keyboard"]
    end
    subgraph Mac["Mac · Porthole"]
        D["VideoToolbox<br/>hardware decode"] --> R["Metal rendering"]
        I["Mouse · keyboard · clipboard"]
    end
    E -- "video stream (adb)" --> D
    I -- "control messages (adb)" --> J
```

Porthole pushes scrcpy-server to the phone and runs it there; the phone side encodes the screen and injects input. The Mac side receives the video stream over a local adb tunnel, decodes it with VideoToolbox and draws it with Metal, then sends mouse, keyboard and clipboard events back using the scrcpy protocol. The keyboard is a virtual UHID device, which is why the phone treats it as real hardware and keeps the on-screen keyboard hidden.

For protocol details, the connection state machine and the pitfalls found along the way, see the [design document](docs/2026-11-21-design.md) (in Chinese).

## Building from source

Requires macOS 15 and Swift 6 (Xcode 16 or the Command Line Tools).

1. Clone this repository.
2. Provide the two bundled dependencies, `Resources/adb` and `Resources/scrcpy-server.jar` (must be scrcpy **5.0.1**). They are not in git; see the [distribution guide](docs/distribution.md#0-前置) for where to get them. For development you can skip this if adb and scrcpy are already installed on your Mac.
3. Build and run:

```bash
swift build
```

```bash
swift run Porthole
```

```bash
swift test
```

To package an `.app` (output in `dist/Porthole.app`):

```bash
bash scripts/package.sh
```

Signing, notarization and DMG creation are covered in the [distribution guide](docs/distribution.md).

## Roadmap

- [ ] Fall back to Wi-Fi automatically when the USB cable is unplugged
- [ ] Custom device names
- [ ] Audio forwarding
- [ ] Drag and drop to install APKs and transfer files
- [ ] Screen recording
- [ ] Intel Mac support
- [ ] English interface

## Contributing

Issues and pull requests are welcome.

Logic that does not touch the UI, such as protocol encoding and device parsing, lives in `PortholeCore` with unit tests; please run `swift test` before sending a PR. For larger features, opening an issue first to discuss is appreciated.

## Acknowledgements

- [scrcpy](https://github.com/Genymobile/scrcpy) by Genymobile: Porthole's phone side is scrcpy-server, unmodified. This project would not exist without it.
- [Android SDK Platform-Tools](https://developer.android.com/tools/releases/platform-tools): the bundled adb.

## License

Porthole is released under the [Apache License 2.0](LICENSE). The bundled scrcpy-server and adb are also licensed under Apache 2.0; see [Resources/LICENSE](Resources/LICENSE).

Porthole is an independent project and is not affiliated with Google or Genymobile. Android is a trademark of Google LLC.
