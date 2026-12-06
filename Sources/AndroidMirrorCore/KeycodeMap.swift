import Foundation

/// Android 导航键 AKEYCODE 常量（值取自 scrcpy `app/src/android/keycodes.h`），经 INJECT_KEYCODE 发送。
/// 普通键盘输入走 UHID 物理键盘（见 `HidKeymap`），不经过这里。
public enum KeycodeMap {
    public static let home: UInt32 = 3
    public static let back: UInt32 = 4
    public static let appSwitch: UInt32 = 187
}
