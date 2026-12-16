import Foundation

/// 触控板模拟手指滑动的阶段（对应 NSEvent.Phase）。
public enum TrackpadScrollPhase: Equatable, Sendable {
    case began
    case changed
    case ended
    case cancelled
    case none
}

/// 触控板模拟手指动作（与 scrcpy AMOTION_* 对应）。
public enum TrackpadTouchAction: UInt8, Equatable, Sendable {
    case down = 0
    case up = 1
    case move = 2
}

/// 触控板状态机输出的视图坐标系触摸事件。
public struct TrackpadTouchEvent: Equatable, Sendable {
    public let action: TrackpadTouchAction
    public let x: Double
    public let y: Double

    public init(action: TrackpadTouchAction, x: Double, y: Double) {
        self.action = action
        self.x = x
        self.y = y
    }
}

/// 把 Mac 触控板的双指滑动转成真实手机触摸（DOWN → MOVE → UP）：
/// 1. 屏蔽离手后的 macOS momentumPhase 惯性事件，在手指离开时立即发 UP，把惯性滑行与顶部阻尼交给 Android 原生接管；
/// 2. 在起划 3.5pt 时锁定主轴（上下划锁死横向抖动，左右划锁死纵向抖动），避免上下划信息流时误触发左右切页；
/// 3. 起划未达到阈值前静默蓄力，防止双指轻蹭误触发点击。
public struct TrackpadScrollTracker: Sendable {
    public enum Axis: Equatable, Sendable {
        case vertical
        case horizontal
    }

    private enum State: Equatable {
        case idle
        case pending(anchorX: Double, anchorY: Double, accX: Double, accY: Double)
        case active(axis: Axis, x: Double, y: Double)
    }

    public static let lockThreshold: Double = 3.5
    public static let horizontalBiasRatio: Double = 1.35
    public static let edgeMargin: Double = 2.0

    private var state: State = .idle

    public init() {}

    public var isActive: Bool {
        if case .active = state { return true }
        return false
    }

    /// 处理一次触控板滚动事件，返回需要按顺序发送给手机的触摸事件列表。
    public mutating func handleScroll(
        locationX: Double,
        locationY: Double,
        viewWidth: Double,
        viewHeight: Double,
        deltaX: Double,
        deltaY: Double,
        phase: TrackpadScrollPhase,
        isMomentum: Bool,
        speed: Double
    ) -> [TrackpadTouchEvent] {
        guard viewWidth > 2 * Self.edgeMargin, viewHeight > 2 * Self.edgeMargin else {
            return cancel()
        }

        // 1. 屏蔽系统惯性阶段：手已离开触控板，若之前处于 active 则立刻抬起手指，之后全权交由 Android 惯性系统处理。
        if isMomentum {
            return cancel()
        }

        let gain = ScrollSpeed.multiplier(for: speed)
        // AppKit 视图坐标原点在左下角（+Y 向上）；自然滚动下向上推手指 deltaY < 0，对应视图内向上移动（-deltaY > 0）。
        let stepX = deltaX * gain
        let stepY = -deltaY * gain

        switch phase {
        case .began:
            var events = cancel()
            let ax = clamp(locationX, minVal: Self.edgeMargin, maxVal: viewWidth - Self.edgeMargin)
            let ay = clamp(locationY, minVal: Self.edgeMargin, maxVal: viewHeight - Self.edgeMargin)
            state = .pending(anchorX: ax, anchorY: ay, accX: stepX, accY: stepY)
            if let started = tryActivateIfReady(viewWidth: viewWidth, viewHeight: viewHeight) {
                events.append(contentsOf: started)
            }
            return events

        case .changed:
            switch state {
            case .idle:
                let ax = clamp(locationX, minVal: Self.edgeMargin, maxVal: viewWidth - Self.edgeMargin)
                let ay = clamp(locationY, minVal: Self.edgeMargin, maxVal: viewHeight - Self.edgeMargin)
                state = .pending(anchorX: ax, anchorY: ay, accX: stepX, accY: stepY)
                return tryActivateIfReady(viewWidth: viewWidth, viewHeight: viewHeight) ?? []

            case .pending(let ax, let ay, let accX, let accY):
                state = .pending(anchorX: ax, anchorY: ay, accX: accX + stepX, accY: accY + stepY)
                return tryActivateIfReady(viewWidth: viewWidth, viewHeight: viewHeight) ?? []

            case .active(let axis, let curX, let curY):
                let nextX = axis == .horizontal ? clamp(curX + stepX, minVal: Self.edgeMargin, maxVal: viewWidth - Self.edgeMargin) : curX
                let nextY = axis == .vertical ? clamp(curY + stepY, minVal: Self.edgeMargin, maxVal: viewHeight - Self.edgeMargin) : curY
                state = .active(axis: axis, x: nextX, y: nextY)
                return [TrackpadTouchEvent(action: .move, x: nextX, y: nextY)]
            }

        case .ended, .cancelled:
            switch state {
            case .idle:
                return []
            case .pending:
                // 未超过阈值就结束，直接丢弃，避免误触点击。
                state = .idle
                return []
            case .active(let axis, let curX, let curY):
                var events: [TrackpadTouchEvent] = []
                let nextX = axis == .horizontal ? clamp(curX + stepX, minVal: Self.edgeMargin, maxVal: viewWidth - Self.edgeMargin) : curX
                let nextY = axis == .vertical ? clamp(curY + stepY, minVal: Self.edgeMargin, maxVal: viewHeight - Self.edgeMargin) : curY
                if nextX != curX || nextY != curY {
                    events.append(TrackpadTouchEvent(action: .move, x: nextX, y: nextY))
                }
                events.append(TrackpadTouchEvent(action: .up, x: nextX, y: nextY))
                state = .idle
                return events
            }

        case .none:
            return []
        }
    }

    /// 强行中断当前手势（例如失焦、点击左/右键或遇到惯性阶段）。
    public mutating func cancel() -> [TrackpadTouchEvent] {
        switch state {
        case .idle:
            return []
        case .pending:
            state = .idle
            return []
        case .active(_, let x, let y):
            state = .idle
            return [TrackpadTouchEvent(action: .up, x: x, y: y)]
        }
    }

    private mutating func tryActivateIfReady(viewWidth: Double, viewHeight: Double) -> [TrackpadTouchEvent]? {
        guard case .pending(let ax, let ay, let accX, let accY) = state else { return nil }
        let dist = hypot(accX, accY)
        guard dist >= Self.lockThreshold else { return nil }

        // 横向分量显著大于纵向分量才锁横轴，其余锁纵轴，优先保障信息流上下划不左右偏斜。
        let axis: Axis = abs(accX) > abs(accY) * Self.horizontalBiasRatio ? .horizontal : .vertical
        let nextX = axis == .horizontal ? clamp(ax + accX, minVal: Self.edgeMargin, maxVal: viewWidth - Self.edgeMargin) : ax
        let nextY = axis == .vertical ? clamp(ay + accY, minVal: Self.edgeMargin, maxVal: viewHeight - Self.edgeMargin) : ay
        state = .active(axis: axis, x: nextX, y: nextY)
        return [
            TrackpadTouchEvent(action: .down, x: ax, y: ay),
            TrackpadTouchEvent(action: .move, x: nextX, y: nextY),
        ]
    }

    private func clamp(_ value: Double, minVal: Double, maxVal: Double) -> Double {
        max(minVal, min(maxVal, value))
    }
}
