import Testing
@testable import AndroidMirrorCore

@Suite struct KeycodeMapTests {
    @Test func standardMappings() {
        #expect(KeycodeMap.androidKeycode(forMacKeyCode: 36) == 66)  // Return → ENTER
        #expect(KeycodeMap.androidKeycode(forMacKeyCode: 51) == 67)  // Delete → DEL(退格)
        #expect(KeycodeMap.androidKeycode(forMacKeyCode: 123) == 21) // Left → DPAD_LEFT
        #expect(KeycodeMap.androidKeycode(forMacKeyCode: 124) == 22) // Right → DPAD_RIGHT
        #expect(KeycodeMap.androidKeycode(forMacKeyCode: 125) == 20) // Down → DPAD_DOWN
        #expect(KeycodeMap.androidKeycode(forMacKeyCode: 126) == 19) // Up → DPAD_UP
        #expect(KeycodeMap.androidKeycode(forMacKeyCode: 48) == 61)  // Tab → TAB
        #expect(KeycodeMap.androidKeycode(forMacKeyCode: 53) == 111) // Escape → ESCAPE
        #expect(KeycodeMap.androidKeycode(forMacKeyCode: 115) == 122) // Home → MOVE_HOME
        #expect(KeycodeMap.androidKeycode(forMacKeyCode: 119) == 123) // End → MOVE_END
        #expect(KeycodeMap.androidKeycode(forMacKeyCode: 116) == 92)  // Page Up → PAGE_UP
        #expect(KeycodeMap.androidKeycode(forMacKeyCode: 121) == 93)  // Page Down → PAGE_DOWN
        #expect(KeycodeMap.androidKeycode(forMacKeyCode: 117) == 112) // Forward Delete → FORWARD_DEL
        #expect(KeycodeMap.androidKeycode(forMacKeyCode: 49) == 62)   // Space → SPACE
    }

    @Test func unknownKeycodeReturnsNil() {
        // 可打印字符（如 's'=1）不走 keycode，走 INJECT_TEXT，故返回 nil。
        #expect(KeycodeMap.androidKeycode(forMacKeyCode: 1) == nil)
    }

    @Test func navigationConstants() {
        #expect(KeycodeMap.home == 3)
        #expect(KeycodeMap.back == 4)
        #expect(KeycodeMap.appSwitch == 187)
        #expect(KeycodeMap.volumeUp == 24)
        #expect(KeycodeMap.volumeDown == 25)
        #expect(KeycodeMap.power == 26)
    }

    @Test func charKeycodeDigits() {
        #expect(KeycodeMap.charKeycode(for: "0")?.keycode == 7)
        #expect(KeycodeMap.charKeycode(for: "9")?.keycode == 16)
        #expect(KeycodeMap.charKeycode(for: "5")?.keycode == 12)
        #expect(KeycodeMap.charKeycode(for: "5")?.metastate == 0)
    }

    @Test func charKeycodeLowercase() {
        #expect(KeycodeMap.charKeycode(for: "a")?.keycode == 29)
        #expect(KeycodeMap.charKeycode(for: "z")?.keycode == 54)
        #expect(KeycodeMap.charKeycode(for: "a")?.metastate == 0)
    }

    @Test func charKeycodeUppercaseShift() {
        let a = KeycodeMap.charKeycode(for: "A")
        #expect(a?.keycode == 29)
        #expect(a?.metastate == 1) // META_SHIFT_ON
    }

    @Test func charKeycodeSpace() {
        #expect(KeycodeMap.charKeycode(for: " ")?.keycode == 62)
    }

    @Test func charKeycodeUnmapped() {
        #expect(KeycodeMap.charKeycode(for: "@") == nil)
        #expect(KeycodeMap.charKeycode(for: "你") == nil)
        #expect(KeycodeMap.charKeycode(for: "!") == nil)
    }
}
