import Testing
@testable import AndroidMirrorCore

@Suite struct BinaryTests {
    @Test func readU16be() {
        #expect(Binary.readU16be([0x12, 0x34], 0) == 0x1234)
    }

    @Test func readU32be() {
        #expect(Binary.readU32be([0x68, 0x32, 0x36, 0x34], 0) == 0x68323634)
    }

    @Test func readU64be() {
        #expect(Binary.readU64be([UInt8](repeating: 0xFF, count: 8), 0) == UInt64.max)
    }

    @Test func writeU16be() {
        var buf = [UInt8](repeating: 0, count: 2)
        Binary.writeU16be(&buf, 0, 0xABCD)
        #expect(buf == [0xAB, 0xCD])
    }

    @Test func writeU32be() {
        var buf = [UInt8](repeating: 0, count: 4)
        Binary.writeU32be(&buf, 0, 0x68323634)
        #expect(buf == [0x68, 0x32, 0x36, 0x34])
    }

    @Test func writeI16fpPositiveOne() {
        var buf = [UInt8](repeating: 0, count: 2)
        Binary.writeI16fp(&buf, 0, 1.0)
        #expect(Binary.readU16be(buf, 0) == 0x7FFF)
    }

    @Test func writeI16fpNegativeOne() {
        var buf = [UInt8](repeating: 0, count: 2)
        Binary.writeI16fp(&buf, 0, -1.0)
        #expect(Binary.readU16be(buf, 0) == 0x8001)
    }

    @Test func writeU64beMax() {
        var buf = [UInt8](repeating: 0, count: 8)
        Binary.writeU64be(&buf, 0, UInt64.max)
        #expect(buf == [UInt8](repeating: 0xFF, count: 8))
    }
}
