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

    private static let screenOffKey = "screenOffWhileMirroring"

    /// 息屏镜像：镜像期间关掉手机屏幕（手机不休眠，Mac 上照常看和操作）。默认关。
    static var screenOffWhileMirroring: Bool {
        get { UserDefaults.standard.bool(forKey: screenOffKey) }
        set { UserDefaults.standard.set(newValue, forKey: screenOffKey) }
    }

    private static let audioForwardingKey = "audioForwarding"

    /// 声音转发到 Mac：镜像时手机静音，声音在 Mac 端播放（需要 Android 11+）。默认开。
    static var audioForwarding: Bool {
        get { UserDefaults.standard.object(forKey: audioForwardingKey) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: audioForwardingKey) }
    }

    private static let scrollSpeedKey = "scrollSpeed"

    /// 镜像窗口里的滚动速度：滑块位置 `[-2, 1]`，0 为默认（见 `ScrollSpeed`）。
    /// 每次滚动时读取，所以改了立刻生效，不需要重连。
    static var scrollSpeed: Double {
        get { ScrollSpeed.clamped(UserDefaults.standard.object(forKey: scrollSpeedKey) as? Double ?? ScrollSpeed.defaultPosition) }
        set { UserDefaults.standard.set(ScrollSpeed.clamped(newValue), forKey: scrollSpeedKey) }
    }

    // MARK: - 自动更新

    private static let autoCheckUpdatesKey = "autoCheckUpdates"
    private static let lastUpdateCheckKey = "lastUpdateCheck"
    private static let skippedUpdateVersionKey = "skippedUpdateVersion"

    /// 每天自动检查一次新版本。默认开。
    static var autoCheckUpdates: Bool {
        get { UserDefaults.standard.object(forKey: autoCheckUpdatesKey) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: autoCheckUpdatesKey) }
    }

    /// 上次成功拿到 Release 信息的时间。
    static var lastUpdateCheck: Date? {
        get { UserDefaults.standard.object(forKey: lastUpdateCheckKey) as? Date }
        set { UserDefaults.standard.set(newValue, forKey: lastUpdateCheckKey) }
    }

    /// 用户点了「跳过这个版本」的版本号。
    static var skippedUpdateVersion: String? {
        get { UserDefaults.standard.string(forKey: skippedUpdateVersionKey) }
        set { UserDefaults.standard.set(newValue, forKey: skippedUpdateVersionKey) }
    }

    private static let resumeMirrorsKey = "resumeMirrorsAfterUpdate"

    /// 更新重开前正在镜像的手机（serial），重开后自动接回；读一次就清掉。
    static var resumeMirrorsAfterUpdate: [String] {
        get { UserDefaults.standard.stringArray(forKey: resumeMirrorsKey) ?? [] }
        set {
            if newValue.isEmpty { UserDefaults.standard.removeObject(forKey: resumeMirrorsKey) }
            else { UserDefaults.standard.set(newValue, forKey: resumeMirrorsKey) }
        }
    }

    /// 查新版本的地址。默认是 GitHub 最新 Release；`defaults write <bundle id> UpdateFeedURL <url>`
    /// 可临时指向别处（端到端测试用本地文件）。换了地址也一样要过签名和公证校验，所以不会因此装上别人的东西。
    static var updateFeedURL: URL {
        if let s = UserDefaults.standard.string(forKey: "UpdateFeedURL"), let u = URL(string: s) { return u }
        return URL(string: "https://api.github.com/repos/wangzan101/Porthole/releases/latest")!
    }
}
