import Testing
@testable import AndroidMirrorCore

@Suite struct HidKeyboardTests {
    @Test func pressGeneratesReport() {
        var kb = HidKeyboard()
        kb.press(0x04) // A
        #expect(kb.report(modifiers: 0) == [0, 0, 0x04, 0, 0, 0, 0, 0])
    }

    @Test func modifierByte() {
        var kb = HidKeyboard()
        kb.press(0x04) // A
        // modifiers 字节落在 report[0]
        #expect(kb.report(modifiers: 0x02)[0] == 0x02)
    }

    @Test func multipleKeys() {
        var kb = HidKeyboard()
        kb.press(0x04) // A
        kb.press(0x05) // B
        #expect(kb.report(modifiers: 0) == [0, 0, 0x04, 0x05, 0, 0, 0, 0])
    }

    @Test func release() {
        var kb = HidKeyboard()
        kb.press(0x04) // A
        kb.press(0x05) // B
        kb.release(0x04)
        #expect(kb.report(modifiers: 0) == [0, 0, 0x05, 0, 0, 0, 0, 0])
    }

    @Test func pressDedup() {
        var kb = HidKeyboard()
        kb.press(0x04)
        kb.press(0x04) // 重复按下不应重复计数
        #expect(kb.report(modifiers: 0) == [0, 0, 0x04, 0, 0, 0, 0, 0])
    }

    @Test func maxSixKeys() {
        var kb = HidKeyboard()
        for u: UInt8 in 0x04...0x09 {
            kb.press(u)
        }
        kb.press(0x0A) // 第 7 个键，超出 6 键限制应被忽略
        let report = kb.report(modifiers: 0)
        #expect(Array(report[2...]) == [0x04, 0x05, 0x06, 0x07, 0x08, 0x09])
    }

    @Test func releaseAllClearsKeys() {
        var kb = HidKeyboard()
        kb.press(0x04)
        kb.press(0x05)
        #expect(kb.hasPressedKeys)
        kb.releaseAll()
        #expect(!kb.hasPressedKeys)
        #expect(kb.report(modifiers: 0) == [UInt8](repeating: 0, count: 8))
    }
}
