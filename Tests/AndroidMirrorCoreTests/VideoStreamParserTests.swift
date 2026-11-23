import Testing
@testable import AndroidMirrorCore

@Suite struct VideoStreamParserTests {
    @Test func parseSessionPacket() {
        let header: [UInt8] = [0x80, 0, 0, 0, 0, 0, 0x04, 0xEC, 0, 0, 0x0A, 0xF0]
        guard let fh = VideoStreamParser.parseFrameHeader(header) else {
            Issue.record("parseFrameHeader returned nil")
            return
        }
        #expect(fh.kind == .session)
        #expect(fh.width == 1260)
        #expect(fh.height == 2800)
    }

    @Test func parseMediaPacket() {
        let header: [UInt8] = [0x60, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0x10]
        guard let fh = VideoStreamParser.parseFrameHeader(header) else {
            Issue.record("parseFrameHeader returned nil")
            return
        }
        #expect(fh.kind == .media)
        #expect(fh.isConfig == true)
        #expect(fh.isKeyframe == true)
        #expect(fh.size == 16)
    }

    @Test func annexBToAVCC() {
        let input: [UInt8] = [0, 0, 0, 1, 0x65, 1, 2, 3]
        let out = VideoStreamParser.annexBToAVCC(input)
        #expect(Array(out) == [0, 0, 0, 4, 0x65, 1, 2, 3])
    }

    @Test func extractSPSPPS() {
        let config: [UInt8] = [
            0, 0, 0, 1, 0x67, 0x42, 0x00, 0x1E,
            0, 0, 0, 1, 0x68, 0xCE, 0x0F,
        ]
        guard let r = VideoStreamParser.extractSPSPPS(config) else {
            Issue.record("extractSPSPPS returned nil")
            return
        }
        #expect(r.sps[0] & 0x1F == 7)
        #expect(r.pps[0] & 0x1F == 8)
    }

    @Test func extractVPSSPSPPS() {
        // HEVC NAL type 在 byte0 的 bit6..1：type = (byte0 >> 1) & 0x3F。
        let vps: [UInt8] = [0x40, 0x01, 0x00, 0x00] // type 32
        let sps: [UInt8] = [0x42, 0x01, 0x00, 0x00] // type 33
        let pps: [UInt8] = [0x44, 0x01, 0x00, 0x00] // type 34
        var config: [UInt8] = []
        config += [0, 0, 0, 1] + vps
        config += [0, 0, 0, 1] + sps
        config += [0, 0, 0, 1] + pps
        guard let r = VideoStreamParser.extractVPSSPSPPS(config) else {
            Issue.record("extractVPSSPSPPS returned nil")
            return
        }
        #expect((r.vps[0] >> 1) & 0x3F == 32)
        #expect((r.sps[0] >> 1) & 0x3F == 33)
        #expect((r.pps[0] >> 1) & 0x3F == 34)
    }

    @Test func parseHeaderWrongSize() {
        #expect(VideoStreamParser.parseFrameHeader([0x80]) == nil)
    }
}
