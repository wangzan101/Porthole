import Foundation

/// Mac 虚拟键码 → Android AKEYCODE 映射，以及 Android 导航键常量（值取自 scrcpy `app/src/android/keycodes.h`）。
public enum KeycodeMap {
    // Android AKEYCODE 常量
    public static let home: UInt32 = 3
    public static let back: UInt32 = 4
    public static let dpadUp: UInt32 = 19
    public static let dpadDown: UInt32 = 20
    public static let dpadLeft: UInt32 = 21
    public static let dpadRight: UInt32 = 22
    public static let volumeUp: UInt32 = 24
    public static let volumeDown: UInt32 = 25
    public static let power: UInt32 = 26
    public static let tab: UInt32 = 61
    public static let space: UInt32 = 62
    public static let enter: UInt32 = 66
    public static let del: UInt32 = 67
    public static let pageUp: UInt32 = 92
    public static let pageDown: UInt32 = 93
    public static let escape: UInt32 = 111
    public static let forwardDel: UInt32 = 112
    public static let moveHome: UInt32 = 122
    public static let moveEnd: UInt32 = 123
    public static let appSwitch: UInt32 = 187

    // 可打印 ASCII 的 AKEYCODE 基准值（android/keycodes.h）
    public static let key0: UInt32 = 7   // AKEYCODE_0
    public static let keyA: UInt32 = 29  // AKEYCODE_A

    // 修饰键 metastate（android KeyEvent）
    public static let metaShiftOn: UInt32 = 0x01

    /// 可打印 ASCII 字符 → (AKEYCODE, metastate)；无法映射（中文/符号等）返回 nil。
    /// 映射到的字符走 INJECT_KEYCODE（server 端以 SOURCE_KEYBOARD 注入），绕过手机软键盘/IME。
    public static func charKeycode(for char: Character) -> (keycode: UInt32, metastate: UInt32)? {
        guard let ascii = char.asciiValue else { return nil }
        switch ascii {
        case 48...57:  // '0'..'9' → AKEYCODE_0..9
            return (key0 + UInt32(ascii - 48), 0)
        case 97...122: // 'a'..'z' → AKEYCODE_A..Z
            return (keyA + UInt32(ascii - 97), 0)
        case 65...90:  // 'A'..'Z' → AKEYCODE_A..Z + SHIFT
            return (keyA + UInt32(ascii - 65), metaShiftOn)
        case 32:       // ' '
            return (space, 0)
        default:
            return nil
        }
    }

    /// Mac `NSEvent.keyCode`（kVK_*，ANSI 布局）→ Android AKEYCODE；无法映射返回 nil。
    /// 可打印字符不走 keycode（走 INJECT_TEXT），故此处仅含功能键/方向键/导航键。
    public static func androidKeycode(forMacKeyCode code: UInt16) -> UInt32? {
        switch code {
        case 36: return enter        // Return
        case 48: return tab          // Tab
        case 49: return space        // Space
        case 51: return del          // Delete（退格）
        case 53: return escape       // Escape
        case 115: return moveHome    // Home
        case 119: return moveEnd     // End
        case 116: return pageUp      // Page Up
        case 121: return pageDown    // Page Down
        case 117: return forwardDel  // Forward Delete
        case 123: return dpadLeft    // Left
        case 124: return dpadRight   // Right
        case 125: return dpadDown    // Down
        case 126: return dpadUp      // Up
        default: return nil
        }
    }
}
