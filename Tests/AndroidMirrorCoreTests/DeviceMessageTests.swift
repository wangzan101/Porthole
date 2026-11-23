#if canImport(XCTest)
import XCTest
@testable import AndroidMirrorCore

final class DeviceMessageTests: XCTestCase {
    func testParseClipboard() {
        // [0][len u32be=3]["hi!"]
        let bytes: [UInt8] = [0, 0, 0, 0, 3, 0x68, 0x69, 0x21]
        let (kind, consumed) = DeviceMessage.parse(bytes)!
        XCTAssertEqual(kind, .clipboard("hi!"))
        XCTAssertEqual(consumed, 8)
    }

    func testParseClipboardUTF8() {
        // "你好" = 6 字节
        let text = Array("你好".utf8)
        var bytes: [UInt8] = [0, 0, 0, 0, 6]
        bytes.append(contentsOf: text)
        let (kind, _) = DeviceMessage.parse(bytes)!
        XCTAssertEqual(kind, .clipboard("你好"))
    }

    func testParseClipboardEmpty() {
        let bytes: [UInt8] = [0, 0, 0, 0, 0]
        let (kind, consumed) = DeviceMessage.parse(bytes)!
        XCTAssertEqual(kind, .clipboard(""))
        XCTAssertEqual(consumed, 5)
    }

    func testParseAckClipboard() {
        // [1][sequence u64be=7] 固定 9 字节
        let bytes: [UInt8] = [1, 0, 0, 0, 0, 0, 0, 0, 7]
        let (kind, consumed) = DeviceMessage.parse(bytes)!
        XCTAssertEqual(kind, .ackClipboard(7))
        XCTAssertEqual(consumed, 9)
    }

    func testParseUhidOutput() {
        // [2][id u16be=1][size u16be=2][0xAA,0xBB]
        let bytes: [UInt8] = [2, 0, 1, 0, 2, 0xAA, 0xBB]
        let (kind, consumed) = DeviceMessage.parse(bytes)!
        XCTAssertEqual(kind, .uhidOutput(id: 1, data: [0xAA, 0xBB]))
        XCTAssertEqual(consumed, 7)
    }

    func testParseIncompleteClipboard() {
        // 声称 10 字节，但 payload 只有 1 字节
        let bytes: [UInt8] = [0, 0, 0, 0, 10, 0x41]
        XCTAssertNil(DeviceMessage.parse(bytes))
    }

    func testParseIncompleteAck() {
        XCTAssertNil(DeviceMessage.parse([1, 0, 0, 0]))
    }

    func testParseUnknownType() {
        XCTAssertNil(DeviceMessage.parse([99, 0, 0, 0, 0]))
    }

    func testParseFromOffset() {
        // 两条消息连在一起，从 offset 5 解析第二条
        var bytes: [UInt8] = [0, 0, 0, 0, 1, 0x41] // clipboard "A"
        bytes.append(contentsOf: [1, 0, 0, 0, 0, 0, 0, 0, 9]) // ack seq=9
        let (kind, consumed) = DeviceMessage.parse(bytes, from: 6)!
        XCTAssertEqual(kind, .ackClipboard(9))
        XCTAssertEqual(consumed, 9)
    }
}
#endif
