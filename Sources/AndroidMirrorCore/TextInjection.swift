import Foundation

/// 文本注入步骤：把文本转成 scrcpy 控制消息序列。
/// ASCII 字母/数字/空格走 INJECT_KEYCODE（SOURCE_KEYBOARD 绕过手机软键盘/IME），其余（中文/符号）走 INJECT_TEXT。
public enum TextInjection {
    public enum Step: Equatable {
        case keycode(keycode: UInt32, metastate: UInt32) // 需 DOWN+UP 成对发送
        case text(String)                                 // 需 INJECT_TEXT（可再分片）
    }

    /// 逐字符转换：可 keycode 化的 ASCII 逐字成 `.keycode`，连续的不可映射字符聚合成 `.text`。
    public static func steps(for s: String) -> [Step] {
        var steps: [Step] = []
        var pending = ""
        func flush() {
            if !pending.isEmpty {
                steps.append(.text(pending))
                pending = ""
            }
        }
        for ch in s {
            if let (k, m) = KeycodeMap.charKeycode(for: ch) {
                flush()
                steps.append(.keycode(keycode: k, metastate: m))
            } else {
                pending.append(ch)
            }
        }
        flush()
        return steps
    }
}
