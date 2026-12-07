import CoreImage
import CoreVideo
import PortholeCore

/// 把解码帧缩成控制台用的小图（后台线程调用）。
enum ThumbnailMaker {
    /// CIContext 线程安全，全局共用一个，避免每次重建。
    private static let context = CIContext(options: [.cacheIntermediates: false])

    static func make(_ pixelBuffer: CVPixelBuffer, maxHeight: CGFloat) -> CGImage? {
        var image = CIImage(cvPixelBuffer: pixelBuffer)
        // 和镜像窗口一样裁掉四边各 edgeInset 像素的黑边。
        let inset = CGFloat(CoordinateMapper.edgeInset)
        image = image.cropped(to: image.extent.insetBy(dx: inset, dy: inset))
        let src = image.extent
        let target = ThumbnailSize.fit(width: Int(src.width), height: Int(src.height),
                                       into: CGSize(width: maxHeight, height: maxHeight))
        guard target.width > 0 else { return nil }
        let scale = target.height / src.height
        image = image
            .transformed(by: CGAffineTransform(translationX: -src.minX, y: -src.minY))
            .transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        return context.createCGImage(image, from: CGRect(origin: .zero, size: target))
    }
}

/// 把解码帧交给后台线程：解码出来后不再改动，只读传递是安全的。
struct UncheckedFrame: @unchecked Sendable {
    let buffer: CVPixelBuffer
    init(_ buffer: CVPixelBuffer) { self.buffer = buffer }
}
