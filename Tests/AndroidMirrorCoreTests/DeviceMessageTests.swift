import Testing
@testable import AndroidMirrorCore

@Suite struct DeviceMessageTests {
    @Test func parseClipboard() {
        // [0][len u32be=3]["hi!"]
        let bytes: [UInt8] = [0, 0, 0, 0, 3, 0x68, 0x69, 0x21]
        let (kind, consumed) = DeviceMessage.parse(bytes)!
        #expect(kind == .clipboard("hi!"))
        #expect(consumed == 8)
    }

    @Test func parseClipboardUTF8() {
        // "你好" = 6 字节
        let text = Array("你好".utf8)
        var bytes: [UInt8] = [0, 0, 0, 0, 6]
        bytes.append(contentsOf: text)
        let (kind, _) = DeviceMessage.parse(bytes)!
        #expect(kind == .clipboard("你好"))
    }

    @Test func parseClipboardEmpty() {
        let bytes: [UInt8] = [0, 0, 0, 0, 0]
        let (kind, consumed) = DeviceMessage.parse(bytes)!
        #expect(kind == .clipboard(""))
        #expect(consumed == 5)
    }

    @Test func parseAckClipboard() {
        // [1][sequence u64be=7] 固定 9 字节
        let bytes: [UInt8] = [1, 0, 0, 0, 0, 0, 0, 0, 7]
        let (kind, consumed) = DeviceMessage.parse(bytes)!
        #expect(kind == .ackClipboard(7))
        #expect(consumed == 9)
    }

    @Test func parseUhidOutput() {
        // [2][id u16be=1][size u16be=2][0xAA,0xBB]
        let bytes: [UInt8] = [2, 0, 1, 0, 2, 0xAA, 0xBB]
        let (kind, consumed) = DeviceMessage.parse(bytes)!
        #expect(kind == .uhidOutput(id: 1, data: [0xAA, 0xBB]))
        #expect(consumed == 7)
    }

    @Test func parseIncompleteClipboard() {
        // 声称 10 字节，但 payload 只有 1 字节
        let bytes: [UInt8] = [0, 0, 0, 0, 10, 0x41]
        #expect(DeviceMessage.parse(bytes) == nil)
    }

    @Test func parseIncompleteAck() {
        #expect(DeviceMessage.parse([1, 0, 0, 0]) == nil)
    }

    @Test func parseUnknownType() {
        #expect(DeviceMessage.parse([99, 0, 0, 0, 0]) == nil)
    }

    @Test func parseFromOffset() {
        // 两条消息连在一起，从 offset 5 解析第二条
        var bytes: [UInt8] = [0, 0, 0, 0, 1, 0x41] // clipboard "A"
        bytes.append(contentsOf: [1, 0, 0, 0, 0, 0, 0, 0, 9]) // ack seq=9
        let (kind, consumed) = DeviceMessage.parse(bytes, from: 6)!
        #expect(kind == .ackClipboard(9))
        #expect(consumed == 9)
    }
}
