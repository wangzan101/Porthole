import Foundation

/// 鸿蒙会话每次重连前选线路：USB 在线走 USB；否则走「切换为无线连接」时记下的无线连接（在线的话）。
/// 这样拔线后同一个窗口自己接上无线，插回 USB 后下次重连又回到 USB，不用另开窗口。
public enum HosRoute {
    public static func pick(phone: String, wifiTwins: [String], devices: [Device]) -> Device? {
        if let d = devices.first(where: { $0.serial == phone }), d.isOnline { return d }
        for w in wifiTwins {
            if let d = devices.first(where: { $0.serial == w }), d.isOnline { return d }
        }
        return nil
    }

    /// 两条都不在线时给用户看的提示：有记录过的无线连接就说无线（HarmonyTracker 在自动重连），否则说数据线。
    public static func waitingHint(phone: String, wifiTwins: [String], devices: [Device]) -> String {
        if let w = wifiTwins.lazy.compactMap({ s in devices.first { $0.serial == s } }).first, let h = w.unavailableHint {
            return h
        }
        return devices.first { $0.serial == phone }?.unavailableHint ?? "设备已断开，请重新插入 USB 数据线"
    }
}
