import AppKit
import MetalKit
import PortholeCore

/// 触控 action 常量（scrcpy 控制协议）。
let AMOTION_DOWN: UInt8 = 0
let AMOTION_UP: UInt8 = 1
let AMOTION_MOVE: UInt8 = 2
let BTN_PRIMARY: UInt32 = 1

/// 镜像视图：把鼠标点击/拖动、触控板双指触摸/长按、滚动和键盘输入转成回调，供 MirrorSession 生成控制消息。
/// UHID 键盘模式下不做本地文本组合（中文靠手机 IME），键盘直接上报 Mac keyCode + modifier 状态。
final class MirrorView: MTKView {
    /// 鼠标左键点击与拖拽（pointerId = mouse）。
    var onTouch: (@MainActor (UInt8, CGPoint) -> Void)?
    /// 触控板模拟真实手指触摸与右键原地长按（pointerId = genericFinger）。
    var onFingerTouch: (@MainActor (UInt8, CGPoint) -> Void)?
    var onScroll: (@MainActor (CGPoint, Float, Float) -> Void)?
    /// 普通键按下/松开：(Mac keyCode, modifierFlags, isDown)。
    var onKey: (@MainActor (UInt16, NSEvent.ModifierFlags, Bool) -> Void)?
    /// 修饰键（Shift/Ctrl/Option/Cmd/CapsLock）状态变化。
    var onFlagsChanged: (@MainActor (NSEvent.ModifierFlags) -> Void)?
    /// 中键：发安卓导航键（AKEYCODE）。
    var onNavKey: (@MainActor (UInt32) -> Void)?

    private var trackpadTracker = TrackpadScrollTracker()
    private var rightPressPoint: CGPoint?
    private var rightPressTime: Date?
    private var pendingLongPressRelease: DispatchWorkItem?
    private static let minLongPressDuration: TimeInterval = 0.55

    override var acceptsFirstResponder: Bool { true }

    /// 失焦、关闭窗口或被新手势接管时，清掉未结束的触控板滑动或长按状态。
    @MainActor
    func cancelActiveGestures() {
        for ev in trackpadTracker.cancel() {
            onFingerTouch?(ev.action.rawValue, CGPoint(x: ev.x, y: ev.y))
        }
        pendingLongPressRelease?.cancel()
        pendingLongPressRelease = nil
        if let pt = rightPressPoint {
            rightPressPoint = nil
            rightPressTime = nil
            onFingerTouch?(AMOTION_UP, pt)
        }
    }

    // MARK: - 鼠标与触控板

    override func mouseDown(with event: NSEvent) {
        cancelActiveGestures()
        onTouch?(AMOTION_DOWN, convert(event.locationInWindow, from: nil))
    }

    override func mouseDragged(with event: NSEvent) {
        onTouch?(AMOTION_MOVE, convert(event.locationInWindow, from: nil))
    }

    override func mouseUp(with event: NSEvent) {
        onTouch?(AMOTION_UP, convert(event.locationInWindow, from: nil))
    }

    /// 触控板双指单击 / 鼠标右键 = 原地长按：轻点自动保持至少 0.55 秒触发长按菜单，按住不放则松手时抬起。
    override func rightMouseDown(with event: NSEvent) {
        cancelActiveGestures()
        let pt = convert(event.locationInWindow, from: nil)
        rightPressPoint = pt
        rightPressTime = Date()
        onFingerTouch?(AMOTION_DOWN, pt)
    }

    override func rightMouseDragged(with event: NSEvent) {
        // 原地长按，忽略轻微手抖，不发送移动坐标，防止打断长按识别。
    }

    override func rightMouseUp(with event: NSEvent) {
        guard let pt = rightPressPoint, let downAt = rightPressTime else { return }
        let elapsed = Date().timeIntervalSince(downAt)
        let remaining = Self.minLongPressDuration - elapsed
        if remaining <= 0 {
            rightPressPoint = nil
            rightPressTime = nil
            onFingerTouch?(AMOTION_UP, pt)
        } else {
            let work = DispatchWorkItem { [weak self] in
                MainActor.assumeIsolated {
                    guard let self, self.rightPressPoint != nil else { return }
                    let releasePt = self.rightPressPoint!
                    self.rightPressPoint = nil
                    self.rightPressTime = nil
                    self.pendingLongPressRelease = nil
                    self.onFingerTouch?(AMOTION_UP, releasePt)
                }
            }
            pendingLongPressRelease = work
            DispatchQueue.main.asyncAfter(deadline: .now() + remaining, execute: work)
        }
    }

    /// 中键 = 主页。
    override func otherMouseDown(with event: NSEvent) {
        if event.buttonNumber == 2 { onNavKey?(KeycodeMap.home) }
    }

    override func scrollWheel(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        let isTrackpad = event.hasPreciseScrollingDeltas && (event.phase != [] || event.momentumPhase != [])
        if isTrackpad {
            let mappedPhase = mapPhase(event.phase)
            let isMomentum = event.momentumPhase != []
            let events = trackpadTracker.handleScroll(
                locationX: Double(point.x),
                locationY: Double(point.y),
                viewWidth: Double(bounds.width),
                viewHeight: Double(bounds.height),
                deltaX: Double(event.scrollingDeltaX),
                deltaY: Double(event.scrollingDeltaY),
                phase: mappedPhase,
                isMomentum: isMomentum,
                speed: AppPreferences.scrollSpeed
            )
            for ev in events {
                onFingerTouch?(ev.action.rawValue, CGPoint(x: ev.x, y: ev.y))
            }
            return
        }

        // 外接鼠标滚轮仍走 INJECT_SCROLL。
        let precise = event.hasPreciseScrollingDeltas
        let speed = AppPreferences.scrollSpeed
        let v = ScrollSpeed.scrollValue(delta: Double(event.scrollingDeltaY), precise: precise, speed: speed)
        let h = ScrollSpeed.scrollValue(delta: Double(event.scrollingDeltaX), precise: precise, speed: speed)
        onScroll?(point, v, h)
    }

    private func mapPhase(_ phase: NSEvent.Phase) -> TrackpadScrollPhase {
        if phase.contains(.began) { return .began }
        if phase.contains(.changed) { return .changed }
        if phase.contains(.ended) { return .ended }
        if phase.contains(.cancelled) { return .cancelled }
        return .none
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
