import Testing
@testable import PortholeCore

@Suite struct HidKeymapTests {
    @Test func letters() {
        #expect(HidKeymap.hidUsage(forMacKeyCode: 0) == 0x04)  // A
        #expect(HidKeymap.hidUsage(forMacKeyCode: 1) == 0x16)  // S
        #expect(HidKeymap.hidUsage(forMacKeyCode: 6) == 0x1D)  // Z
        #expect(HidKeymap.hidUsage(forMacKeyCode: 46) == 0x10) // M
    }

    @Test func digits() {
        #expect(HidKeymap.hidUsage(forMacKeyCode: 18) == 0x1E) // 1
        #expect(HidKeymap.hidUsage(forMacKeyCode: 29) == 0x27) // 0
        #expect(HidKeymap.hidUsage(forMacKeyCode: 23) == 0x22) // 5
    }

    @Test func specialKeys() {
        #expect(HidKeymap.hidUsage(forMacKeyCode: 36) == 0x28)  // Return
        #expect(HidKeymap.hidUsage(forMacKeyCode: 51) == 0x2A)  // Delete(退格)
        #expect(HidKeymap.hidUsage(forMacKeyCode: 49) == 0x2C)  // Space
        #expect(HidKeymap.hidUsage(forMacKeyCode: 53) == 0x29)  // Escape
        #expect(HidKeymap.hidUsage(forMacKeyCode: 123) == 0x50) // Left
        #expect(HidKeymap.hidUsage(forMacKeyCode: 124) == 0x4F) // Right
        #expect(HidKeymap.hidUsage(forMacKeyCode: 125) == 0x51) // Down
        #expect(HidKeymap.hidUsage(forMacKeyCode: 126) == 0x52) // Up
    }

    @Test func modifierKeysReturnNil() {
        // 修饰键不进 HID keys 数组，由 modifier 字节处理，故返回 nil。
        #expect(HidKeymap.hidUsage(forMacKeyCode: 56) == nil) // Shift
        #expect(HidKeymap.hidUsage(forMacKeyCode: 59) == nil) // Control
        #expect(HidKeymap.hidUsage(forMacKeyCode: 58) == nil) // Option
        #expect(HidKeymap.hidUsage(forMacKeyCode: 55) == nil) // Command
    }

    @Test func unknownKeyReturnsNil() {
        #expect(HidKeymap.hidUsage(forMacKeyCode: 999) == nil)
    }

    @Test func reportDescriptor() {
        let desc = HidKeymap.keyboardReportDescriptor
        #expect(desc.count == 63)
        #expect(Array(desc.prefix(4)) == [0x05, 0x01, 0x09, 0x06]) // Usage Page + Usage
        #expect(desc.last == 0xC0) // End Collection
    }

    @Test func modifierConstants() {
        #expect(HidKeymap.modLeftCtrl == 0x01)
        #expect(HidKeymap.modLeftShift == 0x02)
        #expect(HidKeymap.modLeftAlt == 0x04)
        #expect(HidKeymap.modLeftGui == 0x08)
        #expect(HidKeymap.keyboardId == 1)
    }
}

@Suite struct HidModifierTests {
    @Test func commandSendsCtrl() {
        #expect(HidKeymap.modifiers(control: false, shift: false, option: false, command: true) == HidKeymap.modLeftCtrl)
    }

    @Test func controlSendsCtrl() {
        #expect(HidKeymap.modifiers(control: true, shift: false, option: false, command: false) == HidKeymap.modLeftCtrl)
        #expect(HidKeymap.modifiers(control: true, shift: false, option: false, command: true) == HidKeymap.modLeftCtrl)
    }

    @Test func neverSendsGui() {
        let all = HidKeymap.modifiers(control: true, shift: true, option: true, command: true)
        #expect(all == HidKeymap.modLeftCtrl | HidKeymap.modLeftShift | HidKeymap.modLeftAlt)
        #expect(all & HidKeymap.modLeftGui == 0)
    }

    @Test func noModifiers() {
        #expect(HidKeymap.modifiers(control: false, shift: false, option: false, command: false) == 0)
    }
}
