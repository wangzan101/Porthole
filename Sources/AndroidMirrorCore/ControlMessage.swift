import Foundation

/// scrcpy 控制协议消息编码（大端）。
public enum ControlMessage {
    /// touch（type=2，32 字节）：`[type][action][pointer_id×8][x,y,w,h][pressure][action_button][buttons]`。
    public static func touch(action: UInt8, x: UInt32, y: UInt32, width: UInt16, height: UInt16, actionButton: UInt32, buttons: UInt32) -> [UInt8] {
        var buf = [UInt8](repeating: 0, count: 32)
        buf[0] = 2
        buf[1] = action
        Binary.writeU64be(&buf, 2, UInt64.max) // pointer_id：鼠标用 UInt64.max
        Binary.writeU32be(&buf, 10, x)
        Binary.writeU32be(&buf, 14, y)
        Binary.writeU16be(&buf, 18, width)
        Binary.writeU16be(&buf, 20, height)
        Binary.writeU16be(&buf, 22, 0xFFFF) // pressure
        Binary.writeU32be(&buf, 24, actionButton)
        Binary.writeU32be(&buf, 28, buttons)
        return buf
    }

    /// scroll（type=3，21 字节）：`[type][x,y,w,h][hscroll i16fp][vscroll i16fp][buttons]`。
    /// 参数序为 (vscroll, hscroll)，线上字节序为 hscroll@13、vscroll@15。
    public static func scroll(x: UInt32, y: UInt32, width: UInt16, height: UInt16, vscroll: Float, hscroll: Float) -> [UInt8] {
        var buf = [UInt8](repeating: 0, count: 21)
        buf[0] = 3
        Binary.writeU32be(&buf, 1, x)
        Binary.writeU32be(&buf, 5, y)
        Binary.writeU16be(&buf, 9, width)
        Binary.writeU16be(&buf, 11, height)
        Binary.writeI16fp(&buf, 13, hscroll)
        Binary.writeI16fp(&buf, 15, vscroll)
        Binary.writeU32be(&buf, 17, 0) // buttons
        return buf
    }

    /// 唤醒屏（type=4，2 字节）：`[type][action]`。
    public static func screenWake(action: UInt8) -> [UInt8] {
        [4, action]
    }
}
