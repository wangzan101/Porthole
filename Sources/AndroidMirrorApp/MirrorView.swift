import AppKit
import MetalKit
import AndroidMirrorCore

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

    override func scrollWheel(with event: NSEvent) {
        var dy = Double(event.scrollingDeltaY)
        var dx = Double(event.scrollingDeltaX)
        if !event.hasPreciseScrollingDeltas {
            dy *= 8
            dx *= 8
        }
        // 滚动增益：vscroll = dy / 96（scrollValue 内再 ÷16，故 scale=1/6）。触控板两指 delta 偏大，比滚轮慢一半。
        let scale = 1.0 / 6.0
        let v = CoordinateMapper.scrollValue(fromDeltaY: dy, scale: scale)
        let h = CoordinateMapper.scrollValue(fromDeltaY: dx, scale: scale)
        let point = convert(event.locationInWindow, from: nil)
        onScroll?(point, v, h)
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
