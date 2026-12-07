import Foundation

/// Mac 虚拟键码（kVK）→ USB HID 键盘 usage 的映射，以及 HID 键盘报告描述符与 modifier 常量。
/// 用于 UHID 物理键盘模式（scrcpy `--keyboard=uhid`）。
public enum HidKeymap {
    /// HID 键盘设备 id（scrcpy `SC_HID_ID_KEYBOARD`）。
    public static let keyboardId: UInt16 = 1

    // HID 键盘 modifier 字节位（USB HID Usage Tables §11 LED / keyboard modifier）
    public static let modLeftCtrl: UInt8 = 0x01
    public static let modLeftShift: UInt8 = 0x02
    public static let modLeftAlt: UInt8 = 0x04
    public static let modLeftGui: UInt8 = 0x08

    /// Mac 修饰键 → HID modifier 字节。
    /// ⌘ 按 Ctrl 发：安卓里复制、粘贴、全选、撤销都是 Ctrl 组合，这样 ⌘C / ⌘V / ⌘A / ⌘Z 在手机上
    /// 和在 Mac 上一样用（发 Meta 的话安卓基本不认）。Mac 的 Control 也发 Ctrl。
    public static func modifiers(control: Bool, shift: Bool, option: Bool, command: Bool) -> UInt8 {
        var mod: UInt8 = 0
        if control || command { mod |= modLeftCtrl }
        if shift { mod |= modLeftShift }
        if option { mod |= modLeftAlt }
        return mod
    }

    /// Mac `NSEvent.keyCode`（kVK_*，ANSI 布局）→ USB HID 键盘 usage。
    /// 修饰键（Shift/Control/Option/Command）返回 nil，由 modifier 字节处理。
    public static func hidUsage(forMacKeyCode code: UInt16) -> UInt8? {
        switch code {
        // 字母 A-Z
        case 0: return 0x04  // A
        case 11: return 0x05 // B
        case 8: return 0x06  // C
        case 2: return 0x07  // D
        case 14: return 0x08 // E
        case 3: return 0x09  // F
        case 5: return 0x0A  // G
        case 4: return 0x0B  // H
        case 34: return 0x0C // I
        case 38: return 0x0D // J
        case 40: return 0x0E // K
        case 37: return 0x0F // L
        case 46: return 0x10 // M
        case 45: return 0x11 // N
        case 31: return 0x12 // O
        case 35: return 0x13 // P
        case 12: return 0x14 // Q
        case 15: return 0x15 // R
        case 1: return 0x16  // S
        case 17: return 0x17 // T
        case 32: return 0x18 // U
        case 9: return 0x19  // V
        case 13: return 0x1A // W
        case 7: return 0x1B  // X
        case 16: return 0x1C // Y
        case 6: return 0x1D  // Z
        // 数字 1-0
        case 18: return 0x1E // 1
        case 19: return 0x1F // 2
        case 20: return 0x20 // 3
        case 21: return 0x21 // 4
        case 23: return 0x22 // 5
        case 22: return 0x23 // 6
        case 26: return 0x24 // 7
        case 28: return 0x25 // 8
        case 25: return 0x26 // 9
        case 29: return 0x27 // 0
        // 功能/符号键
        case 36: return 0x28 // Return
        case 53: return 0x29 // Escape
        case 51: return 0x2A // Delete（退格）
        case 48: return 0x2B // Tab
        case 49: return 0x2C // Space
        case 27: return 0x2D // -
        case 24: return 0x2E // =
        case 33: return 0x2F // [
        case 30: return 0x30 // ]
        case 42: return 0x31 // backslash
        case 41: return 0x33 // ;
        case 39: return 0x34 // '
        case 50: return 0x35 // `
        case 43: return 0x36 // ,
        case 47: return 0x37 // .
        case 44: return 0x38 // /
        case 57: return 0x39 // CapsLock
        // F1-F12
        case 122: return 0x3A
        case 120: return 0x3B
        case 99: return 0x3C
        case 118: return 0x3D
        case 96: return 0x3E
        case 97: return 0x3F
        case 98: return 0x40
        case 100: return 0x41
        case 101: return 0x42
        case 109: return 0x43
        case 103: return 0x44
        case 111: return 0x45
        // 导航键
        case 115: return 0x4A // Home
        case 116: return 0x4B // Page Up
        case 117: return 0x4C // Forward Delete
        case 119: return 0x4D // End
        case 121: return 0x4E // Page Down
        case 124: return 0x4F // Right
        case 123: return 0x50 // Left
        case 125: return 0x51 // Down
        case 126: return 0x52 // Up
        default: return nil
        }
    }

    /// 标准 HID 键盘报告描述符（scrcpy `SC_HID_KEYBOARD_REPORT_DESC`），8 字节输入报告 + 1 字节 LED 输出报告。
    public static let keyboardReportDescriptor: [UInt8] = [
        0x05, 0x01, // Usage Page (Generic Desktop)
        0x09, 0x06, // Usage (Keyboard)
        0xA1, 0x01, // Collection (Application)
        0x05, 0x07, // Usage Page (Key Codes)
        0x19, 0xE0, // Usage Minimum (224)
        0x29, 0xE7, // Usage Maximum (231)
        0x15, 0x00, // Logical Minimum (0)
        0x25, 0x01, // Logical Maximum (1)
        0x75, 0x01, // Report Size (1)
        0x95, 0x08, // Report Count (8)
        0x81, 0x02, // Input (Data, Variable, Absolute): Modifier byte
        0x75, 0x08, // Report Size (8)
        0x95, 0x01, // Report Count (1)
        0x81, 0x01, // Input (Constant): Reserved byte
        0x05, 0x08, // Usage Page (LEDs)
        0x19, 0x01, // Usage Minimum (1)
        0x29, 0x05, // Usage Maximum (5)
        0x75, 0x01, // Report Size (1)
        0x95, 0x05, // Report Count (5)
        0x91, 0x02, // Output (Data, Variable, Absolute): LED report
        0x75, 0x03, // Report Size (3)
        0x95, 0x01, // Report Count (1)
        0x91, 0x01, // Output (Constant): LED padding
        0x05, 0x07, // Usage Page (Key Codes)
        0x19, 0x00, // Usage Minimum (0)
        0x29, 0x65, // Usage Maximum (101)
        0x15, 0x00, // Logical Minimum (0)
        0x25, 0x65, // Logical Maximum (101)
        0x75, 0x08, // Report Size (8)
        0x95, 0x06, // Report Count (6)
        0x81, 0x00, // Input (Data, Array): Keys
        0xC0,       // End Collection
    ]
}
