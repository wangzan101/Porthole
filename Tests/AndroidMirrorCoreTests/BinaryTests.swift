#if canImport(XCTest)
import XCTest
@testable import AndroidMirrorCore

final class BinaryTests: XCTestCase {
    func testReadU16be() {
        XCTAssertEqual(Binary.readU16be([0x12, 0x34], 0), 0x1234)
    }

    func testReadU32be() {
        XCTAssertEqual(Binary.readU32be([0x68, 0x32, 0x36, 0x34], 0), 0x68323634)
    }

    func testReadU64be() {
        XCTAssertEqual(Binary.readU64be([UInt8](repeating: 0xFF, count: 8), 0), UInt64.max)
    }

    func testWriteU16be() {
        var buf = [UInt8](repeating: 0, count: 2)
        Binary.writeU16be(&buf, 0, 0xABCD)
        XCTAssertEqual(buf, [0xAB, 0xCD])
    }

    func testWriteU32be() {
        var buf = [UInt8](repeating: 0, count: 4)
        Binary.writeU32be(&buf, 0, 0x68323634)
        XCTAssertEqual(buf, [0x68, 0x32, 0x36, 0x34])
    }

    func testWriteI16fpPositiveOne() {
        var buf = [UInt8](repeating: 0, count: 2)
        Binary.writeI16fp(&buf, 0, 1.0)
        XCTAssertEqual(Binary.readU16be(buf, 0), 0x7FFF)
    }

    func testWriteI16fpNegativeOne() {
        var buf = [UInt8](repeating: 0, count: 2)
        Binary.writeI16fp(&buf, 0, -1.0)
        XCTAssertEqual(Binary.readU16be(buf, 0), 0x8001)
    }

    func testWriteU64beMax() {
        var buf = [UInt8](repeating: 0, count: 8)
        Binary.writeU64be(&buf, 0, UInt64.max)
        XCTAssertEqual(buf, [UInt8](repeating: 0xFF, count: 8))
    }
}
#endif
