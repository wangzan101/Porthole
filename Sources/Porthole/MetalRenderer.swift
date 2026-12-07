import Metal
import MetalKit
import CoreVideo
import PortholeCore

/// NV12（video-range）Metal 渲染：Y(r8Unorm) + UV(rg8Unorm) 两平面，BT.601 YUV→RGB。
/// 四边各裁掉 `CoordinateMapper.edgeInset` 像素，去掉 server 缩放取整留下的黑边。
/// 跨线程约定：`setFrame` 在解码线程调用（帧用锁保护），`view` 只在主线程碰，所以标成 @unchecked Sendable。
final class MetalRenderer: NSObject, MTKViewDelegate, @unchecked Sendable {
    let device: MTLDevice
    let textureCache: CVMetalTextureCache
    let commandQueue: MTLCommandQueue
    var pipeline: MTLRenderPipelineState!

    private var latestPixelBuffer: CVPixelBuffer?
    private let lock = NSLock()
    /// 只在主线程读写，用来在新帧到达时请求重画。
    private weak var view: MTKView?

    @MainActor
    init?(view: MTKView) {
        guard let d = MTLCreateSystemDefaultDevice() else { return nil }
        device = d
        var cache: CVMetalTextureCache?
        CVMetalTextureCacheCreate(nil, nil, d, nil, &cache)
        guard let c = cache else { return nil }
        textureCache = c
        guard let queue = d.makeCommandQueue() else { return nil }
        commandQueue = queue
        super.init()
        view.device = d
        view.delegate = self
        view.framebufferOnly = false
        view.colorPixelFormat = .bgra8Unorm
        // 按需重画：只在新帧到达（setFrame）或窗口尺寸变化时画，画面静止时不空转。
        // 之前按屏幕刷新率连续画（最高 120 次/秒），哪怕画面不动也一直重画同一帧，白白耗电。
        view.isPaused = true
        view.enableSetNeedsDisplay = true
        self.view = view
        buildPipeline()
    }

    /// 线程安全地存入最新解码帧，并请求重画（多帧赶在同一次刷新前到达时只画最新的一帧）。
    func setFrame(_ pb: CVPixelBuffer) {
        lock.lock()
        latestPixelBuffer = pb
        lock.unlock()
        DispatchQueue.main.async { [weak self] in
            MainActor.assumeIsolated { self?.view?.needsDisplay = true }
        }
    }

    /// 最新解码帧（任意线程），控制台缩略图用。
    func latestFrame() -> CVPixelBuffer? {
        lock.lock()
        defer { lock.unlock() }
        return latestPixelBuffer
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
            texture2d<float> texUV [[texture(1)]],
            constant float2 &inset [[buffer(0)]]) {
            constexpr sampler s(coord::normalized, address::clamp_to_edge, filter::linear);
            float2 tc = inset + in.texCoord * (1.0 - 2.0 * inset);
            float y = texY.sample(s, tc).r;
            float2 uv = texUV.sample(s, tc).rg;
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

    /// 尺寸变了要重画：画面静止时手机不再发新帧，不主动请求的话窗口会一直停在旧尺寸的内容上。
    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {
        view.needsDisplay = true
    }

    func draw(in view: MTKView) {
        guard let drawable = view.currentDrawable,
              let rpd = view.currentRenderPassDescriptor,
              let cmdBuf = commandQueue.makeCommandBuffer(),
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
            let e = Float(CoordinateMapper.edgeInset)
            var inset = SIMD2<Float>(e / Float(yTex.width), e / Float(yTex.height))
            encoder.setFragmentBytes(&inset, length: MemoryLayout<SIMD2<Float>>.stride, index: 0)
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
