import Foundation

/// `adb track-devices -l` 的输出分帧：每条消息 = 4 位十六进制长度 + 该长度的 `devices -l` 文本。
/// 数据按块到达，可能半条或多条，append 后返回本次凑齐的完整消息。
public struct TrackDevicesBuffer: Sendable {
    private var pending: [UInt8] = []

    public init() {}

    public mutating func append(_ bytes: [UInt8]) -> [String] {
        pending.append(contentsOf: bytes)
        var messages: [String] = []
        while pending.count >= 4 {
            guard let lenStr = String(bytes: pending[0..<4], encoding: .ascii),
                  let len = Int(lenStr, radix: 16) else {
                pending.removeAll() // 流错位，丢弃等下一次重启
                break
            }
            guard pending.count >= 4 + len else { break }
            messages.append(String(decoding: pending[4..<(4 + len)], as: UTF8.self))
            pending.removeFirst(4 + len)
        }
        return messages
    }
}

/// 设备列表里的一行：同一台手机同时通过 USB 和 WiFi 连着时合并成一行，WiFi 那条作为 twin。
public struct DeviceEntry: Equatable, Sendable, Identifiable {
    public let device: Device
    /// 同一台手机的另一条连接（目前只有 USB 行带 WiFi twin）。
    public let twin: Device?

    public init(device: Device, twin: Device? = nil) {
        self.device = device
        self.twin = twin
    }

    public var id: String { device.serial }
}

public enum DeviceGrouping {
    /// 合并同一手机的 USB + WiFi 连接（优先展示 USB）。
    /// - physicalSerials: WiFi serial → 手机 `ro.serialno`（USB serial 本身就是 ro.serialno）。
    /// - pinned: 正在镜像的 serial，这些必须单独成行（否则「断开 / 显示」找不到）。
    /// 结果在线的排前面，其余保持 adb 顺序。
    public static func entries(_ devices: [Device], physicalSerials: [String: String],
                               pinned: Set<String> = []) -> [DeviceEntry] {
        // 鸿蒙：USB 离线时也挂上在线的无线连接（会话会自己改走无线）；安卓仍只合并在线的 USB。
        let usbBase = Dictionary(devices.filter { $0.isUsb && ($0.isOnline || $0.isHarmony) }.map { ($0.serial, $0) },
                                   uniquingKeysWith: { a, _ in a })
        var twins: [String: Device] = [:]   // usb serial → wifi device
        var hidden: Set<String> = []
        for d in devices where d.isWifi && d.isOnline && !pinned.contains(d.serial) {
            guard let phys = physicalSerials[d.serial], let base = usbBase[phys], base.isOnline || d.isHarmony,
                  twins[phys] == nil else { continue }
            twins[phys] = d
            hidden.insert(d.serial)
        }
        let visible = devices.filter { !hidden.contains($0.serial) }
        let reachable: (Device) -> Bool = { $0.isOnline || twins[$0.serial] != nil }
        let sorted = visible.filter(reachable) + visible.filter { !reachable($0) }
        return sorted.map { DeviceEntry(device: $0, twin: twins[$0.serial]) }
    }

    /// 相比上一次列表新出现的在线 USB 设备（用于「插上 USB 自动镜像」）。
    public static func newlyOnlineUsb(previous: [Device], current: [Device]) -> [Device] {
        let before = Set(previous.filter(\.isOnline).map(\.serial))
        return current.filter { $0.isUsb && $0.isOnline && !before.contains($0.serial) }
    }
}
