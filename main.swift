import Foundation
import AppKit
import Metal
import MetalKit
import VideoToolbox
import CoreMedia
import CoreVideo
import Darwin

// ============ 配置 ============
let SERIAL = "324662532614"
let ADB = "/opt/homebrew/bin/adb"
let SERVER_PATH = "/opt/homebrew/Cellar/scrcpy/5.0.1/share/scrcpy/scrcpy-server"
let PORT: UInt16 = 27183
let SCRCPY_VERSION = "5.0.1"

// ============ 共享状态 ============
final class AppState {
    static let shared = AppState()
    var controlFd: Int32 = -1
    var videoWidth: Int = 0
    var videoHeight: Int = 0
    let lock = NSLock()
    func send(_ bytes: [UInt8]) {
        lock.lock()
        let fd = controlFd
        lock.unlock()
        guard fd >= 0 else { return }
        bytes.withUnsafeBytes { raw in
            _ = Darwin.send(fd, raw.baseAddress, raw.count, 0)
        }
    }
}

// ============ 大端工具 ============
func readU16be(_ b: [UInt8], _ off: Int) -> UInt16 {
    return (UInt16(b[off]) << 8) | UInt16(b[off + 1])
}
func readU32be(_ b: [UInt8], _ off: Int) -> UInt32 {
    return (UInt32(b[off]) << 24) | (UInt32(b[off + 1]) << 16) | (UInt32(b[off + 2]) << 8) | UInt32(b[off + 3])
}
func writeU16be(_ buf: inout [UInt8], _ off: Int, _ v: UInt16) {
    buf[off] = UInt8((v >> 8) & 0xFF); buf[off + 1] = UInt8(v & 0xFF)
}
func writeU32be(_ buf: inout [UInt8], _ off: Int, _ v: UInt32) {
    buf[off] = UInt8((v >> 24) & 0xFF); buf[off+1] = UInt8((v >> 16) & 0xFF)
    buf[off+2] = UInt8((v >> 8) & 0xFF); buf[off+3] = UInt8(v & 0xFF)
}
func writeU64be(_ buf: inout [UInt8], _ off: Int, _ v: UInt64) {
    writeU32be(&buf, off, UInt32(v >> 32)); writeU32be(&buf, off + 4, UInt32(v & 0xFFFFFFFF))
}

// ============ adb ============
@discardableResult
func runAdb(_ args: [String], wait: Bool = true) -> (Int32, String) {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: ADB)
    p.arguments = args
    let pipe = Pipe()
    p.standardOutput = pipe
    p.standardError = pipe
    try? p.run()
    if wait {
        p.waitUntilExit()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        return (p.terminationStatus, String(data: data, encoding: .utf8) ?? "")
    }
    return (0, "")
}

// ============ socket ============
func readAll(_ fd: Int32, _ buf: UnsafeMutableRawPointer, _ len: Int) -> Bool {
    var received = 0
    while received < len {
        let n = Darwin.recv(fd, buf.advanced(by: received), len - received, 0)
        if n <= 0 { return false }
        received += n
    }
    return true
}
func readU32(_ fd: Int32) -> UInt32? {
    var b = [UInt8](repeating: 0, count: 4)
    guard readAll(fd, &b, 4) else { return nil }
    return readU32be(b, 0)
}

// ============ 视频解码器 ============
final class VideoDecoder {
    var formatDesc: CMVideoFormatDescription?
    var session: VTDecompressionSession?
    var onFrame: ((CVPixelBuffer) -> Void)?

    func feed(_ data: [UInt8], isConfig: Bool) {
        if isConfig {
            createFormat(from: data)
        } else if session != nil {
            decode(data)
        }
    }

    private func createFormat(from data: [UInt8]) {
        let nals = splitAnnexB(data)
        var sps: [UInt8]?
        var pps: [UInt8]?
        for nal in nals {
            guard !nal.isEmpty else { continue }
            let type = nal[0] & 0x1F
            if type == 7 { sps = nal }
            else if type == 8 { pps = nal }
        }
        guard let s = sps, let p = pps else { print("[decoder] 无 SPS/PPS"); return }
        var desc: CMVideoFormatDescription?
        let status = s.withUnsafeBytes { spsRaw in
            p.withUnsafeBytes { ppsRaw in
                let pointers: [UnsafePointer<UInt8>] = [
                    spsRaw.baseAddress!.assumingMemoryBound(to: UInt8.self),
                    ppsRaw.baseAddress!.assumingMemoryBound(to: UInt8.self),
                ]
                var sizes: [Int] = [s.count, p.count]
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
        guard status == noErr, let d = desc else { print("[decoder] 创建 format 失败 \(status)"); return }
        formatDesc = d
        AppState.shared.videoWidth = Int(d.dimensions.width)
        AppState.shared.videoHeight = Int(d.dimensions.height)
        let attrs: [String: Any] = [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange,
            kCVPixelBufferMetalCompatibilityKey as String: true,
        ]
        var s2: VTDecompressionSession?
        let st = VTDecompressionSessionCreate(allocator: nil, formatDescription: d,
            decoderSpecification: nil, imageBufferAttributes: attrs as CFDictionary,
            outputCallback: nil, decompressionSessionOut: &s2)
        guard st == noErr, let sess = s2 else { print("[decoder] 创建 session 失败 \(st)"); return }
        session = sess
        print("[decoder] 就绪 \(AppState.shared.videoWidth)x\(AppState.shared.videoHeight)")
    }

    private func decode(_ data: [UInt8]) {
        guard let session = session, let formatDesc = formatDesc else { return }
        let avcc = annexBToAVCC(data)
        var blockBuffer: CMBlockBuffer?
        let st = avcc.withUnsafeBytes { raw -> OSStatus in
            CMBlockBufferCreateWithMemoryBlock(allocator: nil,
                memoryBlock: UnsafeMutableRawPointer(mutating: raw.baseAddress!),
                blockLength: avcc.count, blockAllocator: kCFAllocatorNull,
                customBlockSource: nil, offsetToData: 0, dataLength: avcc.count,
                flags: 0, blockBufferOut: &blockBuffer)
        }
        guard st == noErr, let bb = blockBuffer else { return }
        var sb: CMSampleBuffer?
        let st2 = CMSampleBufferCreateReady(allocator: nil, dataBuffer: bb,
            formatDescription: formatDesc, sampleCount: 1, sampleTimingEntryCount: 0,
            sampleTimingArray: nil, sampleSizeEntryCount: 0, sampleSizeArray: nil,
            sampleBufferOut: &sb)
        guard st2 == noErr, let sample = sb else { return }
        var flags = VTDecodeInfoFlags()
        VTDecompressionSessionDecodeFrame(session, sampleBuffer: sample,
            flags: [._EnableAsynchronousDecompression, ._EnableTemporalProcessing],
            infoFlagsOut: &flags,
            outputHandler: { [weak self] status, _, imageBuffer, _, _ in
                guard status == noErr, let pb = imageBuffer else { return }
                self?.onFrame?(pb)
            })
    }

    private func splitAnnexB(_ data: [UInt8]) -> [[UInt8]] {
        var nals: [[UInt8]] = []
        let n = data.count
        var i = 0
        while i < n {
            var scLen = 0
            if i + 4 <= n, data[i] == 0, data[i+1] == 0, data[i+2] == 0, data[i+3] == 1 { scLen = 4 }
            else if i + 3 <= n, data[i] == 0, data[i+1] == 0, data[i+2] == 1 { scLen = 3 }
            else { i += 1; continue }
            let start = i + scLen
            var j = start
            var end = n
            while j < n {
                if j + 4 <= n, data[j] == 0, data[j+1] == 0, data[j+2] == 0, data[j+3] == 1 { end = j; break }
                if j + 3 <= n, data[j] == 0, data[j+1] == 0, data[j+2] == 1 { end = j; break }
                j += 1
            }
            if end > start { nals.append(Array(data[start..<end])) }
            i = end
        }
        return nals
    }

    private func annexBToAVCC(_ data: [UInt8]) -> Data {
        let nals = splitAnnexB(data)
        var out = Data()
        for nal in nals {
            var len = UInt32(nal.count).bigEndian
            withUnsafeBytes(of: &len) { out.append(contentsOf: $0) }
            out.append(contentsOf: nal)
        }
        return out
    }
}

// ============ Metal 渲染器 ============
final class MetalRenderer: NSObject, MTKViewDelegate {
    let device: MTLDevice
    let textureCache: CVMetalTextureCache
    var pipeline: MTLRenderPipelineState!
    var latestPixelBuffer: CVPixelBuffer?
    let lock = NSLock()

    init?(view: MTKView) {
        guard let d = MTLCreateSystemDefaultDevice() else { return nil }
        device = d
        var cache: CVMetalTextureCache?
        CVMetalTextureCacheCreate(nil, nil, d, nil, &cache)
        guard let c = cache else { return nil }
        textureCache = c
        super.init()
        view.device = d
        view.delegate = self
        view.framebufferOnly = false
        view.colorPixelFormat = .bgra8Unorm
        view.preferredFramesPerSecond = 120
        buildPipeline()
    }

    private func buildPipeline() {
        let shader = """
        #include <metal_stdlib>
        using namespace metal;
        struct VertexOut {
            float4 position [[position]];
            float2 texCoord;
        };
        vertex VertexOut vertexShader(uint vid [[vertex_id]]) {
            float2 pos[3] = { float2(-1,-1), float2(3,-1), float2(-1,3) };
            float2 uv[3] = { float2(0,1), float2(2,1), float2(0,-1) };
            VertexOut out;
            out.position = float4(pos[vid], 0, 1);
            out.texCoord = uv[vid];
            return out;
        }
        fragment float4 fragmentShader(VertexOut in [[stage_in]],
            texture2d<float> texY [[texture(0)]],
            texture2d<float> texUV [[texture(1)]]) {
            constexpr sampler s(coord::normalized, address::clamp_to_edge, filter::linear);
            float y = texY.sample(s, in.texCoord).r;
            float2 uv = texUV.sample(s, in.texCoord).rg;
            float c = y - 16.0/255.0;
            float d = uv.x - 0.5;
            float e = uv.y - 0.5;
            float r = clamp(1.164*c + 1.596*e, 0.0, 1.0);
            float g = clamp(1.164*c - 0.392*d - 0.813*e, 0.0, 1.0);
            float b = clamp(1.164*c + 2.017*d, 0.0, 1.0);
            return float4(r, g, b, 1.0);
        }
        """
        let lib = try! device.makeLibrary(source: shader, options: nil)
        let vs = lib.makeFunction(name: "vertexShader")!
        let fs = lib.makeFunction(name: "fragmentShader")!
        let desc = MTLRenderPipelineDescriptor()
        desc.vertexFunction = vs
        desc.fragmentFunction = fs
        desc.colorAttachments[0].pixelFormat = .bgra8Unorm
        pipeline = try! device.makeRenderPipelineState(descriptor: desc)
    }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

    func draw(in view: MTKView) {
        guard let drawable = view.currentDrawable,
              let rpd = view.currentRenderPassDescriptor,
              let cmdBuf = device.makeCommandQueue()?.makeCommandBuffer(),
              let encoder = cmdBuf.makeRenderCommandEncoder(descriptor: rpd) else { return }
        lock.lock()
        let pb = latestPixelBuffer
        lock.unlock()
        if let pb = pb,
           let yTex = makeTexture(from: pb, plane: 0, format: .r8Unorm),
           let uvTex = makeTexture(from: pb, plane: 1, format: .rg8Unorm) {
            encoder.setRenderPipelineState(pipeline)
            encoder.setFragmentTexture(yTex, index: 0)
            encoder.setFragmentTexture(uvTex, index: 1)
            encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        }
        encoder.endEncoding()
        cmdBuf.present(drawable)
        cmdBuf.commit()
    }

    private func makeTexture(from pixelBuffer: CVPixelBuffer, plane: Int, format: MTLPixelFormat) -> MTLTexture? {
        let width = CVPixelBufferGetWidthOfPlane(pixelBuffer, plane)
        let height = CVPixelBufferGetHeightOfPlane(pixelBuffer, plane)
        var cvTex: CVMetalTexture?
        let status = CVMetalTextureCacheCreateTextureFromImage(
            nil, textureCache, pixelBuffer, nil, format, width, height, plane, &cvTex)
        guard status == kCVReturnSuccess, let t = cvTex else { return nil }
        return CVMetalTextureGetTexture(t)
    }
}

// ============ 控制消息 ============
let AMOTION_DOWN: UInt8 = 0
let AMOTION_UP: UInt8 = 1
let AMOTION_MOVE: UInt8 = 2
let BTN_PRIMARY: UInt32 = 1

func touchMessage(action: UInt8, x: UInt32, y: UInt32, w: UInt16, h: UInt16,
                  actionButton: UInt32, buttons: UInt32) -> [UInt8] {
    var buf = [UInt8](repeating: 0, count: 32)
    buf[0] = 2
    buf[1] = action
    writeU64be(&buf, 2, UInt64.max)
    writeU32be(&buf, 10, x)
    writeU32be(&buf, 14, y)
    writeU16be(&buf, 18, w)
    writeU16be(&buf, 20, h)
    writeU16be(&buf, 22, 0xFFFF)
    writeU32be(&buf, 24, actionButton)
    writeU32be(&buf, 28, buttons)
    return buf
}

func writeI16fp(_ buf: inout [UInt8], _ off: Int, _ f: Float) {
    let c = max(-1.0, min(1.0, f))
    let v = Int16(c * 32767.0)
    writeU16be(&buf, off, UInt16(bitPattern: v))
}

func scrollMessage(x: UInt32, y: UInt32, w: UInt16, h: UInt16,
                   vscroll: Float, hscroll: Float) -> [UInt8] {
    var buf = [UInt8](repeating: 0, count: 21)
    buf[0] = 3  // INJECT_SCROLL_EVENT
    writeU32be(&buf, 1, x)
    writeU32be(&buf, 5, y)
    writeU16be(&buf, 9, w)
    writeU16be(&buf, 11, h)
    writeI16fp(&buf, 13, hscroll)
    writeI16fp(&buf, 15, vscroll)
    writeU32be(&buf, 17, 0)
    return buf
}

// ============ 鼠标视图 ============
final class MirrorView: MTKView {
    var onTouch: ((UInt8, CGPoint) -> Void)?
    var onScroll: ((CGPoint, Float, Float) -> Void)?

    override func mouseDown(with event: NSEvent) { onTouch?(AMOTION_DOWN, convert(event.locationInWindow, from: nil)) }
    override func mouseDragged(with event: NSEvent) { onTouch?(AMOTION_MOVE, convert(event.locationInWindow, from: nil)) }
    override func mouseUp(with event: NSEvent) { onTouch?(AMOTION_UP, convert(event.locationInWindow, from: nil)) }

    override func scrollWheel(with event: NSEvent) {
        var dy = Double(event.scrollingDeltaY)
        var dx = Double(event.scrollingDeltaX)
        if !event.hasPreciseScrollingDeltas {
            dy *= 8; dx *= 8
        }
        // 滚动增益：默认缩小 3 倍，后续做成用户可调设置项
        let v = Float(max(-16.0, min(16.0, dy))) / 48.0
        let h = Float(max(-16.0, min(16.0, dx))) / 48.0
        let point = convert(event.locationInWindow, from: nil)
        onScroll?(point, v, h)
    }
}

// ============ App 主流程 ============
final class AppDelegate: NSObject, NSApplicationDelegate {
    var window: NSWindow!
    var view: MirrorView!
    let decoder = VideoDecoder()
    var renderer: MetalRenderer!
    var firstFrameLogged = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        let initial = NSRect(x: 0, y: 0, width: 420, height: 900)
        view = MirrorView(frame: initial)
        renderer = MetalRenderer(view: view)

        decoder.onFrame = { [weak self] pb in
            guard let self = self else { return }
            if !self.firstFrameLogged {
                self.firstFrameLogged = true
                let w = CVPixelBufferGetWidth(pb)
                let h = CVPixelBufferGetHeight(pb)
                let fmt = CVPixelBufferGetPixelFormatType(pb)
                print("[frame] 第一帧: \(w)x\(h) format=0x\(String(format: "%08x", fmt))")
                // 让窗口锁定视频宽高比
                DispatchQueue.main.async {
                    let vw = CGFloat(AppState.shared.videoWidth)
                    let vh = CGFloat(AppState.shared.videoHeight)
                    guard vw > 0, vh > 0 else { return }
                    self.window.contentAspectRatio = NSSize(width: vw, height: vh)
                    let curW = self.view.bounds.width
                    let targetH = curW * vh / vw
                    var frame = self.window.frame
                    let chrome = frame.height - self.view.frame.height
                    frame.size.height = targetH + chrome
                    self.window.setFrame(frame, display: true)
                }
            }
            self.renderer.lock.lock()
            self.renderer.latestPixelBuffer = pb
            self.renderer.lock.unlock()
        }

        view.onTouch = { [weak self] action, point in
            self?.handleTouch(action: action, point: point)
        }

        view.onScroll = { [weak self] point, v, h in
            self?.handleScroll(point: point, vscroll: v, hscroll: h)
        }

        window = NSWindow(contentRect: initial,
            styleMask: [.titled, .closable, .resizable, .miniaturizable],
            backing: .buffered, defer: false)
        window.title = "scrcpy native spike — 红魔 8 Pro"
        window.contentView = view
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)

        DispatchQueue.global().async { self.startConnection() }
    }

    func handleTouch(action: UInt8, point: CGPoint) {
        let vw = Double(AppState.shared.videoWidth)
        let vh = Double(AppState.shared.videoHeight)
        guard vw > 0, vh > 0, view.bounds.width > 0, view.bounds.height > 0 else { return }
        let nx = Double(point.x) / Double(view.bounds.width)
        let ny = 1.0 - Double(point.y) / Double(view.bounds.height)  // 翻转 Y
        let x = UInt32(max(0, min(vw - 1, nx * vw)))
        let y = UInt32(max(0, min(vh - 1, ny * vh)))
        let w = UInt16(vw), h = UInt16(vh)
        let actionButton: UInt32 = action == AMOTION_MOVE ? 0 : BTN_PRIMARY
        let buttons: UInt32 = action == AMOTION_UP ? 0 : BTN_PRIMARY
        let msg = touchMessage(action: action, x: x, y: y, w: w, h: h,
                               actionButton: actionButton, buttons: buttons)
        AppState.shared.send(msg)
    }

    func handleScroll(point: CGPoint, vscroll: Float, hscroll: Float) {
        let vw = Double(AppState.shared.videoWidth)
        let vh = Double(AppState.shared.videoHeight)
        guard vw > 0, vh > 0, view.bounds.width > 0, view.bounds.height > 0 else { return }
        let nx = Double(point.x) / Double(view.bounds.width)
        let ny = 1.0 - Double(point.y) / Double(view.bounds.height)
        let x = UInt32(max(0, min(vw - 1, nx * vw)))
        let y = UInt32(max(0, min(vh - 1, ny * vh)))
        let w = UInt16(vw), h = UInt16(vh)
        let msg = scrollMessage(x: x, y: y, w: w, h: h, vscroll: vscroll, hscroll: hscroll)
        AppState.shared.send(msg)
    }

    func startConnection() {
        while true {
            let connected = connectAndRun()
            if !connected {
                print("[reconnect] 连接失败，2 秒后重试")
                Thread.sleep(forTimeInterval: 2)
            } else {
                print("[reconnect] 连接断开，1 秒后自动重连")
                cleanupDevice()
                Thread.sleep(forTimeInterval: 1)
            }
        }
    }

    func connectAndRun() -> Bool {
        let scid = String(format: "%08x", UInt32.random(in: 0..<0x80000000))

        // 1. push server
        let (ps, _) = runAdb(["-s", SERIAL, "push", SERVER_PATH, "/data/local/tmp/scrcpy-server.jar"])
        guard ps == 0 else { print("[adb] push 失败"); return false }
        print("[adb] push 成功")

        // 2. reverse
        let (rs, _) = runAdb(["-s", SERIAL, "reverse", "localabstract:scrcpy_\(scid)", "tcp:\(PORT)"])
        guard rs == 0 else { print("[adb] reverse 失败"); return false }

        // 3. 本地监听
        let listenFd = Darwin.socket(AF_INET, SOCK_STREAM, 0)
        var addr = sockaddr_in()
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = PORT.bigEndian
        addr.sin_addr.s_addr = INADDR_ANY
        var reuse: Int32 = 1
        Darwin.setsockopt(listenFd, SOL_SOCKET, SO_REUSEADDR, &reuse, socklen_t(MemoryLayout<Int32>.size))
        let bindRet = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { Darwin.bind(listenFd, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) }
        }
        guard bindRet == 0, Darwin.listen(listenFd, 2) == 0 else { print("[socket] bind/listen 失败"); Darwin.close(listenFd); return false }
        print("[socket] 监听 \(PORT)")

        // 4. 启动 server（非阻塞），stay_awake 保持屏幕常亮
        let spawn = Process()
        spawn.executableURL = URL(fileURLWithPath: ADB)
        spawn.arguments = ["-s", SERIAL, "shell",
            "CLASSPATH=/data/local/tmp/scrcpy-server.jar app_process / com.genymobile.scrcpy.Server \(SCRCPY_VERSION) scid=\(scid) log_level=info audio=false stay_awake=true"]
        spawn.standardOutput = FileHandle.nullDevice
        spawn.standardError = FileHandle.nullDevice
        try? spawn.run()
        print("[adb] server 已启动")

        // 5. accept video + control
        let videoFd = Darwin.accept(listenFd, nil, nil)
        guard videoFd >= 0 else { print("[socket] accept video 失败"); Darwin.close(listenFd); return false }
        let controlFd = Darwin.accept(listenFd, nil, nil)
        Darwin.close(listenFd)
        guard controlFd >= 0 else { print("[socket] accept control 失败"); Darwin.close(videoFd); return false }
        print("[socket] accept video=\(videoFd) control=\(controlFd)")
        AppState.shared.lock.lock()
        AppState.shared.controlFd = controlFd
        AppState.shared.lock.unlock()

        // 6. 视频循环（阻塞直到断连）
        videoLoop(fd: videoFd)
        Darwin.close(videoFd)
        return true
    }

    func cleanupDevice() {
        AppState.shared.lock.lock()
        let fd = AppState.shared.controlFd
        AppState.shared.controlFd = -1
        AppState.shared.lock.unlock()
        if fd >= 0 { Darwin.close(fd) }
        runAdb(["-s", SERIAL, "reverse", "--remove-all"])
        _ = runAdb(["-s", SERIAL, "shell", "pkill", "-f", "scrcpy-server"])
    }

    func videoLoop(fd: Int32) {
        // 读 64 字节 device name
        var nameBuf = [UInt8](repeating: 0, count: 64)
        guard readAll(fd, &nameBuf, 64) else { print("[video] 读设备名失败"); return }
        let name = String(bytes: nameBuf.prefix { $0 != 0 }, encoding: .utf8) ?? "?"
        print("[video] 设备名: \(name)")

        // codec id
        guard let codec = readU32(fd) else { print("[video] 读 codec 失败"); return }
        print("[video] codec: \(String(format: "%08x", codec))")

        // 循环读 frame header
        var header = [UInt8](repeating: 0, count: 12)
        var frameCount = 0
        while readAll(fd, &header, 12) {
            let first = header[0]
            if first & 0x80 != 0 {
                // session packet
                let w = readU32be(header, 4), h = readU32be(header, 8)
                print("[video] session \(w)x\(h)")
                continue
            }
            let isConfig = (first & 0x40) != 0
            let size = Int(readU32be(header, 8))
            guard size > 0, size < 4_000_000 else { break }
            var payload = [UInt8](repeating: 0, count: size)
            guard readAll(fd, &payload, size) else { break }
            decoder.feed(payload, isConfig: isConfig)
            frameCount += 1
            if frameCount % 60 == 0 { print("[video] 已解码 \(frameCount) 帧") }
        }
        print("[video] 流结束, 共 \(frameCount) 帧")
    }
}

// ============ 入口 ============
let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.regular)
setbuf(stdout, nil)
signal(SIGPIPE, SIG_IGN)
app.run()
