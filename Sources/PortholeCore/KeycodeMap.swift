import Foundation

/// Android AKEYCODE 常量与映射（值取自 scrcpy `app/src/android/keycodes.h`），经 INJECT_KEYCODE 发送。
///
/// 两处用到：
/// - 导航键（返回 / 主页 / 多任务），任何键盘模式下都走这里；
/// - SDK 键盘回退模式：手机没有可用的 `/dev/uhid` 时，普通按键也从这里转成 AKEYCODE 注入
///   （代价是手机会弹软键盘，UHID 模式不会）。
public enum KeycodeMap {
    public static let home: UInt32 = 3
    public static let back: UInt32 = 4
    public static let appSwitch: UInt32 = 187

    // MARK: - 修饰键 metaState（android.view.KeyEvent.META_*）

    static let metaShiftOn: UInt32 = 0x0000_0001
    static let metaAltOn: UInt32 = 0x0000_0002
    static let metaAltLeftOn: UInt32 = 0x0000_0010
    static let metaShiftLeftOn: UInt32 = 0x0000_0040
    static let metaCtrlOn: UInt32 = 0x0000_1000
    static let metaCtrlLeftOn: UInt32 = 0x0000_2000

    /// Mac 修饰键 → Android metaState。通用位和「左键」位一起给：只给通用位的话部分输入法
    /// 和 App 不认组合键。⌘ 当 Ctrl 发，和 `HidKeymap.modifiers` 保持一致，这样 ⌘C / ⌘V /
    /// ⌘A / ⌘Z 在两种键盘模式下行为相同。
    public static func metaState(control: Bool, shift: Bool, option: Bool, command: Bool) -> UInt32 {
        var meta: UInt32 = 0
        if control || command { meta |= metaCtrlOn | metaCtrlLeftOn }
        if shift { meta |= metaShiftOn | metaShiftLeftOn }
        if option { meta |= metaAltOn | metaAltLeftOn }
        return meta
    }

    // MARK: - HID usage → AKEYCODE

    /// USB HID 键盘 usage（见 `HidKeymap.hidUsage(forMacKeyCode:)`）→ Android AKEYCODE。
    /// 修饰键 usage（0xE0-0xE7）返回 nil，由 `metaState` 处理。
    ///
    /// 复用 HID usage 做中间层，而不是再写一张 Mac keyCode → AKEYCODE 的表：
    /// 两种键盘模式共用同一份 Mac 键盘映射，不会出现一个模式认得某个键、另一个不认的情况。
    public static func androidKeycode(forHidUsage usage: UInt8) -> UInt32? {
        switch usage {
        // 字母 A-Z：HID 0x04-0x1D 与 AKEYCODE_A(29)-AKEYCODE_Z(54) 都是连续的
        case 0x04...0x1D: return 29 + UInt32(usage - 0x04)
        // 数字：HID 排 1-9 再 0，Android 排 0-9，不能直接平移
        case 0x1E...0x26: return 8 + UInt32(usage - 0x1E) // 1-9 → AKEYCODE_1(8)-AKEYCODE_9(16)
        case 0x27: return 7                               // 0   → AKEYCODE_0
        // 功能/符号键
        case 0x28: return 66  // Return       → ENTER
        case 0x29: return 111 // Escape       → ESCAPE
        case 0x2A: return 67  // 退格          → DEL
        case 0x2B: return 61  // Tab          → TAB
        case 0x2C: return 62  // Space        → SPACE
        case 0x2D: return 69  // -            → MINUS
        case 0x2E: return 70  // =            → EQUALS
        case 0x2F: return 71  // [            → LEFT_BRACKET
        case 0x30: return 72  // ]            → RIGHT_BRACKET
        case 0x31: return 73  // \            → BACKSLASH
        case 0x33: return 74  // ;            → SEMICOLON
        case 0x34: return 75  // '            → APOSTROPHE
        case 0x35: return 68  // `            → GRAVE
        case 0x36: return 55  // ,            → COMMA
        case 0x37: return 56  // .            → PERIOD
        case 0x38: return 76  // /            → SLASH
        case 0x39: return 115 // CapsLock     → CAPS_LOCK
        // F1-F12：HID 0x3A-0x45 与 AKEYCODE_F1(131)-AKEYCODE_F12(142) 都是连续的
        case 0x3A...0x45: return 131 + UInt32(usage - 0x3A)
        // 导航键
        case 0x4A: return 122 // Home         → MOVE_HOME
        case 0x4B: return 92  // Page Up      → PAGE_UP
        case 0x4C: return 112 // 前向删除       → FORWARD_DEL
        case 0x4D: return 123 // End          → MOVE_END
        case 0x4E: return 93  // Page Down    → PAGE_DOWN
        case 0x4F: return 22  // Right        → DPAD_RIGHT
        case 0x50: return 21  // Left         → DPAD_LEFT
        case 0x51: return 20  // Down         → DPAD_DOWN
        case 0x52: return 19  // Up           → DPAD_UP
        default: return nil
        }
    }
}
