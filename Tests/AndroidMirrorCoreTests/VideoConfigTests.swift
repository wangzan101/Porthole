import Foundation
import Testing
@testable import AndroidMirrorCore

@Suite struct VideoConfigTests {
    @Test func balancedPreset() {
        let c = VideoPreset.balanced.config
        #expect(c.codec == "h265")
        #expect(c.maxSize == "1440")
        #expect(c.bitRate == "8000000")
        #expect(c.maxFps == "45")
    }

    @Test func fluentPreset() {
        let c = VideoPreset.fluent.config
        #expect(c.codec == "h265")
        #expect(c.maxSize == "720")
        #expect(c.bitRate == "4000000")
        #expect(c.maxFps == "30")
    }

    @Test func sharpPreset() {
        let c = VideoPreset.sharp.config
        #expect(c.codec == "h265")
        #expect(c.maxSize == "1920")
        #expect(c.bitRate == "12000000")
        #expect(c.maxFps == "60")
    }

    @Test func settingsRoundTrip() {
        let suite = "test_video_config_\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }

        let config = VideoConfig(codec: "h264", maxSize: "1080", bitRate: "6000000", maxFps: "30")
        Settings.save(config, to: defaults)
        #expect(Settings.load(from: defaults) == config)
    }

    @Test func settingsDefaultWhenEmpty() {
        let suite = "test_video_config_empty_\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }

        #expect(Settings.load(from: defaults) == VideoPreset.balanced.config)
    }
}
