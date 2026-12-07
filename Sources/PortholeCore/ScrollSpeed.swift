import Foundation

/// 滚动速度：控制台滑块位置 → 发给手机的滚动量。
///
/// 滑块位置在 `[-1, 1]`，0 是默认手感；倍率 = 2^位置，即最慢 0.5 倍、最快 2 倍。
/// 触控板和鼠标滚轮共用这个倍率，两者之间原有的快慢比例不变。
public enum ScrollSpeed {
    public static let range: ClosedRange<Double> = -1...1
    public static let defaultPosition: Double = 0
    /// 滑块档位间隔（-1 到 1 共 9 档）。
    public static let step: Double = 0.25

    /// 默认手感下的增益：vscroll = delta / 96（`scrollValue` 内再 ÷16）。按实测手感调的。
    static let baseScale: Double = 1.0 / 6.0
    /// 鼠标滚轮这类非精确滚动的 delta 很小（每格约 1），先放大。
    static let wheelBoost: Double = 8

    public static func clamped(_ position: Double) -> Double {
        min(range.upperBound, max(range.lowerBound, position))
    }

    /// 倍率文案，拖滑块时浮出，如「1.4×」。
    public static func multiplierLabel(for position: Double) -> String {
        String(format: "%.1f×", multiplier(for: position))
    }

    public static func multiplier(for position: Double) -> Double {
        pow(2, clamped(position))
    }

    /// Mac 滚动 delta（`scrollingDeltaX/Y`）→ scrcpy 滚动值 `[-1, 1]`。
    /// - Parameters:
    ///   - precise: 是否为触控板 / 妙控鼠标这类精确滚动（`hasPreciseScrollingDeltas`）。
    ///   - speed: 滑块位置。
    public static func scrollValue(delta: Double, precise: Bool, speed: Double) -> Float {
        let d = precise ? delta : delta * wheelBoost
        return CoordinateMapper.scrollValue(fromDeltaY: d, scale: baseScale * multiplier(for: speed))
    }
}
