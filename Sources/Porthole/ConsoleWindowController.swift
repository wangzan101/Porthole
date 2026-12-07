import AppKit
import SwiftUI
import PortholeCore

/// 控制台窗口（启动即显示，关闭只是隐藏）：所有手机一行一台，正在镜像的手机可直接发导航键、重连、
/// 单独改清晰度 / 编码；底部是无线连接和通用设置（默认画质、自动镜像）。
/// 窗口总数 = 1 个控制台 + N 个镜像窗口；镜像窗口底栏 ⚙️、⌘1、⌘, 都打开这一个窗口。
final class ConsoleWindowController: NSWindowController, NSWindowDelegate {
    let model: HubModel

    init(model: HubModel) {
        self.model = model
        let hosting = NSHostingController(rootView: ConsoleView(model: model))
        hosting.sizingOptions = [.preferredContentSize]
        let win = NSWindow(contentViewController: hosting)
        win.title = "控制台"
        win.styleMask = [.titled, .closable, .miniaturizable]
        win.isReleasedWhenClosed = false
        win.setContentSize(hosting.view.fittingSize)
        super.init(window: win)
        win.delegate = self
        win.center()
        observeLayout()
    }

    /// 设备数 / 提示文字变化时，窗口高度跟着内容调整（顶部锚定）。
    private func observeLayout() {
        withObservationTracking {
            _ = model.entries.count
            _ = model.hasLoaded
            _ = model.manualError
            _ = model.notice?.text
            _ = model.sessionStates.count
        } onChange: { [weak self] in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    self?.fitWindowToContent()
                    self?.observeLayout()
                }
            }
        }
    }

    private func fitWindowToContent() {
        guard let win = window, let view = win.contentView else { return }
        view.layoutSubtreeIfNeeded()
        let size = view.fittingSize
        guard size.height > 0, abs(size.height - view.frame.height) > 0.5 else { return }
        var frame = win.frameRect(forContentRect: NSRect(origin: .zero, size: size))
        frame.origin.x = win.frame.minX
        frame.origin.y = win.frame.maxY - frame.height
        win.setFrame(frame, display: true, animate: win.isVisible)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func showConsole() {
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    /// 打开控制台并突出显示某台手机那一行（镜像窗口点 ⚙️）。
    func showConsole(focusing serial: String) {
        showConsole()
        model.highlight(serial)
    }

}

// MARK: - SwiftUI

struct ConsoleView: View {
    @Bindable var model: HubModel

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("设备").font(.headline)
            deviceSection
            Divider()
            wirelessSection
            Divider()
            GeneralSettingsSection(model: model)
        }
        .padding(20)
        .frame(width: 460)
        .fixedSize(horizontal: false, vertical: true)
    }

    /// 列表高度按各行高度相加，超过上限开始滚动，窗口不会无限长高。
    private var listHeight: CGFloat {
        let rows = model.entries.map { DeviceRow.height(mirroring: model.isMirroring($0.device.serial)) }
        let total = rows.reduce(0, +) + CGFloat(max(0, rows.count - 1))
        return min(total, 400)
    }

    @ViewBuilder
    private var deviceSection: some View {
        if !model.hasLoaded {
            HStack { Spacer(); ProgressView().controlSize(.small); Spacer() }
                .frame(minHeight: 120)
        } else if model.entries.isEmpty {
            VStack(spacing: 8) {
                Image(systemName: "cable.connector")
                    .font(.system(size: 30))
                    .foregroundStyle(.secondary)
                Text("未检测到设备").font(.body.weight(.medium))
                Text("用 USB 线连接安卓手机，并在「开发者选项」里打开「USB 调试」")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity, minHeight: 120)
        } else {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(spacing: 0) {
                        ForEach(Array(model.entries.enumerated()), id: \.element.id) { index, entry in
                            if index > 0 { Divider().padding(.leading, 52) }
                            DeviceRow(entry: entry, model: model)
                                .frame(height: DeviceRow.height(mirroring: model.isMirroring(entry.device.serial)))
                                .id(entry.id)
                        }
                    }
                }
                .scrollBounceBehavior(.basedOnSize)
                .frame(height: listHeight)
                .clipShape(RoundedRectangle(cornerRadius: 10))
                .background(.background.secondary, in: RoundedRectangle(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(.separator))
                .onChange(of: model.highlightedSerial) {
                    guard let serial = model.highlightedSerial else { return }
                    withAnimation { proxy.scrollTo(serial, anchor: .center) }
                }
            }
        }
        if let notice = model.notice {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Image(systemName: notice.isError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                    .foregroundStyle(notice.isError ? .orange : .green)
                Text(notice.text).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 4)
                Button { model.dismissNotice() } label: { Image(systemName: "xmark") }
                    .buttonStyle(.borderless)
            }
            .font(.caption)
        }
    }

    private var wirelessSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("无线连接").font(.subheadline.weight(.medium))
            HStack {
                TextField("手机 IP，如 192.168.1.8:5555", text: $model.manualHost)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit { Task { await model.connectManual() } }
                    .disabled(model.manualBusy)
                if model.manualBusy {
                    ProgressView().controlSize(.small)
                }
                Button("连接") { Task { await model.connectManual() } }
                    .disabled(model.manualBusy || model.manualHost.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            if let err = model.manualError {
                Text(err).font(.caption).foregroundStyle(.red)
            } else {
                Text("手机需开启「无线调试」，或先用 USB 执行过 adb tcpip 5555")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

/// 通用设置：自动镜像 + 滚动速度 + 默认清晰度 / 编码（没单独设置过的手机都用它）。
private struct GeneralSettingsSection: View {
    @Bindable var model: HubModel

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("通用").font(.subheadline.weight(.medium))
            Toggle("插上 USB 设备时自动开始镜像", isOn: $model.autoMirrorUsb)
            HStack(spacing: 8) {
                Text("滚动速度")
                Slider(value: $model.scrollSpeed, in: ScrollSpeed.range, step: ScrollSpeed.step) {
                    Text("滚动速度")
                } minimumValueLabel: {
                    Text("慢").font(.caption).foregroundStyle(.secondary)
                } maximumValueLabel: {
                    Text("快").font(.caption).foregroundStyle(.secondary)
                }
                .labelsHidden()
                Button("恢复默认") { model.scrollSpeed = ScrollSpeed.defaultPosition }
                    .controlSize(.small)
                    .disabled(model.scrollSpeed == ScrollSpeed.defaultPosition)
            }
            HStack(spacing: 8) {
                Text("默认清晰度")
                PresetPicker(preset: Binding(
                    get: { VideoPreset.matching(model.defaultConfig) },
                    set: { model.setDefaultConfig($0.config(codec: model.defaultConfig.codec)) }))
                Spacer(minLength: 8)
                Text("编码")
                CodecPicker(codec: Binding(
                    get: { model.defaultConfig.codec },
                    set: { model.setDefaultConfig(VideoPreset.matching(model.defaultConfig).config(codec: $0)) }))
            }
            Text("\(VideoPreset.matching(model.defaultConfig).summary)。每台手机也可以在上面单独设置，并会被记住；改了之后正在镜像的手机自动重连生效。部分老机型不支持 H.265，连不上时请换 H.264。")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

private struct PresetPicker: View {
    @Binding var preset: VideoPreset

    var body: some View {
        Picker("清晰度", selection: $preset) {
            ForEach(VideoPreset.allCases) { p in Text(p.title).tag(p) }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .fixedSize()
    }
}

private struct CodecPicker: View {
    @Binding var codec: String

    var body: some View {
        Picker("编码", selection: $codec) {
            Text("H.265").tag("h265")
            Text("H.264").tag("h264")
        }
        .labelsHidden()
        .fixedSize()
    }
}

private struct DeviceRow: View {
    static let headerHeight: CGFloat = 56
    /// 镜像中多出来的两行（导航键 + 画质设置）。
    static let controlsHeight: CGFloat = 66

    static func height(mirroring: Bool) -> CGFloat {
        mirroring ? headerHeight + controlsHeight : headerHeight
    }

    let entry: DeviceEntry
    let model: HubModel

    private var device: Device { entry.device }
    private var state: ConnectionState? { model.sessionStates[device.serial] }
    private var isHighlighted: Bool { model.highlightedSerial == device.serial }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header.frame(height: Self.headerHeight)
            if state != nil {
                controls
                    .padding(.leading, 52)
                    .padding(.trailing, 12)
                    .frame(height: Self.controlsHeight, alignment: .top)
            }
        }
        .background(isHighlighted ? Color.accentColor.opacity(0.15) : .clear)
        .animation(.easeInOut(duration: 0.3), value: isHighlighted)
        .contentShape(Rectangle())
        .contextMenu { moreMenu }
    }

    private var header: some View {
        HStack(spacing: 12) {
            Image(systemName: device.transport == .emulator ? "desktopcomputer" : "iphone")
                .font(.system(size: 22))
                .foregroundStyle(device.isOnline ? .primary : .tertiary)
                .frame(width: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(device.displayName)
                    .font(.body.weight(.medium))
                    .lineLimit(1)
                if let hint = device.unavailableHint {
                    Label(hint, systemImage: "exclamationmark.triangle.fill")
                        .font(.caption)
                        .foregroundStyle(.orange)
                } else {
                    HStack(spacing: 4) {
                        Image(systemName: transportIcon).imageScale(.small)
                        Text(subtitle).lineLimit(1).truncationMode(.middle)
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 8)
            trailing
        }
        .padding(.horizontal, 12)
    }

    /// 镜像中：导航键 + 重连；这台手机自己的清晰度 / 编码。
    private var controls: some View {
        let serial = device.serial
        let key = model.settingsKey(for: serial)
        let streaming = state == .streaming
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                navButton("返回", "chevron.backward", KeycodeMap.back).disabled(!streaming)
                navButton("主页", "circle", KeycodeMap.home).disabled(!streaming)
                navButton("多任务", "square.on.square", KeycodeMap.appSwitch).disabled(!streaming)
                Spacer(minLength: 8)
                Button("重新连接") { model.onReconnect?(serial) }
            }
            HStack(spacing: 8) {
                Text("清晰度").foregroundStyle(.secondary)
                PresetPicker(preset: Binding(
                    get: { VideoPreset.matching(model.config(forKey: key)) },
                    set: { model.setConfig($0.config(codec: model.config(forKey: key).codec), forKey: key) }))
                Spacer(minLength: 8)
                Text("编码").foregroundStyle(.secondary)
                CodecPicker(codec: Binding(
                    get: { model.config(forKey: key).codec },
                    set: { model.setConfig(VideoPreset.matching(model.config(forKey: key)).config(codec: $0), forKey: key) }))
            }
            .help(model.hasOwnConfig(key) ? "这台手机的设置（已记住）" : "当前跟随默认设置，修改后单独记住")
        }
        .controlSize(.small)
        .font(.caption)
    }

    private func navButton(_ title: String, _ symbol: String, _ keycode: UInt32) -> some View {
        Button { model.onNavKey?(device.serial, keycode) } label: {
            Label(title, systemImage: symbol)
        }
        .help(title)
    }

    private var subtitle: String {
        var s = "\(device.transportLabel) · \(device.serial)"
        if entry.twin != nil { s = "USB + WiFi · \(device.serial)" }
        return s
    }

    private var transportIcon: String {
        if entry.twin != nil { return "cable.connector" }
        switch device.transport {
        case .usb: return "cable.connector"
        case .wifi: return "wifi"
        case .emulator: return "desktopcomputer"
        }
    }

    @ViewBuilder
    private var trailing: some View {
        HStack(spacing: 8) {
            if model.switchingToWifi.contains(device.serial) {
                ProgressView().controlSize(.small)
                Text("切换无线…").font(.caption).foregroundStyle(.secondary)
            }
            if let state {
                Text(state.shortLabel)
                    .font(.caption)
                    .foregroundStyle(state == .streaming ? .green : (state.isBusy ? .secondary : .orange))
                Button("显示") { model.onShowMirror?(device.serial) }
                Button("断开") { model.onDisconnect?(device.serial) }
            } else if device.isOnline {
                Button("开始镜像") { model.onConnect?(device) }
                    .buttonStyle(.borderedProminent)
            }
            if hasMoreMenu {
                Menu { moreMenu } label: { Image(systemName: "ellipsis") }
                    .menuStyle(.borderlessButton)
                    .menuIndicator(.hidden)
                    .fixedSize()
            }
        }
    }

    private var hasMoreMenu: Bool {
        device.isOnline && (device.isUsb || device.isWifi)
    }

    @ViewBuilder
    private var moreMenu: some View {
        if device.isOnline && device.isUsb && entry.twin == nil {
            Button("切换为无线连接") { Task { await model.switchToWifi(device) } }
                .disabled(model.switchingToWifi.contains(device.serial))
        }
        if let twin = entry.twin {
            Button("通过 WiFi 镜像") { model.onConnect?(twin) }
            Button("断开 WiFi 连接") { model.disconnectWifi(twin.serial) }
        }
        if device.isWifi {
            Button("断开 WiFi 连接") { model.disconnectWifi(device.serial) }
        }
        Button("复制序列号") {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(device.serial, forType: .string)
        }
    }
}
