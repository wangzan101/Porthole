import Foundation

/// App 级偏好（与编码参数分开存）。
enum AppPreferences {
    private static let autoMirrorKey = "autoMirrorUsb"

    /// 插上 USB 设备（或刚点了允许调试）时自动开始镜像。默认开。
    static var autoMirrorUsb: Bool {
        get { UserDefaults.standard.object(forKey: autoMirrorKey) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: autoMirrorKey) }
    }
}
