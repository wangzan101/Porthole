import CoreGraphics

/// 控制台缩略图：把手机画面等比缩进机身框（横屏、竖屏都不拉伸）。
public enum ThumbnailSize {
    public static func fit(width: Int, height: Int, into box: CGSize) -> CGSize {
        guard width > 0, height > 0, box.width > 0, box.height > 0 else { return .zero }
        let scale = min(box.width / CGFloat(width), box.height / CGFloat(height))
        return CGSize(width: CGFloat(width) * scale, height: CGFloat(height) * scale)
    }
}
