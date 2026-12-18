import Foundation

/// 鸿蒙「无线地址 → USB 序列号」：鸿蒙没有 ro.serialno 那样能在无线连接上读到的序列号参数，
/// 只能在「切换为无线连接」时记下对应关系，用来把 USB 和无线合成一行、共用画质设置。
/// 手动填地址连上的无线设备没有记录，单独成行。
enum HosWifiTwins {
    private static let key = "harmonyWifiTwins"

    static func usbSerial(for wifiSerial: String) -> String? {
        (UserDefaults.standard.dictionary(forKey: key) as? [String: String])?[wifiSerial]
    }

    /// 这台 USB 手机记录过的无线地址（set 时同一台手机只留一个）。
    static func wifiSerials(for usb: String) -> [String] {
        ((UserDefaults.standard.dictionary(forKey: key) as? [String: String]) ?? [:])
            .filter { $0.value == usb }.map(\.key).sorted()
    }

    static func set(_ wifiSerial: String, usb: String) {
        var d = (UserDefaults.standard.dictionary(forKey: key) as? [String: String]) ?? [:]
        // 同一台手机换了 IP：去掉旧地址
        d = d.filter { $0.value != usb }
        d[wifiSerial] = usb
        UserDefaults.standard.set(d, forKey: key)
    }
}
