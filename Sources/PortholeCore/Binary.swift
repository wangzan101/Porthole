/// 大端字节序读写，及 scrcpy 控制协议定点数编码。
public enum Binary {
    public static func readU16be(_ b: [UInt8], _ off: Int) -> UInt16 {
        UInt16(b[off]) << 8 | UInt16(b[off + 1])
    }

    public static func readU32be(_ b: [UInt8], _ off: Int) -> UInt32 {
        UInt32(b[off]) << 24
            | UInt32(b[off + 1]) << 16
            | UInt32(b[off + 2]) << 8
            | UInt32(b[off + 3])
    }

    public static func readU64be(_ b: [UInt8], _ off: Int) -> UInt64 {
        UInt64(b[off]) << 56
            | UInt64(b[off + 1]) << 48
            | UInt64(b[off + 2]) << 40
            | UInt64(b[off + 3]) << 32
            | UInt64(b[off + 4]) << 24
            | UInt64(b[off + 5]) << 16
            | UInt64(b[off + 6]) << 8
            | UInt64(b[off + 7])
    }

    public static func writeU16be(_ buf: inout [UInt8], _ off: Int, _ v: UInt16) {
        buf[off] = UInt8((v >> 8) & 0xFF)
        buf[off + 1] = UInt8(v & 0xFF)
    }

    public static func writeU32be(_ buf: inout [UInt8], _ off: Int, _ v: UInt32) {
        buf[off] = UInt8((v >> 24) & 0xFF)
        buf[off + 1] = UInt8((v >> 16) & 0xFF)
        buf[off + 2] = UInt8((v >> 8) & 0xFF)
        buf[off + 3] = UInt8(v & 0xFF)
    }

    public static func writeU64be(_ buf: inout [UInt8], _ off: Int, _ v: UInt64) {
        buf[off] = UInt8((v >> 56) & 0xFF)
        buf[off + 1] = UInt8((v >> 48) & 0xFF)
        buf[off + 2] = UInt8((v >> 40) & 0xFF)
        buf[off + 3] = UInt8((v >> 32) & 0xFF)
        buf[off + 4] = UInt8((v >> 24) & 0xFF)
        buf[off + 5] = UInt8((v >> 16) & 0xFF)
        buf[off + 6] = UInt8((v >> 8) & 0xFF)
        buf[off + 7] = UInt8(v & 0xFF)
    }

    /// 定点数：float `[-1, 1]` → `Int16(c * 32767)`，大端写入。
    public static func writeI16fp(_ buf: inout [UInt8], _ off: Int, _ f: Float) {
        let v = Int16(f * 32767.0)
        writeU16be(&buf, off, UInt16(bitPattern: v))
    }
}
