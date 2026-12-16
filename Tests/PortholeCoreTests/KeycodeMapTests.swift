import Testing
@testable import PortholeCore

@Suite struct KeycodeMapTests {
    @Test func navigationConstants() {
        #expect(KeycodeMap.home == 3)
        #expect(KeycodeMap.back == 4)
        #expect(KeycodeMap.appSwitch == 187)
    }

    // MARK: - HID usage → AKEYCODE（SDK 键盘回退模式用）

    @Test func lettersFromHidUsage() {
        #expect(KeycodeMap.androidKeycode(forHidUsage: 0x04) == 29) // A
        #expect(KeycodeMap.androidKeycode(forHidUsage: 0x06) == 31) // C
        #expect(KeycodeMap.androidKeycode(forHidUsage: 0x16) == 47) // S
        #expect(KeycodeMap.androidKeycode(forHidUsage: 0x1D) == 54) // Z
    }

    @Test func digitsFromHidUsage() {
        // HID 的数字排布是 1-9 然后 0，Android 的是 0-9，不能直接平移。
        #expect(KeycodeMap.androidKeycode(forHidUsage: 0x1E) == 8)  // 1
        #expect(KeycodeMap.androidKeycode(forHidUsage: 0x22) == 12) // 5
        #expect(KeycodeMap.androidKeycode(forHidUsage: 0x26) == 16) // 9
        #expect(KeycodeMap.androidKeycode(forHidUsage: 0x27) == 7)  // 0
    }

    @Test func specialKeysFromHidUsage() {
        #expect(KeycodeMap.androidKeycode(forHidUsage: 0x28) == 66)  // Return → ENTER
        #expect(KeycodeMap.androidKeycode(forHidUsage: 0x29) == 111) // Escape
        #expect(KeycodeMap.androidKeycode(forHidUsage: 0x2A) == 67)  // 退格 → DEL
        #expect(KeycodeMap.androidKeycode(forHidUsage: 0x2B) == 61)  // Tab
        #expect(KeycodeMap.androidKeycode(forHidUsage: 0x2C) == 62)  // Space
        #expect(KeycodeMap.androidKeycode(forHidUsage: 0x4C) == 112) // 前向删除 → FORWARD_DEL
    }

    @Test func punctuationFromHidUsage() {
        #expect(KeycodeMap.androidKeycode(forHidUsage: 0x2D) == 69) // -
        #expect(KeycodeMap.androidKeycode(forHidUsage: 0x2E) == 70) // =
        #expect(KeycodeMap.androidKeycode(forHidUsage: 0x33) == 74) // ;
        #expect(KeycodeMap.androidKeycode(forHidUsage: 0x35) == 68) // `
        #expect(KeycodeMap.androidKeycode(forHidUsage: 0x36) == 55) // ,
        #expect(KeycodeMap.androidKeycode(forHidUsage: 0x38) == 76) // /
    }

    @Test func arrowsFromHidUsage() {
        #expect(KeycodeMap.androidKeycode(forHidUsage: 0x4F) == 22) // Right
        #expect(KeycodeMap.androidKeycode(forHidUsage: 0x50) == 21) // Left
        #expect(KeycodeMap.androidKeycode(forHidUsage: 0x51) == 20) // Down
        #expect(KeycodeMap.androidKeycode(forHidUsage: 0x52) == 19) // Up
    }

    @Test func functionKeysFromHidUsage() {
        #expect(KeycodeMap.androidKeycode(forHidUsage: 0x3A) == 131) // F1
        #expect(KeycodeMap.androidKeycode(forHidUsage: 0x45) == 142) // F12
    }

    @Test func unmappedHidUsageReturnsNil() {
        #expect(KeycodeMap.androidKeycode(forHidUsage: 0x00) == nil)
        #expect(KeycodeMap.androidKeycode(forHidUsage: 0xE0) == nil) // 左 Ctrl，走 metaState
        #expect(KeycodeMap.androidKeycode(forHidUsage: 0x65) == nil) // Application 键，不映射
    }

    /// 每个 HidKeymap 认识的 Mac 键都要能转成 AKEYCODE，否则 SDK 模式下会有键打不出来。
    @Test func everyHidUsageFromMacKeyboardIsMapped() {
        for code in UInt16(0)...UInt16(130) {
            guard let usage = HidKeymap.hidUsage(forMacKeyCode: code) else { continue }
            #expect(KeycodeMap.androidKeycode(forHidUsage: usage) != nil,
                    "Mac keyCode \(code)（HID 0x\(String(usage, radix: 16))）没有对应的 AKEYCODE")
        }
    }

    // MARK: - metaState

    @Test func metaStateIsEmptyWithoutModifiers() {
        #expect(KeycodeMap.metaState(control: false, shift: false, option: false, command: false) == 0)
    }

    @Test func metaStateSetsGenericAndLeftBits() {
        // Android 的修饰键同时要带通用位和左键位，只给通用位有些输入法不认。
        #expect(KeycodeMap.metaState(control: false, shift: true, option: false, command: false) == 0x41)
        #expect(KeycodeMap.metaState(control: false, shift: false, option: true, command: false) == 0x12)
        #expect(KeycodeMap.metaState(control: true, shift: false, option: false, command: false) == 0x3000)
    }

    @Test func commandMapsToCtrlLikeUhidMode() {
        // 和 HidKeymap.modifiers 一致：⌘ 当 Ctrl 发，这样 ⌘C / ⌘V 在安卓上照常用。
        let cmd = KeycodeMap.metaState(control: false, shift: false, option: false, command: true)
        let ctrl = KeycodeMap.metaState(control: true, shift: false, option: false, command: false)
        #expect(cmd == ctrl)
        #expect(cmd == 0x3000)
    }

    @Test func metaStateCombines() {
        #expect(KeycodeMap.metaState(control: true, shift: true, option: false, command: false) == 0x3041)
    }
}
