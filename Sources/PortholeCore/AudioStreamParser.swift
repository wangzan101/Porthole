import Foundation

/// scrcpy 音频流协议解析（48kHz / 立体声 / 16-bit LE PCM 或压缩流）。
public enum AudioStreamParser {
    public static let sampleRate: Double = 48_000
    public static let channelCount: UInt32 = 2
    public static let bitsPerSample: UInt32 = 16

    public enum Codec: Equatable, Sendable {
        case raw
        case opus
        case aac
        case flac
        /// 手机端不支持或显式禁用了音频（如 Android 10 及以下）。
        case disabled
        /// 手机端初始化音频失败（如 Android 11 锁屏下无前景音频捕获权限）。
        case error
        case unknown(UInt32)

        public var isPlayableRaw: Bool { self == .raw }
        public var isUnavailableMarker: Bool { self == .disabled || self == .error }
    }

    public static func parseCodecId(_ rawId: UInt32) -> Codec {
        switch rawId {
        case 0x0000_0000: return .disabled
        case 0x0000_0001: return .error
        case 0x0072_6177, 0x7261_7720: return .raw   // "\0raw"（scrcpy 实际发送）/ "raw "
        case 0x6f70_7573: return .opus                // "opus"
        case 0x0061_6163, 0x6161_6320: return .aac   // "\0aac" / "aac "
        case 0x666c_6163: return .flac                // "flac"
        default: return .unknown(rawId)
        }
    }

    /// scrcpy 音视频包共用完全相同的 12 字节帧头结构。
    public static func parsePacketHeader(_ header: [UInt8]) -> VideoStreamParser.FrameHeader? {
        VideoStreamParser.parseFrameHeader(header)
    }

    /// 从 `adb shell cmd media_session volume --stream 3 --get` 解析当前音量与最大音量。
    /// 例如 `[V] volume is 25 in range [0..150]` → `(current: 25, max: 150)`。
    public static func parseVolumeRange(fromMediaSessionOutput output: String) -> (current: Int, max: Int)? {
        for rawLine in output.split(whereSeparator: \.isNewline) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            guard let volRange = line.range(of: "volume is "),
                  let inRange = line.range(of: " in range ["),
                  let dots = line.range(of: "..", range: inRange.upperBound..<line.endIndex),
                  let closeBracket = line[dots.upperBound...].firstIndex(of: "]") else { continue }
            let curStr = line[volRange.upperBound..<inRange.lowerBound].trimmingCharacters(in: .whitespaces)
            let maxStr = line[dots.upperBound..<closeBracket].trimmingCharacters(in: .whitespaces)
            if let cur = Int(curStr), let maxVal = Int(maxStr), maxVal > 0 {
                return (cur, maxVal)
            }
        }
        return nil
    }
}
