import Foundation

/// UHID 键盘状态：跟踪当前按下的键（HID usage），并生成 8 字节 HID 键盘输入报告。
/// HID 键盘报告是「当前所有按下键」的完整快照（modifier 字节 + 最多 6 个键），
/// 每次按键状态变化都要发送一份完整报告。
public struct HidKeyboard {
    /// 按下的键的 HID usage（最多 6 个，保持按下顺序）。
    private var pressed: [UInt8] = []

    public init() {}

    /// 记录一个键被按下。
    public mutating func press(_ usage: UInt8) {
        if pressed.count < 6 && !pressed.contains(usage) {
            pressed.append(usage)
        }
    }

    /// 记录一个键被松开。
    public mutating func release(_ usage: UInt8) {
        pressed.removeAll { $0 == usage }
    }

    /// 松开所有键（窗口失去焦点时调用，避免手机端认为某键一直按着）。
    public mutating func releaseAll() {
        pressed.removeAll()
    }

    /// 是否有键处于按下状态。
    public var hasPressedKeys: Bool { !pressed.isEmpty }

    /// 生成 8 字节 HID 键盘输入报告：`[modifiers, reserved(0), key0..key5]`。
    public func report(modifiers: UInt8) -> [UInt8] {
        var r = [UInt8](repeating: 0, count: 8)
        r[0] = modifiers
        for (i, k) in pressed.enumerated() where i < 6 {
            r[2 + i] = k
        }
        return r
    }
}
