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

    func testParseHeaderWrongSize() {
        XCTAssertNil(VideoStreamParser.parseFrameHeader([0x80]))
    }
}
