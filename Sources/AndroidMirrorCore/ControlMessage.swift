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

    /// 单条 INJECT_TEXT 消息的 UTF-8 字节上限（scrcpy `SC_CONTROL_MSG_INJECT_TEXT_MAX_LENGTH`）。
    public static let injectTextMaxBytes = 300

    /// 注入按键（type=0，14 字节）：`[type][action u8][keycode u32be][repeat u32be][metastate u32be]`。
    /// - Parameters:
    ///   - action: 0=DOWN，1=UP。
    ///   - keycode: Android AKEYCODE（见 `KeycodeMap`）。
    ///   - repeatCount: 按键重复次数（普通按键 0）。
    ///   - metastate: 修饰键位掩码（普通按键 0）。
    public static func keycode(action: UInt8, keycode: UInt32, repeatCount: UInt32 = 0, metastate: UInt32 = 0) -> [UInt8] {
        var buf = [UInt8](repeating: 0, count: 14)
        buf[0] = 0
        buf[1] = action
        Binary.writeU32be(&buf, 2, keycode)
        Binary.writeU32be(&buf, 6, repeatCount)
        Binary.writeU32be(&buf, 10, metastate)
        return buf
    }

    /// 注入文本（type=1）：`[type][长度 u32be][UTF-8 文本]`。
    /// 单条上限 300 字节 UTF-8；更长请先用 `splitText` 分片再逐条发送。
    public static func text(_ s: String) -> [UInt8] {
        let bytes = Array(s.utf8)
        var buf = [UInt8](repeating: 0, count: 1 + 4 + bytes.count)
        buf[0] = 1
        Binary.writeU32be(&buf, 1, UInt32(bytes.count))
        buf.replaceSubrange(5..<buf.count, with: bytes)
        return buf
    }

    /// 按 UTF-8 字节数把文本切成 ≤`maxBytes` 的片段，不切断多字节字符（按 `Character` 边界）。
    /// 供超长文本注入时逐条发送 `text`。
    public static func splitText(_ s: String, maxBytes: Int = injectTextMaxBytes) -> [String] {
        guard !s.isEmpty else { return [] }
        var parts: [String] = []
        var start = s.startIndex
        while start < s.endIndex {
            var end = start
            var bytes = 0
            while end < s.endIndex {
                let chBytes = String(s[end]).utf8.count
                if bytes + chBytes > maxBytes { break }
                bytes += chBytes
                end = s.index(after: end)
            }
            if end == start { end = s.index(after: start) } // 保险：单个超长字符也强制前进
            parts.append(String(s[start..<end]))
            start = end
        }
        return parts
    }

    /// 创建 UHID 键盘设备（type=12）：`[type][id u16][vendor u16][product u16][name len 1B][report_desc_size u16][report_desc]`。
    /// name 固定为空（长度 0）。
    public static func uhidCreate(id: UInt16, vendorId: UInt16, productId: UInt16, reportDesc: [UInt8]) -> [UInt8] {
        var buf = [UInt8](repeating: 0, count: 10 + reportDesc.count)
        buf[0] = 12
        Binary.writeU16be(&buf, 1, id)
        Binary.writeU16be(&buf, 3, vendorId)
        Binary.writeU16be(&buf, 5, productId)
        buf[7] = 0 // name 长度
        Binary.writeU16be(&buf, 8, UInt16(reportDesc.count))
        buf.replaceSubrange(10..<buf.count, with: reportDesc)
        return buf
    }

    /// 发送 UHID 输入报告（type=13）：`[type][id u16][size u16][data]`。
    public static func uhidInput(id: UInt16, data: [UInt8]) -> [UInt8] {
        var buf = [UInt8](repeating: 0, count: 5 + data.count)
        buf[0] = 13
        Binary.writeU16be(&buf, 1, id)
        Binary.writeU16be(&buf, 3, UInt16(data.count))
        buf.replaceSubrange(5..<buf.count, with: data)
        return buf
    }

    /// 请求设备当前剪贴板（type=8）：`[type][copy_key]`。copy_key: 0=NONE, 1=COPY, 2=CUT。
    public static func getClipboard(copyKey: UInt8) -> [UInt8] {
        [8, copyKey]
    }

    /// 设置设备剪贴板（type=9）：`[type][sequence u64be][paste 1B][text_len u32be][text utf8]`。
    public static func setClipboard(sequence: UInt64, text: String, paste: Bool) -> [UInt8] {
        let bytes = Array(text.utf8)
        var buf = [UInt8](repeating: 0, count: 14 + bytes.count)
        buf[0] = 9
        Binary.writeU64be(&buf, 1, sequence)
        buf[9] = paste ? 1 : 0
        Binary.writeU32be(&buf, 10, UInt32(bytes.count))
        buf.replaceSubrange(14..<buf.count, with: bytes)
        return buf
    }
}
