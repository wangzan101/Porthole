import Foundation

/// 视图坐标 ↔ 设备坐标换算，及滚动增益。
public enum CoordinateMapper {
    /// 视图点 (px, py) 映射为设备像素 (x, y)。Y 翻转（视图原点在左上，设备原点在左上）。
    /// 结果 clamp 到 `[0, size-1]`。
    public static func mapToDevice(px: Double, py: Double, viewW: Double, viewH: Double, videoW: Double, videoH: Double) -> (x: UInt32, y: UInt32) {
        var x = px / viewW * videoW
        var y = (1.0 - py / viewH) * videoH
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
