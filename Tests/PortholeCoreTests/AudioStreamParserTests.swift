import Testing
@testable import PortholeCore

@Suite struct AudioStreamParserTests {
    @Test func parseCodecIds() {
        #expect(AudioStreamParser.parseCodecId(0x0000_0000) == .disabled)
        #expect(AudioStreamParser.parseCodecId(0x0000_0001) == .error)
        #expect(AudioStreamParser.parseCodecId(0x0072_6177) == .raw)
        #expect(AudioStreamParser.parseCodecId(0x7261_7720) == .raw)
        #expect(AudioStreamParser.parseCodecId(0x6f70_7573) == .opus)
        #expect(AudioStreamParser.parseCodecId(0x0061_6163) == .aac)
        #expect(AudioStreamParser.parseCodecId(0x666c_6163) == .flac)
        #expect(AudioStreamParser.parseCodecId(0x1234_5678) == .unknown(0x1234_5678))
    }

    @Test func codecCapabilities() {
        #expect(AudioStreamParser.Codec.raw.isPlayableRaw)
        #expect(!AudioStreamParser.Codec.opus.isPlayableRaw)
        #expect(AudioStreamParser.Codec.disabled.isUnavailableMarker)
        #expect(AudioStreamParser.Codec.error.isUnavailableMarker)
        #expect(!AudioStreamParser.Codec.raw.isUnavailableMarker)
    }

    @Test func parseAudioPacketHeader() {
        // media packet, not config, size = 3840 bytes (20ms 48kHz stereo 16-bit)
        let header: [UInt8] = [0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x4E, 0x20, 0x00, 0x00, 0x0F, 0x00]
        let parsed = AudioStreamParser.parsePacketHeader(header)
        #expect(parsed?.kind == .media)
        #expect(parsed?.isConfig == false)
        #expect(parsed?.size == 3840)
    }

    @Test func parseMediaSessionVolumeRange() {
        let out = """
        [V] will control stream=3 (STREAM_MUSIC)
        [V] will get volume
        [V] Connecting to AudioService
        [V] volume is 25 in range [0..150]
        """
        let parsed = AudioStreamParser.parseVolumeRange(fromMediaSessionOutput: out)
        #expect(parsed?.current == 25)
        #expect(parsed?.max == 150)
        #expect(AudioStreamParser.parseVolumeRange(fromMediaSessionOutput: "invalid") == nil)
    }
}
