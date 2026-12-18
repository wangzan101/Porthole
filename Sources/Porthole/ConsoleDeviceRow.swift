import AppKit
import SwiftUI
import PortholeCore

/// 控制台里的一台手机：左缩略图，中间名字 + 状态 + 连接方式（镜像中再加导航键和画质标签），
/// 右边一个主按钮（开始镜像 / 停止）+ ⋯ 菜单。右键整行出同一个菜单。行高固定，列表高度好算。
struct DeviceRow: View {
    static let height: CGFloat = 114

    let entry: DeviceEntry
    let model: HubModel

    private var device: Device { entry.device }
    private var state: ConnectionState? { model.sessionStates[device.serial] }
    private var settingsKey: String { model.settingsKey(for: device.serial) }
    private var isHighlighted: Bool { model.highlightedSerial == device.serial }

    var body: some View {
        HStack(spacing: 12) {
            PhoneThumbnail(image: state == nil ? nil : model.thumbnails[device.serial],
                           live: state != nil) {
                model.onShowMirror?(device.serial)
            }
            info
            Spacer(minLength: 8)
            trailing
        }
        .padding(.horizontal, 12)
        .frame(height: Self.height)
        .background(isHighlighted ? Color.accentColor.opacity(0.15) : .clear)
        .animation(.easeInOut(duration: 0.3), value: isHighlighted)
        .contentShape(Rectangle())
        .contextMenu { deviceMenu }
    }

    // MARK: 中间

    private var info: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                Text(device.displayName)
                    .font(.body.weight(.medium))
                    .lineLimit(1)
                if let state { StatusPill(state: state) }
            }
            if let hint = device.unavailableHint, entry.twin?.isOnline != true { // 鸿蒙拔线后走无线，不提示插线
                Label(hint, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .lineLimit(2)
            } else {
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            if model.switchingToWifi.contains(device.serial) {
                HStack(spacing: 4) {
                    ProgressView().controlSize(.mini).scaleEffect(0.7).frame(width: 10, height: 10)
                    Text("正在切换为无线…")
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            if state != nil {
                HStack(spacing: 8) {
                    NavKeyGroup(enabled: state == .streaming) { code in
                        model.onNavKey?(device.serial, code)
                    }
                    qualityChip
                }
                .padding(.top, 2)
            }
        }
    }

    private var subtitle: String {
        if entry.twin != nil { return "USB + 无线 · \(device.serial)" }
        let transport: String
        switch device.transport {
        case .usb: transport = "USB"
        case .wifi: transport = "无线"
        case .emulator: transport = "模拟器"
        }
        return "\(device.isHarmony ? "鸿蒙 · " : "")\(transport) · \(device.serial)"
    }

    /// 镜像中显示这台手机当前用的画质，比如「平衡 · 1440p · 45 帧」。
    private var qualityChip: some View {
        let config = model.config(forKey: settingsKey)
        let preset = VideoPreset.matching(config)
        var text = "\(preset.title) · \(preset.specs)"
        if config.codec == "h264" || device.isHarmony { text += " · H.264" } // 鸿蒙的投屏组件只出 H.264
        return Text(text)
            .font(.caption2)
            .foregroundStyle(.secondary)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(Color.primary.opacity(0.05), in: Capsule())
            .help(model.hasOwnConfig(settingsKey)
                  ? "这台手机单独设置的画质，点 ⋯ 可以改"
                  : "跟随默认画质，点 ⋯ 可以给这台手机单独设置")
            .fixedSize()
    }

    // MARK: 右边

    private var trailing: some View {
        HStack(spacing: 6) {
            if state != nil {
                Button("停止") { model.onDisconnect?(device.serial) }
            } else if device.isOnline || entry.twin?.isOnline == true {
                Button("开始镜像") { model.onConnect?(device) }
                    .buttonStyle(.borderedProminent)
            }
            Menu { deviceMenu } label: { Image(systemName: "ellipsis") }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .help("更多")
        }
    }

    // MARK: 菜单（⋯ 和右键共用）

    /// nil = 跟随默认。
    private var presetBinding: Binding<VideoPreset?> {
        let key = settingsKey
        return Binding(
            get: { model.hasOwnConfig(key) ? VideoPreset.matching(model.config(forKey: key)) : nil },
            set: { preset in
                if let preset {
                    model.setConfig(preset.config(codec: model.config(forKey: key).codec), forKey: key)
                } else {
                    model.clearConfig(forKey: key)
                }
            })
    }

    private var codecBinding: Binding<String> {
        let key = settingsKey
        return Binding(
            get: { model.config(forKey: key).codec },
            set: { codec in
                model.setConfig(VideoPreset.matching(model.config(forKey: key)).config(codec: codec), forKey: key)
            })
    }

    @ViewBuilder
    private var deviceMenu: some View {
        if state != nil {
            Button("显示镜像窗口") { model.onShowMirror?(device.serial) }
            Button("重新连接") { model.onReconnect?(device.serial) }
            Divider()
        }
        Picker("这台手机的画质", selection: presetBinding) {
            Text("跟随默认（\(VideoPreset.matching(model.defaultConfig).title)）").tag(VideoPreset?.none)
            ForEach(VideoPreset.allCases) { preset in
                Text(preset.title).tag(VideoPreset?.some(preset))
            }
        }
        .pickerStyle(.inline)
        if !device.isHarmony {
            Picker("视频编码", selection: codecBinding) {
                Text("H.265").tag("h265")
                Text("H.264").tag("h264")
            }
            .pickerStyle(.menu)
        }
        Divider()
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
