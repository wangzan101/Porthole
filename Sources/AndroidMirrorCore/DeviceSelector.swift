import Foundation

/// adb 设备（`adb devices` 的一行）。
public struct Device: Equatable {
    public let serial: String
    public let state: String  // "device" = 在线可连接

    public init(serial: String, state: String) {
        self.serial = serial
        self.state = state
    }

    /// 是否在线可连接。
    public var isOnline: Bool { state == "device" }
    /// USB 设备：serial 不含 `:`（如 `R58Mxxxxx`）。
    public var isUsb: Bool { !serial.contains(":") }
    /// WiFi/TCP 设备：serial 含 `:` 且非回环地址（排除 127.x 的模拟器/转发设备）。
    public var isWifi: Bool { serial.contains(":") && !serial.hasPrefix("127.") }
}

/// 从设备列表里选「首选」要连接的设备。
/// 优先级：用户手动指定（若仍在线）→ USB → WiFi → 无。
public enum DeviceSelector {
    public static func preferred(devices: [Device], preferredSerial: String?) -> String? {
        if let p = preferredSerial, devices.contains(where: { $0.serial == p && $0.isOnline }) {
            return p
        }
        if let usb = devices.first(where: { $0.isOnline && $0.isUsb }) {
            return usb.serial
        }
        if let wifi = devices.first(where: { $0.isOnline && $0.isWifi }) {
            return wifi.serial
        }
        return nil
    }
}
