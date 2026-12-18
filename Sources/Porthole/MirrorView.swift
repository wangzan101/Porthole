import AppKit
import MetalKit
import PortholeCore

/// 触控 action 常量（scrcpy 控制协议）。
let AMOTION_DOWN: UInt8 = 0
let AMOTION_UP: UInt8 = 1
let AMOTION_MOVE: UInt8 = 2
let BTN_PRIMARY: UInt32 = 1

/// 镜像视图：把鼠标点击/拖动/滚动/键盘输入转成回调，供 AppDelegate 生成控制消息。
/// 安卓（UHID 键盘）不做本地文本组合（中文靠手机 IME），键盘直接上报 Mac keyCode + modifier 状态。
/// 鸿蒙（`textInputEnabled`）：按键先交给 Mac 输入法，拼音在 Mac 上选字，上屏的文字整段经 `onText` 发到手机；
/// 直接上屏的 ASCII 字符和退格/回车/方向键仍走 `onKey` 快速按键通道。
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

    /// 镜像窗口不在前台时，第一下点击也直接送到手机（默认只会激活窗口，这一下就丢了）。
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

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
    /// horizontal / vertical：转成触摸拖动；wheel：位移太小没判定出方向，走滚轮（含之后的惯性事件）。
    /// 竖滑也转拖动：今日头条这类自绘列表不认 Driver.mouseScroll，系统列表（微信）两种都认。
    private enum SwipeMode { case undecided, horizontal, vertical, wheel }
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
        if event.momentumPhase != [] { return swipeMode == .horizontal || swipeMode == .vertical } // 拖动抬手后由手机按速度惯性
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

        if swipeMode == .undecided {
            let ax = abs(swipeAcc.x), ay = abs(swipeAcc.y)
            if ax > Self.swipeDecideDistance, ax > ay {
                swipeMode = .horizontal
                // 起手点不跟鼠标指针：指针靠右时往右拖没空间（被卡在边缘），翻不回上一页；贴边起手还会被当成侧滑返回。
                // 往右拖从 25% 宽处起手，往左拖从 75% 处起手；高度限制在中间，避开顶部状态栏和底部手势条。
                swipeStart = CGPoint(x: bounds.width * (swipeAcc.x > 0 ? 0.25 : 0.75),
                                     y: min(bounds.height * 0.8, max(bounds.height * 0.2, swipeStart.y)))
                onTouch?(AMOTION_DOWN, swipeStart)
            } else if ay > Self.swipeDecideDistance {
                swipeMode = .vertical
                // 视图坐标 y 向上。自然滚动下手指往上推 scrollingDeltaY < 0，手机上的手指也往上走：从 30% 高处起手；
                // 往下拉从 70% 处起手。横向跟指针，限制在 15%–85%，避开左右边缘的返回手势。
                swipeStart = CGPoint(x: min(bounds.width * 0.85, max(bounds.width * 0.15, swipeStart.x)),
                                     y: bounds.height * (swipeAcc.y < 0 ? 0.3 : 0.7))
                onTouch?(AMOTION_DOWN, swipeStart)
            }
        }

        switch swipeMode {
        case .undecided:
            if finished { // 位移太小，一次性发出去；后面的惯性事件走滚轮
                if swipeAcc != .zero { emitScroll(dx: swipeAcc.x, dy: swipeAcc.y, precise: true, point: swipeStart) }
                swipeMode = .wheel
            }
        case .wheel:
            emitScroll(dx: event.scrollingDeltaX, dy: event.scrollingDeltaY, precise: true, point: point)
        case .vertical:
            let y = min(bounds.height * 0.95, max(bounds.height * 0.05, swipeStart.y - swipeAcc.y * Self.swipeGain))
            onTouch?(finished ? AMOTION_UP : AMOTION_MOVE, CGPoint(x: swipeStart.x, y: y))
        case .horizontal:
            let x = min(bounds.width - 2, max(2, swipeStart.x + swipeAcc.x * Self.swipeGain))
            let finger = CGPoint(x: x, y: swipeStart.y)
            onTouch?(finished ? AMOTION_UP : AMOTION_MOVE, finger)
        }
        return true
    }

    // MARK: - 键盘

    override func keyDown(with event: NSEvent) {
        let mods = event.modifierFlags
        if textInputEnabled, !mods.contains(.command), !mods.contains(.control), let context = inputContext {
            keyEventInFlight = event
            hadMarkedTextAtKeyDown = marked.length > 0
            defer { keyEventInFlight = nil }
            if context.handleEvent(event) { return } // 输入法吃掉了（组字中），或已通过 insertText / doCommand 转发
        }
        onKey?(event.keyCode, event.modifierFlags, true)
    }

    override func keyUp(with event: NSEvent) {
        onKey?(event.keyCode, event.modifierFlags, false)
    }

    override func flagsChanged(with event: NSEvent) {
        onFlagsChanged?(event.modifierFlags)
    }

    // MARK: - 本地输入法（鸿蒙）

    /// 鸿蒙：用 Mac 输入法打中文。手机端注入的按键不会经过手机输入法组字，所以只能在 Mac 上选好字再发过去。
    var textInputEnabled = false
    /// 输入法上屏的文字（中文、全角标点、多字符）。
    var onText: (@MainActor (String) -> Void)?
    private var marked = NSMutableAttributedString()
    private var keyEventInFlight: NSEvent?
    private var hadMarkedTextAtKeyDown = false

    /// 组字时浮在画面上显示拼音（视图本身不画文字）。
    private lazy var compositionLabel: NSTextField = {
        let l = NSTextField(labelWithString: "")
        l.font = .systemFont(ofSize: 15)
        l.textColor = .white
        l.drawsBackground = true
        l.backgroundColor = NSColor.black.withAlphaComponent(0.75)
        l.isHidden = true
        addSubview(l)
        return l
    }()

    override var inputContext: NSTextInputContext? { textInputEnabled ? super.inputContext : nil }

    /// 已上屏、还没到手机的文字（鸿蒙中文一段要约 1 秒），先浮在画面上，送到后消失。
    private lazy var pendingLabel: NSTextField = {
        let l = NSTextField(labelWithString: "")
        l.font = .systemFont(ofSize: 14)
        l.textColor = .white
        l.drawsBackground = true
        l.backgroundColor = NSColor.systemBlue.withAlphaComponent(0.85)
        l.lineBreakMode = .byTruncatingHead // 太长时保留最新打的部分
        l.isHidden = true
        addSubview(l)
        return l
    }()

    func setPendingText(_ text: String) {
        pendingLabel.stringValue = " 发送中：" + text + " "
        pendingLabel.sizeToFit()
        let size = pendingLabel.frame.size
        let width = min(size.width, max(0, bounds.width - 16))
        pendingLabel.frame = CGRect(x: max(8, (bounds.width - width) / 2), y: bounds.height * 0.35 + 30,
                                    width: width, height: size.height)
        pendingLabel.isHidden = text.isEmpty
    }

    override func resignFirstResponder() -> Bool {
        if marked.length > 0 { inputContext?.discardMarkedText(); unmarkText() }
        return super.resignFirstResponder()
    }

    private func updateCompositionLabel() {
        compositionLabel.stringValue = " " + marked.string + " "
        compositionLabel.sizeToFit()
        let size = compositionLabel.frame.size
        compositionLabel.frame.origin = CGPoint(x: max(0, (bounds.width - size.width) / 2), y: bounds.height * 0.35)
        compositionLabel.isHidden = marked.length == 0
    }

    override func doCommand(by selector: Selector) {
        // 退格、回车、方向键、Tab 等：照原样发按键。
        if let event = keyEventInFlight { onKey?(event.keyCode, event.modifierFlags, true) }
    }
}

// AppKit 只在主线程调输入法回调；协议本身没标 @MainActor，用 @preconcurrency 接上（不在主线程时运行时报错）。
extension MirrorView: @preconcurrency NSTextInputClient {
    func insertText(_ string: Any, replacementRange: NSRange) {
        let text = (string as? NSAttributedString)?.string ?? (string as? String) ?? ""
        let wasComposing = hadMarkedTextAtKeyDown || marked.length > 0
        unmarkText()
        guard !text.isEmpty else { return }
        // 没在组字、按一个键直接出一个可见 ASCII 字符：走快速按键通道（约 110 ms，不碰手机剪贴板）。
        if !wasComposing, let event = keyEventInFlight, text.count == 1, event.characters == text,
           text.unicodeScalars.allSatisfy({ $0.isASCII && $0.value >= 0x20 && $0.value < 0x7F }) {
            onKey?(event.keyCode, event.modifierFlags, true)
        } else {
            onText?(text)
        }
    }

    func setMarkedText(_ string: Any, selectedRange: NSRange, replacementRange: NSRange) {
        if let a = string as? NSAttributedString {
            marked = NSMutableAttributedString(attributedString: a)
        } else {
            marked = NSMutableAttributedString(string: string as? String ?? "")
        }
        updateCompositionLabel()
    }

    func unmarkText() {
        marked = NSMutableAttributedString()
        updateCompositionLabel()
    }

    func selectedRange() -> NSRange { NSRange(location: marked.length, length: 0) }

    func markedRange() -> NSRange {
        marked.length > 0 ? NSRange(location: 0, length: marked.length) : NSRange(location: NSNotFound, length: 0)
    }

    func hasMarkedText() -> Bool { marked.length > 0 }

    func attributedSubstring(forProposedRange range: NSRange, actualRange: NSRangePointer?) -> NSAttributedString? { nil }

    func validAttributesForMarkedText() -> [NSAttributedString.Key] { [] }

    /// 候选框放在拼音标签下面。
    func firstRect(forCharacterRange range: NSRange, actualRange: NSRangePointer?) -> NSRect {
        guard let window else { return .zero }
        let local = NSRect(x: max(0, bounds.midX - 80), y: bounds.height * 0.35, width: 1, height: 1)
        return window.convertToScreen(convert(local, to: nil))
    }

    func characterIndex(for point: NSPoint) -> Int { NSNotFound }
}
