import Foundation

/// 视图坐标 ↔ 设备坐标换算，及滚动增益。
public enum CoordinateMapper {
    /// 画面四边各裁掉的视频像素数。scrcpy-server 把屏幕缩到偶数尺寸时，内容会比视频帧小不到 2 像素，
    /// 空出来的部分在上下（或左右）补黑边，各不超过 1 像素（例：1224×2700 → 326×720，最后一行是黑的）。
    /// 渲染时裁掉这一圈，点击换算也按同样的范围，两边保持一致。
    public static let edgeInset: Double = 1

    /// 视图点 (px, py) 映射为设备像素 (x, y)。Y 翻转（视图原点在左下，设备原点在左上）。
    /// `inset`：视图只显示视频四边各裁掉 inset 像素后的部分（见 `edgeInset`）。
    /// 结果 clamp 到 `[0, size-1]`。
    public static func mapToDevice(px: Double, py: Double, viewW: Double, viewH: Double, videoW: Double, videoH: Double, inset: Double = 0) -> (x: UInt32, y: UInt32) {
        var x = inset + px / viewW * (videoW - 2 * inset)
        var y = inset + (1.0 - py / viewH) * (videoH - 2 * inset)
        x = max(0, min(videoW - 1, x))
        y = max(0, min(videoH - 1, y))
        return (x: UInt32(x), y: UInt32(y))
    }

    /// 滚动增量 → scrcpy 定点数 `[-1, 1]`：`dy * scale / 16`，clamp 到 `[-1, 1]`。
    public static func scrollValue(fromDeltaY dy: Double, scale: Double) -> Float {
        let v = dy * scale / 16.0
        return Float(max(-1.0, min(1.0, v)))
    }
}
