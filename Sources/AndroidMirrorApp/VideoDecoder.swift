import Foundation
import VideoToolbox
import CoreMedia
import CoreVideo
import Darwin
import AndroidMirrorCore

/// 视频编码类型。
enum VideoCodec {
    case h264
    case h265
}

/// H.264/H.265 硬解（VideoToolbox），输出 NV12 video-range CVPixelBuffer。
/// `session`/`formatDesc`/尺寸/`codec` 只在喂流线程读写，`onFrame` 在连接建立前一次性赋值，
/// 与已验证 spike 相同的线程模型，故标记 `@unchecked Sendable`。
final class VideoDecoder: @unchecked Sendable {
    var onFrame: ((CVPixelBuffer) -> Void)?

    /// 当前视频编码，由 videoLoop 在建立连接时按 codec id 设置（feed 之前）。
    var codec: VideoCodec = .h264

    /// 视频尺寸，config packet 解析后更新，供坐标换算/宽高比使用。
    private(set) var videoWidth: Int = 0
    private(set) var videoHeight: Int = 0

    private var formatDesc: CMVideoFormatDescription?
    private var session: VTDecompressionSession?

    func feed(_ data: [UInt8], isConfig: Bool) {
        if isConfig {
            createFormat(from: data)
        } else if session != nil {
            // session 未就绪时丢弃 media packet（Review Focus 1：media 先于 config 到达不崩溃）
            decode(data)
        }
    }

    /// 重置解码状态（新连接/新流开始时调用）：作废旧 session 并清空尺寸，避免残留旧 format 误解码。
    func reset() {
        if let old = session {
            VTDecompressionSessionInvalidate(old)
        }
        session = nil
        formatDesc = nil
        videoWidth = 0
        videoHeight = 0
    }

    private func createFormat(from data: [UInt8]) {
        // 每次 config packet 重建 session（Review Focus 4）。先作废旧 session，之后任何失败都保持 session==nil，
        // media 被丢弃而非用旧 format 误解码。
        if let old = session {
            VTDecompressionSessionInvalidate(old)
            session = nil
        }
        var desc: CMVideoFormatDescription?
        let status: OSStatus
        switch codec {
        case .h264:
            guard let (sps, pps) = VideoStreamParser.extractSPSPPS(data) else {
                print("[decoder] 无 SPS/PPS")
                return
            }
            status = sps.withUnsafeBytes { spsRaw in
                pps.withUnsafeBytes { ppsRaw in
                    let pointers: [UnsafePointer<UInt8>] = [
                        spsRaw.baseAddress!.assumingMemoryBound(to: UInt8.self),
                        ppsRaw.baseAddress!.assumingMemoryBound(to: UInt8.self),
                    ]
                    var sizes: [Int] = [sps.count, pps.count]
                    return pointers.withUnsafeBufferPointer { ptrBuf in
                        sizes.withUnsafeMutableBufferPointer { sizeBuf in
                            CMVideoFormatDescriptionCreateFromH264ParameterSets(
                                allocator: nil, parameterSetCount: 2,
                                parameterSetPointers: ptrBuf.baseAddress!,
                                parameterSetSizes: sizeBuf.baseAddress!,
                                nalUnitHeaderLength: 4, formatDescriptionOut: &desc)
                        }
                    }
                }
            }
        case .h265:
            guard let (vps, sps, pps) = VideoStreamParser.extractVPSSPSPPS(data) else {
                print("[decoder] 无 VPS/SPS/PPS")
                return
            }
            status = vps.withUnsafeBytes { vpsRaw in
                sps.withUnsafeBytes { spsRaw in
                    pps.withUnsafeBytes { ppsRaw in
                        let pointers: [UnsafePointer<UInt8>] = [
                            vpsRaw.baseAddress!.assumingMemoryBound(to: UInt8.self),
                            spsRaw.baseAddress!.assumingMemoryBound(to: UInt8.self),
                            ppsRaw.baseAddress!.assumingMemoryBound(to: UInt8.self),
                        ]
                        var sizes: [Int] = [vps.count, sps.count, pps.count]
                        return pointers.withUnsafeBufferPointer { ptrBuf in
                            sizes.withUnsafeMutableBufferPointer { sizeBuf in
                                CMVideoFormatDescriptionCreateFromHEVCParameterSets(
                                    allocator: nil, parameterSetCount: 3,
                                    parameterSetPointers: ptrBuf.baseAddress!,
                                    parameterSetSizes: sizeBuf.baseAddress!,
                                    nalUnitHeaderLength: 4, extensions: nil,
                                    formatDescriptionOut: &desc)
                            }
                        }
                    }
                }
            }
        }
        guard status == noErr, let d = desc else {
            print("[decoder] 创建 format 失败 \(status)")
            return
        }
        formatDesc = d
        videoWidth = Int(d.dimensions.width)
        videoHeight = Int(d.dimensions.height)

        let attrs: [String: Any] = [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange,
            kCVPixelBufferMetalCompatibilityKey as String: true,
        ]
        var s2: VTDecompressionSession?
        let st = VTDecompressionSessionCreate(allocator: nil, formatDescription: d,
            decoderSpecification: nil, imageBufferAttributes: attrs as CFDictionary,
            outputCallback: nil, decompressionSessionOut: &s2)
        guard st == noErr, let sess = s2 else {
            print("[decoder] 创建 session 失败 \(st)")
            return
        }
        // 每次 config packet 重建 session（Review Focus 4：断线重连后覆盖旧 session）
        session = sess
        print("[decoder] 就绪 \(videoWidth)x\(videoHeight)")
    }

    private func decode(_ data: [UInt8]) {
        guard let session = session, let formatDesc = formatDesc else { return }
        let avcc = VideoStreamParser.annexBToAVCC(data)
        // 拷贝到 block buffer 自有的 malloc 内存（kCFAllocatorDefault 负责 free），
        // 避免异步解码期间 avcc 的临时 backing store 被释放（use-after-free）。
        let len = avcc.count
        guard let ptr = malloc(len) else { return }
        avcc.copyBytes(to: ptr.assumingMemoryBound(to: UInt8.self), count: len)
        var blockBuffer: CMBlockBuffer?
        let st = CMBlockBufferCreateWithMemoryBlock(allocator: nil,
            memoryBlock: ptr,
            blockLength: len, blockAllocator: kCFAllocatorDefault,
            customBlockSource: nil, offsetToData: 0, dataLength: len,
            flags: 0, blockBufferOut: &blockBuffer)
        guard st == noErr, let bb = blockBuffer else { free(ptr); return }
        var sb: CMSampleBuffer?
        let st2 = CMSampleBufferCreateReady(allocator: nil, dataBuffer: bb,
            formatDescription: formatDesc, sampleCount: 1, sampleTimingEntryCount: 0,
            sampleTimingArray: nil, sampleSizeEntryCount: 0, sampleSizeArray: nil,
            sampleBufferOut: &sb)
        guard st2 == noErr, let sample = sb else { return }
        var flags = VTDecodeInfoFlags()
        VTDecompressionSessionDecodeFrame(session, sampleBuffer: sample,
            flags: [._EnableAsynchronousDecompression],
            infoFlagsOut: &flags,
            outputHandler: { [weak self] status, _, imageBuffer, _, _ in
                guard status == noErr, let pb = imageBuffer else { return }
                self?.onFrame?(pb)
            })
    }
}
