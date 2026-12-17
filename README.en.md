<div align="center">

<img src="docs/images/icon.png" alt="Porthole icon" width="128" height="128">

# Porthole

**iPhone Mirroring, for Android.**

Use your phone without picking it up: reply to messages, use your apps, type and copy-paste, all from your Mac.

<a href="https://github.com/wangzan101/Porthole/releases/latest/download/Porthole.dmg">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/download-en-dark.png">
    <img src="docs/images/download-en-light.png" alt="Download for Mac" width="320">
  </picture>
</a>

<a href="../../releases/latest"><img src="https://img.shields.io/github/v/release/wangzan101/Porthole?label=latest&labelColor=3A3A3C&color=1D1D1F" alt="Latest release"></a> <img src="https://img.shields.io/badge/macOS-15%2B-1D1D1F?logo=apple&logoColor=white&labelColor=3A3A3C&color=1D1D1F" alt="macOS 15+"> <img src="https://img.shields.io/badge/chip-Apple_silicon-1D1D1F?labelColor=3A3A3C&color=1D1D1F" alt="Apple silicon"> <a href="LICENSE"><img src="https://img.shields.io/badge/open_source-Apache_2.0-1D1D1F?labelColor=3A3A3C&color=1D1D1F" alt="Apache 2.0"></a>

<sub>Or install with Homebrew: <code>brew install --cask wangzan101/tap/porthole</code></sub>

[简体中文](README.md) · English

</div>

<p align="center"><img src="docs/images/hero.jpg" alt="iPhone Mirroring, the Porthole Android mirror window and its console side by side on a Mac desktop" width="900"></p>

## What you can do with it

- **Keep your phone out of the way and stay on your Mac**: when a message comes in, read it and reply with your Mac keyboard, without looking down for your phone.
- **Bring mobile-only apps to the big screen**: check-ins, approvals, mini-programs and work apps that only exist on phones, used with a mouse instead of a tiny touchscreen.
- **Demos and tutorials**: put your phone's screen on your Mac for meetings or recordings, then share it so everyone can see.
- **Handle several phones at once**: test devices and spare phones each get their own window, so you never juggle them.

## Why Porthole

- **Ready when you open it**: no terminal, no commands, nothing extra to install. Connect your phone and its screen appears.
- **Feels like a real Mac app**: its own windows, a menu bar icon, keyboard shortcuts and a clipboard shared with your Mac. None of the awkwardness of remote desktop.
- **Smooth and sharp**: up to 60 fps with low latency, so taps and scrolling keep up with you.
- **Private**: the screen and your input travel only between your Mac and your phone. No servers, no account.
- **Free and open source**: no ads, no subscription, no watermark.

## Features

**See**
- The mirror window opens by itself when your phone connects, over USB or Wi-Fi
- Three quality presets (Smooth / Balanced / Sharp), set per phone if you like
- The picture comes back by itself after the screen turns off or the cable is replugged
- Screen-off mirroring: turn the phone's screen off while you keep watching and controlling it on the Mac

**Control**
- Click, drag and scroll with your mouse; right-click for Back, middle-click for Home
- Type with your Mac keyboard and the phone's on-screen keyboard stays hidden; Chinese input works through the phone's own IME
- ⌘C, ⌘V, ⌘Z and friends work on the phone as usual
- Shared clipboard: copy on the Mac, paste on the phone, and the other way round
- Back, Home and Recents buttons live in the title bar, like iPhone Mirroring, so they never cover the screen

**Manage**
- Mirror several phones at once, one window each
- Console: one window showing every phone's status and a live thumbnail, with one click to start or stop
- Menu bar icon: see which phones are connected and connect with one click
- Switch a USB-connected phone to wireless with one click, then unplug it (experimental)

## Download

**Requirements**: macOS 15 Sequoia or later on an Apple silicon (M-series) Mac; a phone running Android 5.0 or later.

**HarmonyOS (experimental)**: HarmonyOS NEXT phones can be mirrored too. You need [DevEco Studio](https://developer.huawei.com/consumer/en/deveco-studio/) installed on the Mac (it provides `hdc` and the casting component; Porthole does not bundle Huawei's binaries) and USB debugging enabled on the phone. Supported: touch, trackpad scrolling and two-finger horizontal swipe for paging, Back/Home/Recents keys, keyboard input and ⌘V paste of text. Not supported yet: clipboard sync, screen-off control, the HarmonyOS emulator.

Download `Porthole.dmg` from [Releases](../../releases/latest), open it and drag Porthole into Applications. The app is signed and notarized by Apple, so it opens without a security warning.

Or install it with [Homebrew](https://brew.sh):

```bash
brew install --cask wangzan101/tap/porthole
```

When a new version comes out, a notice appears at the top of the console, and a small dot shows on the menu bar icon and on the ⚙️ in mirror windows. Click **更新** (Update) and Porthole downloads, replaces and reopens itself, then picks the phones you were mirroring back up. You can also check any time from the menu bar with **检查更新…** (Check for Updates…).

> [!IMPORTANT]
> The app's interface is currently in Chinese only. An English interface is on the [roadmap](#roadmap); the Chinese labels you'll need are given below.

## Getting started

1. **Turn on USB debugging on your phone** (only needed once): go to **Settings › About phone**, tap **Build number** 7 times to unlock Developer options, then turn on **USB debugging** in Developer options. Menu names vary a little between brands.
2. **Open Porthole and connect your phone with a cable.**
3. When the phone asks **Allow USB debugging?**, tap **Allow**. Ticking **Always allow from this computer** is recommended.
4. The mirror window opens by itself, and you're ready to go.

**Want to unplug the cable?** Press <kbd>⌘</kbd><kbd>1</kbd> to open the console (控制台), click the **⋯** to the right of your phone and choose **切换为无线连接** (Switch to wireless). Once it succeeds, you can unplug. Your Mac and phone need to be on the same Wi-Fi network.

## Keyboard shortcuts

While a mirror window is in front, your typing goes straight to the phone.

| Action | Shortcut |
|---|---|
| Back | Right-click, or <kbd>⌘</kbd><kbd>[</kbd> |
| Home | Middle-click, or <kbd>⇧</kbd><kbd>⌘</kbd><kbd>H</kbd> |
| Recents | <kbd>⇧</kbd><kbd>⌘</kbd><kbd>R</kbd> |
| Screen-off mirroring on / off | <kbd>⇧</kbd><kbd>⌘</kbd><kbd>O</kbd> |
| Reconnect | <kbd>⌘</kbd><kbd>R</kbd> |
| Open the console | <kbd>⌘</kbd><kbd>1</kbd> or <kbd>⌘</kbd><kbd>,</kbd> |

## Troubleshooting

<details>
<summary><b>The phone shows as "unauthorized" (未授权)</b></summary>

The USB debugging prompt on the phone wasn't accepted. Unplug and replug the cable, then tap **Allow** on the phone. If the prompt never appears, tap **Revoke USB debugging authorizations** in Developer options and plug in again.

</details>

<details>
<summary><b>I can see the screen, but taps and typing do nothing</b></summary>

Some phones, such as Xiaomi and Redmi, also need **USB debugging (Security settings)** turned on in Developer options (it allows changing permissions and simulating input over USB). Restart the phone once after turning it on.

</details>

<details>
<summary><b>The on-screen keyboard pops up when I type</b></summary>

Normally Porthole makes the phone believe a physical keyboard is attached, so the on-screen keyboard stays hidden. A few phones (some Samsung models among them) don't expose that interface, and Porthole falls back to ordinary key injection: typing still works, the phone just shows its on-screen keyboard as well. Nothing to configure.

</details>

<details>
<summary><b>It never connects, or the screen stays black</b></summary>

In the console, click the phone's **⋯** and switch the video codec to **H.264**; a few phones have trouble with the default codec. If Porthole receives no picture within 10 seconds, the window tells you why.

</details>

<details>
<summary><b>The picture stutters or looks blurry</b></summary>

Pick a different quality preset in the console: **流畅** (Smooth) on weak Wi-Fi, **清晰** (Sharp) over a cable or on strong Wi-Fi. The change applies right away with an automatic reconnect.

| Preset | Picture | Best for |
|---|---|---|
| 流畅 Smooth | 720p · 30 fps | Weak Wi-Fi |
| 平衡 Balanced (default) | 1440p · 45 fps | Everyday use |
| 清晰 Sharp | 1920p · 60 fps | Cable, or strong Wi-Fi |

</details>

<details>
<summary><b>Symbols come out wrong when I type</b></summary>

Porthole sends keys using the US keyboard layout. On the phone, go to **Settings › System › Languages & input › Physical keyboard** and set the layout to **English (US)**. Menu names vary a little between brands.

</details>

<details>
<summary><b>Wireless connection fails</b></summary>

- Make sure your Mac and phone are on the same Wi-Fi network, and that the router doesn't have AP isolation turned on (common on guest networks).
- The first time you connect wirelessly, macOS asks whether Porthole may access the local network. Allow it. You can check this in **System Settings › Privacy & Security › Local Network**.
- If switching fails, Porthole puts the phone back on USB only, so you can keep using it.

</details>

## Roadmap

- [ ] Automatically continue over Wi-Fi after unplugging the cable
- [ ] Nicknames for phones
- [ ] Audio forwarding
- [ ] Drag files into the window to install APKs or transfer files
- [ ] Screen recording
- [ ] Support for Intel Macs
- [ ] English interface

Want something else? Open an [issue](../../issues).

## For developers

### How it works

On the phone, Porthole uses scrcpy-server from the open-source mirroring tool [scrcpy](https://github.com/Genymobile/scrcpy). The Mac side is a native app written from scratch in Swift.

```mermaid
flowchart LR
    subgraph Phone["Android phone · scrcpy-server"]
        E["Screen encoding<br/>H.264 / H.265"]
        J["Touch injection<br/>Emulated physical keyboard"]
    end
    subgraph Mac["Mac · Porthole"]
        D["VideoToolbox<br/>hardware decoding"] --> R["Metal rendering"]
        I["Mouse · Keyboard · Clipboard"]
    end
    E -- "Video stream (adb)" --> D
    I -- "Control messages (adb)" --> J
```

Porthole pushes scrcpy-server to the phone over adb and runs it there; the phone encodes the screen and injects input. The Mac receives the video stream, decodes it with VideoToolbox, renders it with Metal, and sends mouse, keyboard and clipboard events back using the scrcpy protocol. The keyboard is emulated as a real physical keyboard via UHID, so the phone's on-screen keyboard doesn't pop up.

The protocol, state machine and lessons learned are in the [design doc](docs/2026-11-21-design.md) (in Chinese).

### Building from source

Requires macOS 15 and Swift 6 (Xcode 16 or the Command Line Tools).

1. Clone this repository.
2. Provide the two bundled dependencies, `Resources/adb` and `Resources/scrcpy-server.jar` (must be scrcpy **5.0.1**). They are not in git; see the [distribution guide](docs/distribution.md#0-前置) (in Chinese) for where to get them. For development you can skip this if adb and scrcpy are already installed on your Mac.
3. Build, run and test:

```bash
swift build
```

```bash
swift run Porthole
```

```bash
swift test
```

To package a `.app` (output in `dist/Porthole.app`):

```bash
bash scripts/package.sh
```

Signing, notarization and DMG creation are covered in the [distribution guide](docs/distribution.md).

### Contributing

Issues and pull requests are welcome. Logic that doesn't depend on the UI, such as protocol encoding and device parsing, lives in `PortholeCore` with unit tests; please run `swift test` before submitting. For bigger features, it's best to open an issue to discuss first.

## License

Porthole is released under the [Apache License 2.0](LICENSE). The bundled scrcpy-server and adb are also under the Apache License 2.0; see [Resources/LICENSE](Resources/LICENSE).
