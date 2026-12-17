import AppKit
import MetalKit
import PortholeCore

/// 触控 action 常量（scrcpy 控制协议）。
let AMOTION_DOWN: UInt8 = 0
let AMOTION_UP: UInt8 = 1
let AMOTION_MOVE: UInt8 = 2
let BTN_PRIMARY: UInt32 = 1

/// 镜像视图：把鼠标点击/拖动/滚动/键盘输入转成回调，供 AppDelegate 生成控制消息。
/// UHID 键盘模式下不做本地文本组合（中文靠手机 IME），键盘直接上报 Mac keyCode + modifier 状态。
final class MirrorView: MTKView {
    var onTouch: (@MainActor (UInt8, CGPoint) -> Void)?
    var onScroll: (@MainActor (CGPoint, Float, Float) -> Void)?
    /// 普通键按下/松开：(Mac keyCode, modifierFlags, isDown)。
    var onKey: (@MainActor (UInt16, NSEvent.ModifierFlags, Bool) -> Void)?
    /// 修饰键（Shift/Ctrl/Option/Cmd/CapsLock）状态变化。
    var onFlagsChanged: (@MainActor (NSEvent.ModifierFlags) -> Void)?
    /// 右键 / 中键：发安卓导航键（AKEYCODE）。
    var onNavKey: (@MainActor (UInt32) -> Void)?

    override var acceptsFirstResponder: Bool { true }

    // MARK: - 鼠标

    override func mouseDown(with event: NSEvent) {
        onTouch?(AMOTION_DOWN, convert(event.locationInWindow, from: nil))
    }

    override func mouseDragged(with event: NSEvent) {
        onTouch?(AMOTION_MOVE, convert(event.locationInWindow, from: nil))
    }

    override func mouseUp(with event: NSEvent) {
        onTouch?(AMOTION_UP, convert(event.locationInWindow, from: nil))
    }

    /// 右键 = 返回（触控板双指点按也算右键），跟 scrcpy 的习惯一致。不调 super，不弹右键菜单。
    override func rightMouseDown(with event: NSEvent) {
        onNavKey?(KeycodeMap.back)
    }

    /// 中键 = 主页。
    override func otherMouseDown(with event: NSEvent) {
        if event.buttonNumber == 2 { onNavKey?(KeycodeMap.home) }
    }

    // MARK: - 滚动 / 双指横滑

    /// 鸿蒙：触控板双指横滑转成手机上的触摸拖动（滚轮事件翻不了页）。竖滑和鼠标滚轮仍走滚轮。
    var swipeAsTouch = false
    private enum SwipeMode { case undecided, horizontal, vertical }
    private var swipeMode: SwipeMode = .undecided
    private var swipeStart = CGPoint.zero
    /// 这次手势累计的双指位移（点，方向跟系统「自然滚动」设置一致：内容往哪动，手机上的手指就往哪动）。
    private var swipeAcc = CGPoint.zero
    /// 位移超过这个距离才判定是横滑还是竖滑。
    private static let swipeDecideDistance: CGFloat = 8
    /// 触控板位移 → 手机上手指位移的放大倍数。
    private static let swipeGain: CGFloat = 1.5

    override func scrollWheel(with event: NSEvent) {
        if swipeAsTouch, event.hasPreciseScrollingDeltas, handleSwipe(event) { return }
        emitScroll(dx: event.scrollingDeltaX, dy: event.scrollingDeltaY,
                   precise: event.hasPreciseScrollingDeltas,
                   point: convert(event.locationInWindow, from: nil))
    }

    /// 换算和增益见 ScrollSpeed；速度是控制台「通用」里的滑块，每次滚动现读，改了立刻生效。
    private func emitScroll(dx: CGFloat, dy: CGFloat, precise: Bool, point: CGPoint) {
        let speed = AppPreferences.scrollSpeed
        let v = ScrollSpeed.scrollValue(delta: Double(dy), precise: precise, speed: speed)
        let h = ScrollSpeed.scrollValue(delta: Double(dx), precise: precise, speed: speed)
        onScroll?(point, v, h)
    }

    /// 返回 true = 这个事件已处理，不再走滚轮。
    private func handleSwipe(_ event: NSEvent) -> Bool {
        // 惯性滚动：横滑由手机自己惯性（抬手时已带速度），丢掉；竖滑照旧走滚轮。
        if event.momentumPhase != [] { return swipeMode == .horizontal }
        let phase = event.phase
        if phase.isEmpty { return false } // 没有手势阶段，不是触控板手势
        if phase.contains(.mayBegin) { return true }

        let point = convert(event.locationInWindow, from: nil)
        if phase.contains(.began) {
            swipeMode = .undecided
            swipeAcc = .zero
            swipeStart = point
        }
        swipeAcc.x += event.scrollingDeltaX
        swipeAcc.y += event.scrollingDeltaY
        let finished = phase.contains(.ended) || phase.contains(.cancelled)

        var forwarded = false // 判定竖滑时已把累计量发出去，这个事件别重复发
        if swipeMode == .undecided {
            let ax = abs(swipeAcc.x), ay = abs(swipeAcc.y)
            if ax > Self.swipeDecideDistance, ax > ay {
                swipeMode = .horizontal
                onTouch?(AMOTION_DOWN, swipeStart)
            } else if ay > Self.swipeDecideDistance {
                swipeMode = .vertical
                emitScroll(dx: swipeAcc.x, dy: swipeAcc.y, precise: true, point: swipeStart)
                forwarded = true
            }
        }

        switch swipeMode {
        case .undecided:
            if finished { // 位移太小，一次性发出去；后面的惯性事件走滚轮
                if swipeAcc != .zero { emitScroll(dx: swipeAcc.x, dy: swipeAcc.y, precise: true, point: swipeStart) }
                swipeMode = .vertical
            }
        case .vertical:
            if !forwarded { emitScroll(dx: event.scrollingDeltaX, dy: event.scrollingDeltaY, precise: true, point: point) }
        case .horizontal:
            let x = min(bounds.width, max(0, swipeStart.x + swipeAcc.x * Self.swipeGain))
            let finger = CGPoint(x: x, y: swipeStart.y)
            onTouch?(finished ? AMOTION_UP : AMOTION_MOVE, finger)
        }
        return true
    }

    // MARK: - 键盘

    override func keyDown(with event: NSEvent) {
        onKey?(event.keyCode, event.modifierFlags, true)
    }

    override func keyUp(with event: NSEvent) {
        onKey?(event.keyCode, event.modifierFlags, false)
    }

    override func flagsChanged(with event: NSEvent) {
        onFlagsChanged?(event.modifierFlags)
    }
}
