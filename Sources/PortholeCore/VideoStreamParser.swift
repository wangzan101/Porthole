import Foundation

/// scrcpy 视频流帧头与 H.264 码流工具。
public enum VideoStreamParser {
    public enum FrameKind: Equatable {
        case session
        case media
    }

    public struct FrameHeader: Equatable {
        public let kind: FrameKind
        public let isConfig: Bool
        public let isKeyframe: Bool
        public let size: Int
        public let width: Int
        public let height: Int
    }

    /// 解析 12 字节帧头。长度非 12 返回 nil。
    public static func parseFrameHeader(_ header: [UInt8]) -> FrameHeader? {
        guard header.count == 12 else { return nil }
        let b0 = header[0]
        if b0 & 0x80 != 0 {
            // session packet：byte4-7 宽，byte8-11 高。
            let width = Int(Binary.readU32be(header, 4))
            let height = Int(Binary.readU32be(header, 8))
            return FrameHeader(kind: .session, isConfig: false, isKeyframe: false, size: 0, width: width, height: height)
        } else {
            // media packet：bit6=config，bit5=keyframe，byte8-11=包长。
            let isConfig = (b0 & 0x40) != 0
            let isKeyframe = (b0 & 0x20) != 0
            let size = Int(Binary.readU32be(header, 8))
            return FrameHeader(kind: .media, isConfig: isConfig, isKeyframe: isKeyframe, size: size, width: 0, height: 0)
        }
    }

    /// 按 Annex-B start code 切分为 NAL 单元（去 start code）。先匹配 4 字节 `00 00 00 01`，再匹配 3 字节 `00 00 01`。
    public static func splitAnnexB(_ data: [UInt8]) -> [[UInt8]] {
        var result: [[UInt8]] = []
        let n = data.count
        var i = 0
        while i < n {
            // 跳过起始 start code。
            if i + 3 < n, data[i] == 0, data[i + 1] == 0, data[i + 2] == 0, data[i + 3] == 1 {
                i += 4
            } else if i + 2 < n, data[i] == 0, data[i + 1] == 0, data[i + 2] == 1 {
                i += 3
            }
            // 找下一个 start code。
            var j = i
            while j < n {
                let is4 = j + 3 < n && data[j] == 0 && data[j + 1] == 0 && data[j + 2] == 0 && data[j + 3] == 1
                let is3 = j + 2 < n && data[j] == 0 && data[j + 1] == 0 && data[j + 2] == 1
                if is4 || is3 { break }
                j += 1
            }
            if j > i {
                result.append(Array(data[i..<j]))
            }
            i = j
        }
        return result
    }

    /// Annex-B → AVCC：每个 start code 换成 4 字节大端长度前缀。
    public static func annexBToAVCC(_ data: [UInt8]) -> Data {
        var out = Data()
        for nal in splitAnnexB(data) {
            let len = UInt32(nal.count)
            out.append(UInt8((len >> 24) & 0xFF))
            out.append(UInt8((len >> 16) & 0xFF))
            out.append(UInt8((len >> 8) & 0xFF))
            out.append(UInt8(len & 0xFF))
            out.append(contentsOf: nal)
        }
        return out
    }

    /// 从 config packet 提取 SPS（type 7）与 PPS（type 8）。
    public static func extractSPSPPS(_ configData: [UInt8]) -> (sps: [UInt8], pps: [UInt8])? {
        var sps: [UInt8]?
        var pps: [UInt8]?
        for nal in splitAnnexB(configData) {
            guard let first = nal.first else { continue }
            switch first & 0x1F {
            case 7: sps = nal
            case 8: pps = nal
            default: break
            }
        }
        guard let s = sps, let p = pps else { return nil }
        return (sps: s, pps: p)
    }

    /// 从 config packet 提取 HEVC 的 VPS（type 32）、SPS（type 33）、PPS（type 34）。
    /// HEVC NAL type 为 6 位，位于 byte0 的 bit6..1：`(byte0 >> 1) & 0x3F`。
    public static func extractVPSSPSPPS(_ configData: [UInt8]) -> (vps: [UInt8], sps: [UInt8], pps: [UInt8])? {
        var vps: [UInt8]?
        var sps: [UInt8]?
        var pps: [UInt8]?
        for nal in splitAnnexB(configData) {
            guard let first = nal.first else { continue }
            switch (first >> 1) & 0x3F {
            case 32: vps = nal
            case 33: sps = nal
            case 34: pps = nal
            default: break
            }
        }
        guard let v = vps, let s = sps, let p = pps else { return nil }
        return (vps: v, sps: s, pps: p)
    }
}
