import Testing
@testable import AndroidMirrorCore

@Suite struct ControlMessageTests {
    // MARK: - INJECT_KEYCODE

    @Test func keycodeDown() {
        let msg = ControlMessage.keycode(action: 0, keycode: 66, repeatCount: 0, metastate: 0)
        #expect(msg.count == 14)
        #expect(msg[0] == 0) // type = INJECT_KEYCODE
        #expect(msg[1] == 0) // action = DOWN
        // keycode u32be @2..5
        #expect(msg[2] == 0)
        #expect(msg[3] == 0)
        #expect(msg[4] == 0)
        #expect(msg[5] == 66)
        // repeat @6..9 = 0，metastate @10..13 = 0
        for i in 6...13 { #expect(msg[i] == 0) }
    }

    @Test func keycodeUpWithMetastate() {
        let msg = ControlMessage.keycode(action: 1, keycode: 24, repeatCount: 0, metastate: 1)
        #expect(msg[1] == 1) // action = UP
        #expect(msg[5] == 24)
        #expect(msg[10] == 0)
        #expect(msg[11] == 0)
        #expect(msg[12] == 0)
        #expect(msg[13] == 1) // metastate 低位
    }

    @Test func keycodeLargeValueBigEndian() {
        // APP_SWITCH = 187，验证非零高位字节按大端落位。
        let msg = ControlMessage.keycode(action: 0, keycode: 187, repeatCount: 0, metastate: 0)
        #expect(msg[2] == 0)
        #expect(msg[3] == 0)
        #expect(msg[4] == 0)
        #expect(msg[5] == 187)
    }

    // MARK: - INJECT_TEXT

    @Test func textAscii() {
        let msg = ControlMessage.text("hi")
        #expect(msg[0] == 1) // type = INJECT_TEXT
        #expect(Binary.readU32be(msg, 1) == 2)
        #expect(msg[5] == 0x68) // 'h'
        #expect(msg[6] == 0x69) // 'i'
        #expect(msg.count == 1 + 4 + 2)
    }

    @Test func textUTF8Length() {
        let msg = ControlMessage.text("你好")
        #expect(msg.count == 1 + 4 + 6) // 两个中文字符各 3 字节
        #expect(Binary.readU32be(msg, 1) == 6)
        #expect(msg[5] == 0xE4)
        #expect(msg[6] == 0xBD)
        #expect(msg[7] == 0xA0) // '你'
        #expect(msg[8] == 0xE5)
        #expect(msg[9] == 0xA5)
        #expect(msg[10] == 0xBD) // '好'
    }

    @Test func textEmpty() {
        let msg = ControlMessage.text("")
        #expect(msg.count == 1 + 4)
        #expect(Binary.readU32be(msg, 1) == 0)
    }

    // MARK: - 分片（单条 ≤300 字节 UTF-8，不切断多字节字符）

    @Test func splitTextUnderLimit() {
        let s = String(repeating: "a", count: 300)
        #expect(ControlMessage.splitText(s) == [s])
    }

    @Test func splitTextEmpty() {
        #expect(ControlMessage.splitText("") == [])
    }

    @Test func splitTextOverLimit() {
        let s = String(repeating: "a", count: 301)
        let parts = ControlMessage.splitText(s)
        #expect(parts.count == 2)
        #expect(parts[0].utf8.count == 300)
        #expect(parts[1].utf8.count == 1)
    }

    @Test func splitTextDoesNotCutMultibyteChar() {
        // 100 个「你」= 300 字节，再追加一个 'a' 应落入下一分片，而不是切断某个字符。
        let s = String(repeating: "你", count: 100) + "a"
        let parts = ControlMessage.splitText(s)
        #expect(parts.count == 2)
        #expect(parts[0] == String(repeating: "你", count: 100))
        #expect(parts[0].utf8.count == 300)
        #expect(parts[1] == "a")
    }

    // MARK: - UHID

    @Test func uhidCreate() {
        let desc: [UInt8] = [0x05, 0x01, 0xC0]
        let msg = ControlMessage.uhidCreate(id: 1, vendorId: 0x1234, productId: 0x5678, reportDesc: desc)
        #expect(msg[0] == 12) // type = UHID_CREATE
        #expect(Binary.readU16be(msg, 1) == 1)     // id
        #expect(Binary.readU16be(msg, 3) == 0x1234) // vendor_id
        #expect(Binary.readU16be(msg, 5) == 0x5678) // product_id
        #expect(msg[7] == 0)                        // name 长度 = 0
        #expect(Binary.readU16be(msg, 8) == 3)      // report_desc_size
        #expect(Array(msg[10...]) == desc)
        #expect(msg.count == 10 + 3)
    }

    @Test func uhidInput() {
        let data: [UInt8] = [0, 0, 0x04, 0, 0, 0, 0, 0]
        let msg = ControlMessage.uhidInput(id: 1, data: data)
        #expect(msg[0] == 13) // type = UHID_INPUT
        #expect(Binary.readU16be(msg, 1) == 1)
        #expect(Binary.readU16be(msg, 3) == 8)
        #expect(Array(msg[5...]) == data)
        #expect(msg.count == 5 + 8)
    }

    // MARK: - 剪贴板

    @Test func getClipboard() {
        #expect(ControlMessage.getClipboard(copyKey: 0) == [8, 0]) // NONE
        #expect(ControlMessage.getClipboard(copyKey: 1) == [8, 1]) // COPY
        #expect(ControlMessage.getClipboard(copyKey: 2) == [8, 2]) // CUT
    }

    @Test func setClipboard() {
        // [9][sequence u64be][paste 1B][len u32be][text]
        let msg = ControlMessage.setClipboard(sequence: 1, text: "hi", paste: false)
        #expect(msg == [9, 0, 0, 0, 0, 0, 0, 0, 1, 0, 0, 0, 0, 2, 0x68, 0x69])
    }

    @Test func setClipboardPaste() {
        let msg = ControlMessage.setClipboard(sequence: 2, text: "A", paste: true)
        #expect(msg == [9, 0, 0, 0, 0, 0, 0, 0, 2, 1, 0, 0, 0, 1, 0x41])
    }

    @Test func setClipboardEmpty() {
        let msg = ControlMessage.setClipboard(sequence: 0, text: "", paste: false)
        #expect(msg == [9, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0])
    }
}
