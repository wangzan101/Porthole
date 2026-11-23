#if canImport(XCTest)
import XCTest
@testable import AndroidMirrorCore

final class KeycodeMapTests: XCTestCase {
    func testStandardMappings() {
        XCTAssertEqual(KeycodeMap.androidKeycode(forMacKeyCode: 36), 66)  // Return → ENTER
        XCTAssertEqual(KeycodeMap.androidKeycode(forMacKeyCode: 51), 67)  // Delete → DEL(退格)
        XCTAssertEqual(KeycodeMap.androidKeycode(forMacKeyCode: 123), 21) // Left → DPAD_LEFT
        XCTAssertEqual(KeycodeMap.androidKeycode(forMacKeyCode: 124), 22) // Right → DPAD_RIGHT
        XCTAssertEqual(KeycodeMap.androidKeycode(forMacKeyCode: 125), 20) // Down → DPAD_DOWN
        XCTAssertEqual(KeycodeMap.androidKeycode(forMacKeyCode: 126), 19) // Up → DPAD_UP
        XCTAssertEqual(KeycodeMap.androidKeycode(forMacKeyCode: 48), 61)  // Tab → TAB
        XCTAssertEqual(KeycodeMap.androidKeycode(forMacKeyCode: 53), 111) // Escape → ESCAPE
        XCTAssertEqual(KeycodeMap.androidKeycode(forMacKeyCode: 115), 122) // Home → MOVE_HOME
        XCTAssertEqual(KeycodeMap.androidKeycode(forMacKeyCode: 119), 123) // End → MOVE_END
        XCTAssertEqual(KeycodeMap.androidKeycode(forMacKeyCode: 116), 92)  // Page Up → PAGE_UP
        XCTAssertEqual(KeycodeMap.androidKeycode(forMacKeyCode: 121), 93)  // Page Down → PAGE_DOWN
        XCTAssertEqual(KeycodeMap.androidKeycode(forMacKeyCode: 117), 112) // Forward Delete → FORWARD_DEL
        XCTAssertEqual(KeycodeMap.androidKeycode(forMacKeyCode: 49), 62)   // Space → SPACE
    }

    func testUnknownKeycodeReturnsNil() {
        // 可打印字符（如 's'=1）不走 keycode，走 INJECT_TEXT，故返回 nil。
        XCTAssertNil(KeycodeMap.androidKeycode(forMacKeyCode: 1))
    }

    func testNavigationConstants() {
        XCTAssertEqual(KeycodeMap.home, 3)
        XCTAssertEqual(KeycodeMap.back, 4)
        XCTAssertEqual(KeycodeMap.appSwitch, 187)
        XCTAssertEqual(KeycodeMap.volumeUp, 24)
        XCTAssertEqual(KeycodeMap.volumeDown, 25)
        XCTAssertEqual(KeycodeMap.power, 26)
    }

    func testCharKeycodeDigits() {
        XCTAssertEqual(KeycodeMap.charKeycode(for: "0")?.keycode, 7)
        XCTAssertEqual(KeycodeMap.charKeycode(for: "9")?.keycode, 16)
        XCTAssertEqual(KeycodeMap.charKeycode(for: "5")?.keycode, 12)
        XCTAssertEqual(KeycodeMap.charKeycode(for: "5")?.metastate, 0)
    }

    func testCharKeycodeLowercase() {
        XCTAssertEqual(KeycodeMap.charKeycode(for: "a")?.keycode, 29)
        XCTAssertEqual(KeycodeMap.charKeycode(for: "z")?.keycode, 54)
        XCTAssertEqual(KeycodeMap.charKeycode(for: "a")?.metastate, 0)
    }

    func testCharKeycodeUppercaseShift() {
        let a = KeycodeMap.charKeycode(for: "A")
        XCTAssertEqual(a?.keycode, 29)
        XCTAssertEqual(a?.metastate, 1) // META_SHIFT_ON
    }

    func testCharKeycodeSpace() {
        XCTAssertEqual(KeycodeMap.charKeycode(for: " ")?.keycode, 62)
    }

    func testCharKeycodeUnmapped() {
        XCTAssertNil(KeycodeMap.charKeycode(for: "@"))
        XCTAssertNil(KeycodeMap.charKeycode(for: "你"))
        XCTAssertNil(KeycodeMap.charKeycode(for: "!"))
    }
}
#endif
