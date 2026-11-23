#if canImport(XCTest)
import XCTest
@testable import AndroidMirrorCore

final class VideoConfigTests: XCTestCase {
    func testBalancedPreset() {
        let c = VideoPreset.balanced.config
        XCTAssertEqual(c.codec, "h265")
        XCTAssertEqual(c.maxSize, "1440")
        XCTAssertEqual(c.bitRate, "8000000")
        XCTAssertEqual(c.maxFps, "45")
    }

    func testFluentPreset() {
        let c = VideoPreset.fluent.config
        XCTAssertEqual(c.codec, "h265")
        XCTAssertEqual(c.maxSize, "720")
        XCTAssertEqual(c.bitRate, "4000000")
        XCTAssertEqual(c.maxFps, "30")
    }

    func testSharpPreset() {
        let c = VideoPreset.sharp.config
        XCTAssertEqual(c.codec, "h265")
        XCTAssertEqual(c.maxSize, "1920")
        XCTAssertEqual(c.bitRate, "12000000")
        XCTAssertEqual(c.maxFps, "60")
    }

    func testSettingsRoundTrip() {
        let suite = "test_video_config_\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }

        let config = VideoConfig(codec: "h264", maxSize: "1080", bitRate: "6000000", maxFps: "30")
        Settings.save(config, to: defaults)
        XCTAssertEqual(Settings.load(from: defaults), config)
    }

    func testSettingsDefaultWhenEmpty() {
        let suite = "test_video_config_empty_\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }

        XCTAssertEqual(Settings.load(from: defaults), VideoPreset.balanced.config)
    }
}
#endif
