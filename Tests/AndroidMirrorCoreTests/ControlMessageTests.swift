#if canImport(XCTest)
import XCTest
@testable import AndroidMirrorCore

final class ControlMessageTests: XCTestCase {
    // MARK: - INJECT_KEYCODE

    func testKeycodeDown() {
        let msg = ControlMessage.keycode(action: 0, keycode: 66, repeatCount: 0, metastate: 0)
        XCTAssertEqual(msg.count, 14)
        XCTAssertEqual(msg[0], 0) // type = INJECT_KEYCODE
        XCTAssertEqual(msg[1], 0) // action = DOWN
        // keycode u32be @2..5
        XCTAssertEqual(msg[2], 0)
        XCTAssertEqual(msg[3], 0)
        XCTAssertEqual(msg[4], 0)
        XCTAssertEqual(msg[5], 66)
        // repeat @6..9 = 0，metastate @10..13 = 0
        for i in 6...13 { XCTAssertEqual(msg[i], 0) }
    }

    func testKeycodeUpWithMetastate() {
        let msg = ControlMessage.keycode(action: 1, keycode: 24, repeatCount: 0, metastate: 1)
        XCTAssertEqual(msg[1], 1) // action = UP
        XCTAssertEqual(msg[5], 24)
        XCTAssertEqual(msg[10], 0)
        XCTAssertEqual(msg[11], 0)
        XCTAssertEqual(msg[12], 0)
        XCTAssertEqual(msg[13], 1) // metastate 低位
    }

    func testKeycodeLargeValueBigEndian() {
        // APP_SWITCH = 187，验证非零高位字节按大端落位。
        let msg = ControlMessage.keycode(action: 0, keycode: 187, repeatCount: 0, metastate: 0)
        XCTAssertEqual(msg[2], 0)
        XCTAssertEqual(msg[3], 0)
        XCTAssertEqual(msg[4], 0)
        XCTAssertEqual(msg[5], 187)
    }

    // MARK: - INJECT_TEXT

    func testTextAscii() {
        let msg = ControlMessage.text("hi")
        XCTAssertEqual(msg[0], 1) // type = INJECT_TEXT
        XCTAssertEqual(Binary.readU32be(msg, 1), 2)
        XCTAssertEqual(msg[5], 0x68) // 'h'
        XCTAssertEqual(msg[6], 0x69) // 'i'
        XCTAssertEqual(msg.count, 1 + 4 + 2)
    }

    func testTextUTF8Length() {
        let msg = ControlMessage.text("你好")
        XCTAssertEqual(msg.count, 1 + 4 + 6) // 两个中文字符各 3 字节
        XCTAssertEqual(Binary.readU32be(msg, 1), 6)
        XCTAssertEqual(msg[5], 0xE4)
        XCTAssertEqual(msg[6], 0xBD)
        XCTAssertEqual(msg[7], 0xA0) // '你'
        XCTAssertEqual(msg[8], 0xE5)
        XCTAssertEqual(msg[9], 0xA5)
        XCTAssertEqual(msg[10], 0xBD) // '好'
    }

    func testTextEmpty() {
        let msg = ControlMessage.text("")
        XCTAssertEqual(msg.count, 1 + 4)
        XCTAssertEqual(Binary.readU32be(msg, 1), 0)
    }

    // MARK: - 分片（单条 ≤300 字节 UTF-8，不切断多字节字符）

    func testSplitTextUnderLimit() {
        let s = String(repeating: "a", count: 300)
        XCTAssertEqual(ControlMessage.splitText(s), [s])
    }

    func testSplitTextEmpty() {
        XCTAssertEqual(ControlMessage.splitText(""), [])
    }

    func testSplitTextOverLimit() {
        let s = String(repeating: "a", count: 301)
        let parts = ControlMessage.splitText(s)
        XCTAssertEqual(parts.count, 2)
        XCTAssertEqual(parts[0].utf8.count, 300)
        XCTAssertEqual(parts[1].utf8.count, 1)
    }

    func testSplitTextDoesNotCutMultibyteChar() {
        // 100 个「你」= 300 字节，再追加一个 'a' 应落入下一分片，而不是切断某个字符。
        let s = String(repeating: "你", count: 100) + "a"
        let parts = ControlMessage.splitText(s)
        XCTAssertEqual(parts.count, 2)
        XCTAssertEqual(parts[0], String(repeating: "你", count: 100))
        XCTAssertEqual(parts[0].utf8.count, 300)
        XCTAssertEqual(parts[1], "a")
    }

    // MARK: - UHID

    func testUhidCreate() {
        let desc: [UInt8] = [0x05, 0x01, 0xC0]
        let msg = ControlMessage.uhidCreate(id: 1, vendorId: 0x1234, productId: 0x5678, reportDesc: desc)
        XCTAssertEqual(msg[0], 12) // type = UHID_CREATE
        XCTAssertEqual(Binary.readU16be(msg, 1), 1)     // id
        XCTAssertEqual(Binary.readU16be(msg, 3), 0x1234) // vendor_id
        XCTAssertEqual(Binary.readU16be(msg, 5), 0x5678) // product_id
        XCTAssertEqual(msg[7], 0)                        // name 长度 = 0
        XCTAssertEqual(Binary.readU16be(msg, 8), 3)      // report_desc_size
        XCTAssertEqual(Array(msg[10...]), desc)
        XCTAssertEqual(msg.count, 10 + 3)
    }

    func testUhidInput() {
        let data: [UInt8] = [0, 0, 0x04, 0, 0, 0, 0, 0]
        let msg = ControlMessage.uhidInput(id: 1, data: data)
        XCTAssertEqual(msg[0], 13) // type = UHID_INPUT
        XCTAssertEqual(Binary.readU16be(msg, 1), 1)
        XCTAssertEqual(Binary.readU16be(msg, 3), 8)
        XCTAssertEqual(Array(msg[5...]), data)
        XCTAssertEqual(msg.count, 5 + 8)
    }

    // MARK: - 剪贴板

    func testGetClipboard() {
        XCTAssertEqual(ControlMessage.getClipboard(copyKey: 0), [8, 0]) // NONE
        XCTAssertEqual(ControlMessage.getClipboard(copyKey: 1), [8, 1]) // COPY
        XCTAssertEqual(ControlMessage.getClipboard(copyKey: 2), [8, 2]) // CUT
    }

    func testSetClipboard() {
        // [9][sequence u64be][paste 1B][len u32be][text]
        let msg = ControlMessage.setClipboard(sequence: 1, text: "hi", paste: false)
        XCTAssertEqual(msg, [9, 0, 0, 0, 0, 0, 0, 0, 1, 0, 0, 0, 0, 2, 0x68, 0x69])
    }

    func testSetClipboardPaste() {
        let msg = ControlMessage.setClipboard(sequence: 2, text: "A", paste: true)
        XCTAssertEqual(msg, [9, 0, 0, 0, 0, 0, 0, 0, 2, 1, 0, 0, 0, 1, 0x41])
    }

    func testSetClipboardEmpty() {
        let msg = ControlMessage.setClipboard(sequence: 0, text: "", paste: false)
        XCTAssertEqual(msg, [9, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0])
    }
}
#endif
