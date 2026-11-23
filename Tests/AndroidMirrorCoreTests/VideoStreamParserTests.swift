#if canImport(XCTest)
import XCTest
@testable import AndroidMirrorCore

final class VideoStreamParserTests: XCTestCase {
    func testParseSessionPacket() {
        let header: [UInt8] = [0x80, 0, 0, 0, 0, 0, 0x04, 0xEC, 0, 0, 0x0A, 0xF0]
        guard let fh = VideoStreamParser.parseFrameHeader(header) else {
            XCTFail("parseFrameHeader returned nil")
            return
        }
        XCTAssertEqual(fh.kind, .session)
        XCTAssertEqual(fh.width, 1260)
        XCTAssertEqual(fh.height, 2800)
    }

    func testParseMediaPacket() {
        let header: [UInt8] = [0x60, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0x10]
        guard let fh = VideoStreamParser.parseFrameHeader(header) else {
            XCTFail("parseFrameHeader returned nil")
            return
        }
        XCTAssertEqual(fh.kind, .media)
        XCTAssertEqual(fh.isConfig, true)
        XCTAssertEqual(fh.isKeyframe, true)
        XCTAssertEqual(fh.size, 16)
    }

    func testAnnexBToAVCC() {
        let input: [UInt8] = [0, 0, 0, 1, 0x65, 1, 2, 3]
        let out = VideoStreamParser.annexBToAVCC(input)
        XCTAssertEqual(Array(out), [0, 0, 0, 4, 0x65, 1, 2, 3])
    }

    func testExtractSPSPPS() {
        let config: [UInt8] = [
            0, 0, 0, 1, 0x67, 0x42, 0x00, 0x1E,
            0, 0, 0, 1, 0x68, 0xCE, 0x0F,
        ]
        guard let r = VideoStreamParser.extractSPSPPS(config) else {
            XCTFail("extractSPSPPS returned nil")
            return
        }
        XCTAssertEqual(r.sps[0] & 0x1F, 7)
        XCTAssertEqual(r.pps[0] & 0x1F, 8)
    }

    func testExtractVPSSPSPPS() {
        // HEVC NAL type 在 byte0 的 bit6..1：type = (byte0 >> 1) & 0x3F。
        let vps: [UInt8] = [0x40, 0x01, 0x00, 0x00] // type 32
        let sps: [UInt8] = [0x42, 0x01, 0x00, 0x00] // type 33
        let pps: [UInt8] = [0x44, 0x01, 0x00, 0x00] // type 34
        var config: [UInt8] = []
        config += [0, 0, 0, 1] + vps
        config += [0, 0, 0, 1] + sps
        config += [0, 0, 0, 1] + pps
        guard let r = VideoStreamParser.extractVPSSPSPPS(config) else {
            XCTFail("extractVPSSPSPPS returned nil")
            return
        }
        XCTAssertEqual((r.vps[0] >> 1) & 0x3F, 32)
        XCTAssertEqual((r.sps[0] >> 1) & 0x3F, 33)
        XCTAssertEqual((r.pps[0] >> 1) & 0x3F, 34)
    }

    func testParseHeaderWrongSize() {
        XCTAssertNil(VideoStreamParser.parseFrameHeader([0x80]))
    }
}
#endif
