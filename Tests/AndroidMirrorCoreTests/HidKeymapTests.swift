#if canImport(XCTest)
import XCTest
@testable import AndroidMirrorCore

final class HidKeymapTests: XCTestCase {
    func testLetters() {
        XCTAssertEqual(HidKeymap.hidUsage(forMacKeyCode: 0), 0x04)  // A
        XCTAssertEqual(HidKeymap.hidUsage(forMacKeyCode: 1), 0x16)  // S
        XCTAssertEqual(HidKeymap.hidUsage(forMacKeyCode: 6), 0x1D)  // Z
        XCTAssertEqual(HidKeymap.hidUsage(forMacKeyCode: 46), 0x10) // M
    }

    func testDigits() {
        XCTAssertEqual(HidKeymap.hidUsage(forMacKeyCode: 18), 0x1E) // 1
        XCTAssertEqual(HidKeymap.hidUsage(forMacKeyCode: 29), 0x27) // 0
        XCTAssertEqual(HidKeymap.hidUsage(forMacKeyCode: 23), 0x22) // 5
    }

    func testSpecialKeys() {
        XCTAssertEqual(HidKeymap.hidUsage(forMacKeyCode: 36), 0x28)  // Return
        XCTAssertEqual(HidKeymap.hidUsage(forMacKeyCode: 51), 0x2A)  // Delete(退格)
        XCTAssertEqual(HidKeymap.hidUsage(forMacKeyCode: 49), 0x2C)  // Space
        XCTAssertEqual(HidKeymap.hidUsage(forMacKeyCode: 53), 0x29)  // Escape
        XCTAssertEqual(HidKeymap.hidUsage(forMacKeyCode: 123), 0x50) // Left
        XCTAssertEqual(HidKeymap.hidUsage(forMacKeyCode: 124), 0x4F) // Right
        XCTAssertEqual(HidKeymap.hidUsage(forMacKeyCode: 125), 0x51) // Down
        XCTAssertEqual(HidKeymap.hidUsage(forMacKeyCode: 126), 0x52) // Up
    }

    func testModifierKeysReturnNil() {
        // 修饰键不进 HID keys 数组，由 modifier 字节处理，故返回 nil。
        XCTAssertNil(HidKeymap.hidUsage(forMacKeyCode: 56)) // Shift
        XCTAssertNil(HidKeymap.hidUsage(forMacKeyCode: 59)) // Control
        XCTAssertNil(HidKeymap.hidUsage(forMacKeyCode: 58)) // Option
        XCTAssertNil(HidKeymap.hidUsage(forMacKeyCode: 55)) // Command
    }

    func testUnknownKeyReturnsNil() {
        XCTAssertNil(HidKeymap.hidUsage(forMacKeyCode: 999))
    }

    func testReportDescriptor() {
        let desc = HidKeymap.keyboardReportDescriptor
        XCTAssertEqual(desc.count, 63)
        XCTAssertEqual(Array(desc.prefix(4)), [0x05, 0x01, 0x09, 0x06]) // Usage Page + Usage
        XCTAssertEqual(desc.last, 0xC0) // End Collection
    }

    func testModifierConstants() {
        XCTAssertEqual(HidKeymap.modLeftCtrl, 0x01)
        XCTAssertEqual(HidKeymap.modLeftShift, 0x02)
        XCTAssertEqual(HidKeymap.modLeftAlt, 0x04)
        XCTAssertEqual(HidKeymap.modLeftGui, 0x08)
        XCTAssertEqual(HidKeymap.keyboardId, 1)
    }
}
#endif
