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

    override func scrollWheel(with event: NSEvent) {
        // 换算和增益见 ScrollSpeed；速度是控制台「通用」里的滑块，每次滚动现读，改了立刻生效。
        let precise = event.hasPreciseScrollingDeltas
        let speed = AppPreferences.scrollSpeed
        let v = ScrollSpeed.scrollValue(delta: Double(event.scrollingDeltaY), precise: precise, speed: speed)
        let h = ScrollSpeed.scrollValue(delta: Double(event.scrollingDeltaX), precise: precise, speed: speed)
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
