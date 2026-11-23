#if canImport(XCTest)
import XCTest
@testable import AndroidMirrorCore

final class HidKeyboardTests: XCTestCase {
    func testPressGeneratesReport() {
        var kb = HidKeyboard()
        kb.press(0x04) // A
        XCTAssertEqual(kb.report(modifiers: 0), [0, 0, 0x04, 0, 0, 0, 0, 0])
    }

    func testModifierByte() {
        var kb = HidKeyboard()
        kb.press(0x04) // A
        // modifiers 字节落在 report[0]
        XCTAssertEqual(kb.report(modifiers: 0x02)[0], 0x02)
    }

    func testMultipleKeys() {
        var kb = HidKeyboard()
        kb.press(0x04) // A
        kb.press(0x05) // B
        XCTAssertEqual(kb.report(modifiers: 0), [0, 0, 0x04, 0x05, 0, 0, 0, 0])
    }

    func testRelease() {
        var kb = HidKeyboard()
        kb.press(0x04) // A
        kb.press(0x05) // B
        kb.release(0x04)
        XCTAssertEqual(kb.report(modifiers: 0), [0, 0, 0x05, 0, 0, 0, 0, 0])
    }

    func testPressDedup() {
        var kb = HidKeyboard()
        kb.press(0x04)
        kb.press(0x04) // 重复按下不应重复计数
        XCTAssertEqual(kb.report(modifiers: 0), [0, 0, 0x04, 0, 0, 0, 0, 0])
    }

    func testMaxSixKeys() {
        var kb = HidKeyboard()
        for u: UInt8 in 0x04...0x09 {
            kb.press(u)
        }
        kb.press(0x0A) // 第 7 个键，超出 6 键限制应被忽略
        let report = kb.report(modifiers: 0)
        XCTAssertEqual(Array(report[2...]), [0x04, 0x05, 0x06, 0x07, 0x08, 0x09])
    }
}
#endif
