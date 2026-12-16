import Testing
@testable import PortholeCore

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

    // MARK: - 手机屏幕开关

    @Test func setDisplayPower() {
        #expect(ControlMessage.setDisplayPower(on: false) == [10, 0])
        #expect(ControlMessage.setDisplayPower(on: true) == [10, 1])
    }

    @Test func setClipboardEmpty() {
        let msg = ControlMessage.setClipboard(sequence: 0, text: "", paste: false)
        #expect(msg == [9, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0])
    }

    // MARK: - 触摸注入

    @Test func touchGenericFingerAndMousePointerIds() {
        let down = ControlMessage.touch(
            action: 0,
            x: 100,
            y: 200,
            width: 1080,
            height: 2400,
            actionButton: 0,
            buttons: 0,
            pointerId: ControlMessage.pointerIdGenericFinger
        )
        #expect(down.count == 32)
        #expect(down[0] == 2)
        #expect(down[1] == 0)
        #expect(Binary.readU64be(down, 2) == UInt64.max - 1)
        #expect(Binary.readU16be(down, 22) == 0xFFFF)

        let up = ControlMessage.touch(
            action: 1,
            x: 100,
            y: 200,
            width: 1080,
            height: 2400,
            actionButton: 0,
            buttons: 0
        )
        #expect(Binary.readU64be(up, 2) == UInt64.max)
        #expect(Binary.readU16be(up, 22) == 0)
    }
}
