import XCTest
@testable import AndroidMirrorCore

final class ControlMessageTests: XCTestCase {
    func testTouchLayout() {
        let msg = ControlMessage.touch(action: 1, x: 100, y: 200, width: 1260, height: 2800, actionButton: 0, buttons: 0)
        XCTAssertEqual(msg.count, 32)
        XCTAssertEqual(msg[0], 2)
        XCTAssertEqual(msg[1], 1)
        XCTAssertEqual(Binary.readU64be(msg, 2), UInt64.max)
        XCTAssertEqual(Binary.readU32be(msg, 10), 100)
        XCTAssertEqual(Binary.readU32be(msg, 14), 200)
        XCTAssertEqual(msg[22], 0xFF)
        XCTAssertEqual(msg[23], 0xFF)
    }

    func testScrollLayout() {
        let msg = ControlMessage.scroll(x: 0, y: 0, width: 1260, height: 2800, vscroll: 1.0, hscroll: 0.0)
        XCTAssertEqual(msg.count, 21)
        XCTAssertEqual(msg[0], 3)
        XCTAssertEqual(Binary.readU16be(msg, 15), 0x7FFF)
    }

    func testScreenWake() {
        XCTAssertEqual(ControlMessage.screenWake(action: 0), [4, 0])
    }
}
