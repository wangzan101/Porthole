import Foundation
import PortholeCore

/// App 级偏好（与编码参数分开存）。
enum AppPreferences {
    private static let autoMirrorKey = "autoMirrorUsb"

    /// 插上 USB 设备（或刚点了允许调试）时自动开始镜像。默认开。
    static var autoMirrorUsb: Bool {
        get { UserDefaults.standard.object(forKey: autoMirrorKey) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: autoMirrorKey) }
    }

    private static let scrollSpeedKey = "scrollSpeed"

    /// 镜像窗口里的滚动速度：滑块位置 `[-1, 1]`，0 为默认（见 `ScrollSpeed`）。
    /// 每次滚动时读取，所以改了立刻生效，不需要重连。
    static var scrollSpeed: Double {
        get { ScrollSpeed.clamped(UserDefaults.standard.object(forKey: scrollSpeedKey) as? Double ?? ScrollSpeed.defaultPosition) }
        set { UserDefaults.standard.set(ScrollSpeed.clamped(newValue), forKey: scrollSpeedKey) }
    }
}
