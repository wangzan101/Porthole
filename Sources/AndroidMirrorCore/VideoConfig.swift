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

/// 档位预设：流畅（差 WiFi）/ 平衡（一般 WiFi）/ 清晰（好 WiFi 或 USB）。
public enum VideoPreset {
    case fluent
    case balanced
    case sharp

    public var config: VideoConfig {
        switch self {
        case .fluent:   return VideoConfig(codec: "h265", maxSize: "720", bitRate: "4000000", maxFps: "30")
        case .balanced: return VideoConfig(codec: "h265", maxSize: "1440", bitRate: "8000000", maxFps: "45")
        case .sharp:    return VideoConfig(codec: "h265", maxSize: "1920", bitRate: "12000000", maxFps: "60")
        }
    }
}

/// 编码参数持久化（UserDefaults）。默认返回平衡档。
public enum Settings {
    private static let storageKey = "videoConfig"

    public static func load(from defaults: UserDefaults = .standard) -> VideoConfig {
        guard let d = defaults.dictionary(forKey: storageKey),
              let codec = d["codec"] as? String,
              let maxSize = d["maxSize"] as? String,
              let bitRate = d["bitRate"] as? String,
              let maxFps = d["maxFps"] as? String else {
            return VideoPreset.balanced.config
        }
        return VideoConfig(codec: codec, maxSize: maxSize, bitRate: bitRate, maxFps: maxFps)
    }

    public static func save(_ config: VideoConfig, to defaults: UserDefaults = .standard) {
        defaults.set([
            "codec": config.codec,
            "maxSize": config.maxSize,
            "bitRate": config.bitRate,
            "maxFps": config.maxFps,
        ], forKey: storageKey)
    }
}
