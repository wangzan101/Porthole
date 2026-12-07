import Foundation

/// 视频编码参数（可配置）。字段用 String 直接拼进 scrcpy server 启动参数。
public struct VideoConfig: Equatable {
    public let codec: String    // h264 / h265
    public let maxSize: String  // 编码分辨率长边（像素）
    public let bitRate: String  // 码率（bps）
    public let maxFps: String   // 最大帧率

    public init(codec: String, maxSize: String, bitRate: String, maxFps: String) {
        self.codec = codec
        self.maxSize = maxSize
        self.bitRate = bitRate
        self.maxFps = maxFps
    }
}

/// 给某台手机设定画质时该做什么。
public enum DeviceOverrideChange: Equatable {
    case none              // 和它已有的单独设置一样
    case saveOnly          // 存成单独设置，但实际画质没变（比如固定成和默认一样的档），不用重连
    case saveAndReconnect  // 实际画质变了

    /// - Parameters:
    ///   - current: 这台手机已有的单独设置；nil 表示在跟随默认。
    public static func set(_ config: VideoConfig, current: VideoConfig?, default defaultConfig: VideoConfig) -> DeviceOverrideChange {
        if config == current { return .none }
        return config == (current ?? defaultConfig) ? .saveOnly : .saveAndReconnect
    }
}

/// 档位预设：流畅（差 WiFi）/ 平衡（一般 WiFi）/ 清晰（好 WiFi 或 USB）。
public enum VideoPreset: String, CaseIterable, Sendable, Identifiable {
    case fluent
    case balanced
    case sharp

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .fluent: return "流畅"
        case .balanced: return "平衡"
        case .sharp: return "清晰"
        }
    }

    /// 给用户看的参数摘要。
    public var summary: String {
        switch self {
        case .fluent: return "720p · 30 帧 · 适合较差的 WiFi"
        case .balanced: return "1440p · 45 帧 · 适合一般 WiFi"
        case .sharp: return "1920p · 60 帧 · 适合 USB 或好的 WiFi"
        }
    }

    /// 参数文案（不带适用场景），控制台小标签用，如「1440p · 45 帧」。
    public var specs: String {
        let c = config
        return "\(c.maxSize)p · \(c.maxFps) 帧"
    }

    /// 找出与配置分辨率/码率/帧率一致的档位（忽略编码），找不到默认平衡。
    public static func matching(_ config: VideoConfig) -> VideoPreset {
        allCases.first {
            let c = $0.config
            return c.maxSize == config.maxSize && c.bitRate == config.bitRate && c.maxFps == config.maxFps
        } ?? .balanced
    }

    /// 本档位参数 + 指定编码。
    public func config(codec: String) -> VideoConfig {
        let c = config
        return VideoConfig(codec: codec, maxSize: c.maxSize, bitRate: c.bitRate, maxFps: c.maxFps)
    }

    public var config: VideoConfig {
        switch self {
        case .fluent:   return VideoConfig(codec: "h265", maxSize: "720", bitRate: "4000000", maxFps: "30")
        case .balanced: return VideoConfig(codec: "h265", maxSize: "1440", bitRate: "8000000", maxFps: "45")
        case .sharp:    return VideoConfig(codec: "h265", maxSize: "1920", bitRate: "12000000", maxFps: "60")
        }
    }
}

/// 编码参数持久化（UserDefaults）。
/// - 默认设置：没单独设置过的手机都用它；从未保存过时为平衡档。
/// - 按手机的设置：key 为手机的 `ro.serialno`（USB serial 即是），WiFi 连接也用同一个 key，
///   所以同一台手机无论怎么连都记住同一份设置。
public enum Settings {
    private static let storageKey = "videoConfig"
    private static let deviceStorageKey = "deviceVideoConfigs"

    // MARK: 默认设置

    public static func load(from defaults: UserDefaults = .standard) -> VideoConfig {
        decode(defaults.dictionary(forKey: storageKey)) ?? VideoPreset.balanced.config
    }

    public static func save(_ config: VideoConfig, to defaults: UserDefaults = .standard) {
        defaults.set(encode(config), forKey: storageKey)
    }

    // MARK: 按手机

    /// 所有单独设置过的手机：key → 设置。
    public static func loadDeviceOverrides(from defaults: UserDefaults = .standard) -> [String: VideoConfig] {
        let all = defaults.dictionary(forKey: deviceStorageKey) ?? [:]
        return all.compactMapValues { decode($0 as? [String: Any]) }
    }

    /// 某台手机实际使用的设置：单独设置过用它自己的，否则用默认设置。
    public static func load(device key: String, from defaults: UserDefaults = .standard) -> VideoConfig {
        loadDeviceOverrides(from: defaults)[key] ?? load(from: defaults)
    }

    /// 记住某台手机的设置。
    public static func save(_ config: VideoConfig, device key: String, to defaults: UserDefaults = .standard) {
        var all = defaults.dictionary(forKey: deviceStorageKey) ?? [:]
        all[key] = encode(config)
        defaults.set(all, forKey: deviceStorageKey)
    }

    /// 删除某台手机的单独设置，之后它跟随默认设置。
    public static func removeDeviceOverride(_ key: String, from defaults: UserDefaults = .standard) {
        var all = defaults.dictionary(forKey: deviceStorageKey) ?? [:]
        guard all.removeValue(forKey: key) != nil else { return }
        defaults.set(all, forKey: deviceStorageKey)
    }

    // MARK: 编解码

    private static func encode(_ config: VideoConfig) -> [String: String] {
        [
            "codec": config.codec,
            "maxSize": config.maxSize,
            "bitRate": config.bitRate,
            "maxFps": config.maxFps,
        ]
    }

    private static func decode(_ d: [String: Any]?) -> VideoConfig? {
        guard let d,
              let codec = d["codec"] as? String,
              let maxSize = d["maxSize"] as? String,
              let bitRate = d["bitRate"] as? String,
              let maxFps = d["maxFps"] as? String else { return nil }
        return VideoConfig(codec: codec, maxSize: maxSize, bitRate: bitRate, maxFps: maxFps)
    }
}
