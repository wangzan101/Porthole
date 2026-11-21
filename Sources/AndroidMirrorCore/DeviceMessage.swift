import Foundation

/// scrcpy server → client 设备消息解析（control socket 反向）。
/// 每种消息类型有独立格式，都以 1 字节 type 开头。
public enum DeviceMessage {
    public enum Kind: Equatable {
        case clipboard(String)
        case ackClipboard(UInt64)
        case uhidOutput(id: UInt16, data: [UInt8])
    }

    /// 从缓冲区 `offset` 处解析一条消息，返回 `(kind, 消费字节数)`；缓冲区不足或未知类型返回 nil。
    public static func parse(_ buffer: [UInt8], from offset: Int = 0) -> (kind: Kind, consumed: Int)? {
        guard offset < buffer.count else { return nil }
        let type = buffer[offset]
        switch type {
        case 0: // CLIPBOARD: [0][text_len u32be][text utf8]
            guard offset + 5 <= buffer.count else { return nil }
            let len = Int(Binary.readU32be(buffer, offset + 1))
            guard offset + 5 + len <= buffer.count else { return nil }
            let text = String(bytes: buffer[(offset + 5)..<(offset + 5 + len)], encoding: .utf8) ?? ""
            return (.clipboard(text), 5 + len)
        case 1: // ACK_CLIPBOARD: [1][sequence u64be]，固定 9 字节
            guard offset + 9 <= buffer.count else { return nil }
            return (.ackClipboard(Binary.readU64be(buffer, offset + 1)), 9)
        case 2: // UHID_OUTPUT: [2][id u16be][size u16be][data]
            guard offset + 5 <= buffer.count else { return nil }
            let id = Binary.readU16be(buffer, offset + 1)
            let size = Int(Binary.readU16be(buffer, offset + 3))
            guard offset + 5 + size <= buffer.count else { return nil }
            return (.uhidOutput(id: id, data: Array(buffer[(offset + 5)..<(offset + 5 + size)])), 5 + size)
        default:
            return nil
        }
    }
}
