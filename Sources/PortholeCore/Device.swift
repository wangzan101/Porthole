import Foundation

/// 设备信息：安卓来自 `adb devices -l`，鸿蒙来自 `hdc list targets -v`（状态统一换成 adb 的写法）。
public struct Device: Equatable, Sendable, Identifiable {
    /// 手机系统：安卓走 adb + scrcpy-server，鸿蒙（HarmonyOS NEXT）走 hdc + uitest。
    public enum Platform: Equatable, Sendable {
        case android
        case harmony
    }

    /// 连接方式。
    public enum Transport: Equatable, Sendable {
        case usb
        case wifi
        case emulator
    }

    /// 序列号：USB 设备是纯序列号，WiFi/TCP 设备是 `ip:port`，模拟器是 `emulator-5554`。
    public let serial: String
    /// adb 状态串（`device` / `offline` / `unauthorized` / `no permissions`…）。
    public let state: String
    /// `model:` 字段（如 `Pixel_8`），未授权设备通常没有。
    public let model: String?
    /// `product:` 字段。
    public let product: String?
    /// 是否带 `usb:` 字段（真正的 USB 连接）。
    public let hasUsbField: Bool
    public let platform: Platform

    public init(serial: String, state: String, model: String? = nil, product: String? = nil,
                hasUsbField: Bool = false, platform: Platform = .android) {
        self.serial = serial
        self.state = state
        self.model = model
        self.product = product
        self.hasUsbField = hasUsbField
        self.platform = platform
    }

    public var id: String { serial }

    public var isHarmony: Bool { platform == .harmony }

    /// 换上查到的型号（鸿蒙的 `hdc list targets` 不带型号，要另外查）。
    public func withModel(_ model: String?) -> Device {
        Device(serial: serial, state: state, model: model, product: product, hasUsbField: hasUsbField, platform: platform)
    }

    /// 是否在线可连接（adb 状态为 `device`）。
    public var isOnline: Bool { state == "device" }

    public var transport: Transport {
        if serial.hasPrefix("emulator-") { return .emulator }
        if serial.contains(":") && !hasUsbField { return .wifi }
        return .usb
    }

    /// 是否 USB 连接。
    public var isUsb: Bool { transport == .usb }

    /// 是否 WiFi/TCP 连接（serial 为 `ip:port`，排除回环地址）。
    public var isWifi: Bool { transport == .wifi && !serial.hasPrefix("127.") }

    /// 给人看的名字：有型号用型号（下划线换空格），否则用序列号。
    public var displayName: String {
        if let model, !model.isEmpty {
            return model.replacingOccurrences(of: "_", with: " ")
        }
        if transport == .emulator { return "Android 模拟器" }
        return serial
    }

    /// 连接方式的中文标签。
    public var transportLabel: String {
        switch transport {
        case .usb: return "USB"
        case .wifi: return "WiFi"
        case .emulator: return "模拟器"
        }
    }

    /// 不可连接时给用户的提示（在线返回 nil）。
    public var unavailableHint: String? {
        switch state {
        case "device": return nil
        case "unauthorized": return isHarmony ? "请在手机上点「允许调试」" : "请在手机上点「允许 USB 调试」"
        case "offline":
            if isHarmony && isWifi { return "无线连接已断开，正在自动重连…" } // HarmonyTracker 会自动 tconn
            return isHarmony ? "设备离线，请重新插拔数据线" : "设备离线，请重新插拔或重启 USB 调试"
        case "authorizing": return "正在授权，请稍候…"
        case let s where s.hasPrefix("no permissions"): return "没有访问权限，请重新插拔"
        default: return "设备状态异常（\(state)）"
        }
    }
}

/// 解析 `adb devices -l` 输出。
public enum DeviceListParser {
    public static func parse(_ output: String) -> [Device] {
        var result: [Device] = []
        for rawLine in output.split(whereSeparator: \.isNewline) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line.hasPrefix("List of devices") || line.hasPrefix("*") { continue }
            // 格式：<serial> <state...> [key:value ...]；state 可能含空格（"no permissions (...)"）。
            let tokens = line.split(whereSeparator: { $0 == " " || $0 == "\t" }).map(String.init)
            guard tokens.count >= 2 else { continue }
            let serial = tokens[0]
            var stateParts: [String] = []
            var fields: [String: String] = [:]
            var hasUsb = false
            for t in tokens.dropFirst() {
                if let idx = t.firstIndex(of: ":"), ["usb", "product", "model", "device", "transport_id"].contains(String(t[..<idx])) {
                    let key = String(t[..<idx])
                    fields[key] = String(t[t.index(after: idx)...])
                    if key == "usb" { hasUsb = true }
                } else if fields.isEmpty {
                    stateParts.append(t)
                }
            }
            guard !stateParts.isEmpty else { continue }
            result.append(Device(serial: serial, state: stateParts.joined(separator: " "),
                                 model: fields["model"], product: fields["product"], hasUsbField: hasUsb))
        }
        return result
    }
}
