import AppKit
import SwiftUI
import PortholeCore

/// 控制台窗口（启动即显示，关闭只是隐藏）：所有手机一行一台，正在镜像的手机可直接发导航键、重连、
/// 单独改清晰度 / 编码；底部是无线连接和通用设置（默认画质、自动镜像）。
/// 窗口总数 = 1 个控制台 + N 个镜像窗口；镜像窗口标题栏 ⚙️、⌘1、⌘, 都打开这一个窗口。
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
            _ = model.hotspotGateway
            _ = model.showPairingPanel
            _ = model.pairError
            _ = model.pairNotice
            _ = model.notice?.text
            _ = model.sessionStates.count
            _ = model.availableUpdate?.version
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

    /// 窗口被关、被挡、最小化时停掉缩略图刷新。
    func windowDidChangeOcclusionState(_ notification: Notification) {
        updateVisibility()
    }

    private func updateVisibility() {
        let visible = window.map { $0.isVisible && $0.occlusionState.contains(.visible) } ?? false
        if model.consoleVisible != visible { model.consoleVisible = visible }
    }

    func showConsole() {
        window?.makeKeyAndOrderFront(nil)
        // 不让系统把焦点自动给 IP 输入框（打开控制台就出现蓝色焦点框，按键也会被它吞掉）；
        // 用户点进输入框时才获得焦点。
        window?.makeFirstResponder(nil)
        NSApp.activate(ignoringOtherApps: true)
        updateVisibility()
        model.refreshNetworkContext()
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
        VStack(alignment: .leading, spacing: 0) {
            if let update = model.availableUpdate {
                UpdateBanner(version: update.version, notes: update.notes,
                             onInstall: { model.onInstallUpdate?() }, onSkip: { model.onSkipUpdate?() })
                    .padding(.bottom, 16)
            }
            SectionHeader(title: "设备", note: model.entries.isEmpty ? nil : "\(model.entries.count) 台")
            deviceGroup
            noticeBanner

            SectionHeader(title: "无线连接", note: "用数据线不需要").padding(.top, 18)
            wirelessGroup

            SectionHeader(title: "通用").padding(.top, 18)
            GeneralGroup(model: model)

            SectionHeader(title: "默认画质", note: "新手机都用这个").padding(.top, 18)
            DefaultQualityGroup(model: model)
            Text("改了之后，正在镜像的手机会自动重连生效。")
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(.top, 6)
                .padding(.leading, 4)
        }
        .padding(20)
        .frame(width: 520)
        .fixedSize(horizontal: false, vertical: true)
    }

    /// 每行固定高，列表高度 = 行数 × 行高（加分隔线），超过上限开始滚动，窗口不会无限长高。
    private var listHeight: CGFloat {
        let n = CGFloat(model.entries.count)
        return min(n * DeviceRow.height + max(0, n - 1), 400)
    }

    @ViewBuilder
    private var deviceGroup: some View {
        if !model.hasLoaded {
            SettingsGroup {
                HStack { Spacer(); ProgressView().controlSize(.small); Spacer() }
                    .frame(height: DeviceRow.height)
            }
        } else if model.entries.isEmpty {
            SettingsGroup {
                VStack(spacing: 6) {
                    Image(systemName: "cable.connector")
                        .font(.system(size: 26))
                        .foregroundStyle(.secondary)
                    Text("未检测到设备").font(.body.weight(.medium))
                    Text("用 USB 线连接安卓手机，并在「开发者选项」里打开「USB 调试」")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .frame(height: 130)
            }
        } else {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(spacing: 0) {
                        ForEach(Array(model.entries.enumerated()), id: \.element.id) { index, entry in
                            if index > 0 { Divider().padding(.leading, 68) }
                            DeviceRow(entry: entry, model: model).id(entry.id)
                        }
                    }
                }
                .scrollBounceBehavior(.basedOnSize)
                .frame(height: listHeight)
                .clipShape(RoundedRectangle(cornerRadius: 10))
                .groupChrome()
                .onChange(of: model.highlightedSerial) {
                    guard let serial = model.highlightedSerial else { return }
                    withAnimation { proxy.scrollTo(serial, anchor: .center) }
                }
            }
        }
    }

    @ViewBuilder
    private var noticeBanner: some View {
        if let notice = model.notice {
            let tint: Color = notice.isError ? .orange : .green
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Image(systemName: notice.isError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                    .foregroundStyle(tint)
                Text(notice.text).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 4)
                Button { model.dismissNotice() } label: { Image(systemName: "xmark") }
                    .buttonStyle(.borderless)
                    .help("关闭")
            }
            .font(.caption)
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
            .padding(.top, 8)
        }
    }

    private var wirelessGroup: some View {
        VStack(alignment: .leading, spacing: 6) {
            SettingsGroup {
                if let gw = model.hotspotGateway {
                    HStack(spacing: 8) {
                        Image(systemName: "personalhotspot").foregroundStyle(.secondary)
                        VStack(alignment: .leading, spacing: 1) {
                            Text("当前 Wi-Fi 网关：\(gw)")
                                .font(.callout)
                            Text("若 Mac 正连着手机热点，可直接一键连接")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 4)
                        Button { model.refreshNetworkContext() } label: {
                            Image(systemName: "arrow.clockwise")
                        }
                        .buttonStyle(.borderless)
                        .help("刷新当前 Wi-Fi 网关")
                        if model.hotspotBusy {
                            ProgressView().controlSize(.small)
                        }
                        Button("连接热点手机") { Task { await model.connectHotspotGateway() } }
                            .disabled(model.hotspotBusy || model.manualBusy)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                }
                HStack(spacing: 8) {
                    Image(systemName: "wifi").foregroundStyle(.secondary)
                    TextField("手机 IP 和端口，如 192.168.1.8:5555", text: $model.manualHost)
                        .textFieldStyle(.roundedBorder)
                        .onSubmit { Task { await model.connectManual() } }
                        .disabled(model.manualBusy || model.hotspotBusy)
                    if model.manualBusy {
                        ProgressView().controlSize(.small)
                    }
                    Button("连接") { Task { await model.connectManual() } }
                        .disabled(model.manualBusy || model.hotspotBusy || model.manualHost.trimmingCharacters(in: .whitespaces).isEmpty)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                DisclosureGroup("无数据线配对（Android 11+ 无线调试配对码）", isExpanded: $model.showPairingPanel) {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 8) {
                            TextField("配对地址，如 192.168.43.1:37123", text: $model.pairHost)
                                .textFieldStyle(.roundedBorder)
                                .disabled(model.pairBusy)
                            TextField("6位配对码", text: $model.pairCode)
                                .textFieldStyle(.roundedBorder)
                                .frame(width: 100)
                                .onSubmit { Task { await model.pairWifi() } }
                                .disabled(model.pairBusy)
                            if model.pairBusy {
                                ProgressView().controlSize(.small)
                            }
                            Button("配对") { Task { await model.pairWifi() } }
                                .disabled(model.pairBusy
                                          || model.pairHost.trimmingCharacters(in: .whitespaces).isEmpty
                                          || model.pairCode.trimmingCharacters(in: .whitespaces).isEmpty)
                        }
                        if let err = model.pairError {
                            Text(err).font(.caption).foregroundStyle(.red)
                        } else if let ok = model.pairNotice {
                            Text(ok).font(.caption).foregroundStyle(.green)
                        } else {
                            Text("在手机「开发者选项 › 无线调试 › 使用配对码配对设备」查看地址与 6 位数字。")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.top, 6)
                }
                .font(.caption)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
            }
            Group {
                if let err = model.manualError {
                    Text(err).foregroundStyle(.red)
                } else {
                    Text("用数据线连手机不用填这里，插上就自动识别。开热点或用 WiFi 时：若之前插线点过「切换为无线连接」，手机不重启前点上方「连接热点手机」即可直接连。")
                        .foregroundStyle(.secondary)
                }
            }
            .font(.caption)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.leading, 4)
        }
    }
}

/// 有新版本时控制台顶部的提示条：点「更新」直接下载安装，「更新内容」看说明，× 跳过这个版本。
private struct UpdateBanner: View {
    let version: String
    let notes: String
    let onInstall: () -> Void
    let onSkip: () -> Void
    @State private var showingNotes = false

    private var trimmedNotes: String { notes.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "arrow.down.circle.fill")
                .font(.system(size: 22))
                .foregroundStyle(Color.accentColor)
            VStack(alignment: .leading, spacing: 2) {
                Text("Porthole \(version) 已发布").font(.body.weight(.medium))
                Text("更新时会重新打开，正在镜像的手机会自动接回")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            if !trimmedNotes.isEmpty {
                Button("更新内容") { showingNotes = true }
                    .buttonStyle(.link)
                    .popover(isPresented: $showingNotes, arrowEdge: .bottom) {
                        ScrollView {
                            Text(LocalizedStringKey(trimmedNotes))
                                .font(.callout)
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(14)
                        }
                        .frame(width: 340)
                        .frame(maxHeight: 260)
                    }
            }
            Button("更新", action: onInstall)
                .buttonStyle(.borderedProminent)
            Button(action: onSkip) { Image(systemName: "xmark") }
                .buttonStyle(.borderless)
                .help("跳过这个版本")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(Color.accentColor.opacity(0.10), in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.accentColor.opacity(0.25), lineWidth: 0.5))
    }
}

/// 通用：自动镜像 + 自动检查更新 + 滚动速度。
private struct GeneralGroup: View {
    @Bindable var model: HubModel
    @State private var dragging = false

    var body: some View {
        SettingsGroup {
            GroupRow(title: "插上 USB 时自动开始镜像") {
                Toggle("插上 USB 时自动开始镜像", isOn: $model.autoMirrorUsb)
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    .labelsHidden()
            }
            GroupRow(title: "息屏镜像", subtitle: "镜像时关掉手机屏幕，在 Mac 上照常操作") {
                Toggle("息屏镜像", isOn: $model.screenOffWhileMirroring)
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    .labelsHidden()
            }
            GroupRow(title: "声音转发到 Mac", subtitle: "镜像时手机静音，由 Mac 播放（重连生效）") {
                Toggle("声音转发到 Mac", isOn: $model.audioForwarding)
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    .labelsHidden()
            }
            GroupRow(title: "自动检查更新", subtitle: "每天一次，有新版本时在这里提示") {
                Toggle("自动检查更新", isOn: $model.autoCheckUpdates)
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    .labelsHidden()
            }
            GroupRow(title: "滚动速度", subtitle: "触控板和鼠标滚轮") {
                HStack(spacing: 6) {
                    Text("慢").font(.caption).foregroundStyle(.secondary)
                    slider
                    Text("快").font(.caption).foregroundStyle(.secondary)
                    Button { model.scrollSpeed = ScrollSpeed.defaultPosition } label: {
                        Image(systemName: "arrow.counterclockwise")
                    }
                    .buttonStyle(.borderless)
                    .help("恢复默认")
                    .opacity(isDefault ? 0 : 1)
                    .disabled(isDefault)
                }
            }
        }
    }

    private var isDefault: Bool { model.scrollSpeed == ScrollSpeed.defaultPosition }

    /// 拖动时在滑块圆点上方浮出当前倍率。
    private var slider: some View {
        Slider(value: $model.scrollSpeed, in: ScrollSpeed.range, step: ScrollSpeed.step) { editing in
            dragging = editing
        }
        .labelsHidden()
        .frame(width: 170)
        .overlay(alignment: .topLeading) {
            if dragging {
                GeometryReader { geo in
                    let range = ScrollSpeed.range
                    let fraction = (model.scrollSpeed - range.lowerBound) / (range.upperBound - range.lowerBound)
                    let knob: CGFloat = 20
                    Text(ScrollSpeed.multiplierLabel(for: model.scrollSpeed))
                        .font(.caption2.monospacedDigit().weight(.semibold))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(.regularMaterial, in: Capsule())
                        .overlay(Capsule().strokeBorder(.separator, lineWidth: 0.5))
                        .fixedSize()
                        .position(x: knob / 2 + CGFloat(fraction) * (geo.size.width - knob), y: -10)
                }
                .allowsHitTesting(false)
            }
        }
    }
}

/// 默认画质：清晰度分段 + 参数摘要；视频编码。
private struct DefaultQualityGroup: View {
    let model: HubModel

    private var preset: VideoPreset { VideoPreset.matching(model.defaultConfig) }

    var body: some View {
        SettingsGroup {
            GroupRow(title: "清晰度", subtitle: preset.summary) {
                Picker("清晰度", selection: Binding(
                    get: { preset },
                    set: { model.setDefaultConfig($0.config(codec: model.defaultConfig.codec)) })) {
                    ForEach(VideoPreset.allCases) { p in Text(p.title).tag(p) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
            }
            GroupRow(title: "视频编码", subtitle: "老机型连不上时，换成 H.264") {
                Picker("视频编码", selection: Binding(
                    get: { model.defaultConfig.codec },
                    set: { model.setDefaultConfig(preset.config(codec: $0)) })) {
                    Text("H.265").tag("h265")
                    Text("H.264").tag("h264")
                }
                .labelsHidden()
                .fixedSize()
            }
        }
    }
}
