import AppKit
import MetalKit
import AndroidMirrorCore

/// 触控 action 常量（scrcpy 控制协议）。
let AMOTION_DOWN: UInt8 = 0
let AMOTION_UP: UInt8 = 1
let AMOTION_MOVE: UInt8 = 2
let BTN_PRIMARY: UInt32 = 1

/// 镜像视图：把鼠标点击/拖动/滚动转成回调，供 AppDelegate 生成控制消息。
final class MirrorView: MTKView {
    var onTouch: (@MainActor (UInt8, CGPoint) -> Void)?
    var onScroll: (@MainActor (CGPoint, Float, Float) -> Void)?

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
        // 滚动增益 scale=1/3 → 有效增益 /48（已实测偏自然，后续做成用户设置项）。
        let scale = 1.0 / 3.0
        let v = CoordinateMapper.scrollValue(fromDeltaY: dy, scale: scale)
        let h = CoordinateMapper.scrollValue(fromDeltaY: dx, scale: scale)
        let point = convert(event.locationInWindow, from: nil)
        onScroll?(point, v, h)
    }
}
