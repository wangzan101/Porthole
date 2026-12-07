import Foundation
import Testing
@testable import PortholeCore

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

    @Test func pinningPresetEqualToDefaultStillSavesWithoutReconnect() {
        let balanced = VideoPreset.balanced.config
        let change = DeviceOverrideChange.set(balanced, current: nil, default: balanced)
        #expect(change == .saveOnly)
    }

    @Test func overrideChanges() {
        let balanced = VideoPreset.balanced.config
        let sharp = VideoPreset.sharp.config
        #expect(DeviceOverrideChange.set(sharp, current: nil, default: balanced) == .saveAndReconnect)
        #expect(DeviceOverrideChange.set(sharp, current: sharp, default: balanced) == .none)
        #expect(DeviceOverrideChange.set(balanced, current: sharp, default: balanced) == .saveAndReconnect)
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

    // MARK: - 按手机

    private func freshDefaults() -> (UserDefaults, String) {
        let suite = "test_video_config_device_\(UUID().uuidString)"
        return (UserDefaults(suiteName: suite)!, suite)
    }

    @Test func deviceFallsBackToDefault() {
        let (defaults, suite) = freshDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }

        #expect(Settings.load(device: "ABC", from: defaults) == VideoPreset.balanced.config)
        let def = VideoPreset.sharp.config(codec: "h264")
        Settings.save(def, to: defaults)
        #expect(Settings.load(device: "ABC", from: defaults) == def)
    }

    @Test func deviceOverrideRoundTrip() {
        let (defaults, suite) = freshDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }

        let own = VideoPreset.fluent.config(codec: "h264")
        Settings.save(own, device: "ABC", to: defaults)
        #expect(Settings.load(device: "ABC", from: defaults) == own)
        #expect(Settings.loadDeviceOverrides(from: defaults) == ["ABC": own])
    }

    @Test func deviceOverrideIgnoresDefaultChange() {
        let (defaults, suite) = freshDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }

        let own = VideoPreset.fluent.config
        Settings.save(own, device: "ABC", to: defaults)
        Settings.save(VideoPreset.sharp.config, to: defaults)
        #expect(Settings.load(device: "ABC", from: defaults) == own)
        #expect(Settings.load(device: "XYZ", from: defaults) == VideoPreset.sharp.config)
    }

    @Test func removeOverrideFallsBackToDefault() {
        let (defaults, suite) = freshDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }

        let def = VideoPreset.sharp.config
        Settings.save(def, to: defaults)
        Settings.save(VideoPreset.fluent.config, device: "A", to: defaults)
        Settings.save(VideoPreset.balanced.config(codec: "h264"), device: "B", to: defaults)
        Settings.removeDeviceOverride("A", from: defaults)
        #expect(Settings.load(device: "A", from: defaults) == def)
        #expect(Settings.loadDeviceOverrides(from: defaults) == ["B": VideoPreset.balanced.config(codec: "h264")])
    }

    @Test func devicesAreIndependent() {
        let (defaults, suite) = freshDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }

        Settings.save(VideoPreset.fluent.config, device: "A", to: defaults)
        Settings.save(VideoPreset.sharp.config(codec: "h264"), device: "B", to: defaults)
        Settings.save(VideoPreset.balanced.config, device: "A", to: defaults)
        #expect(Settings.load(device: "A", from: defaults) == VideoPreset.balanced.config)
        #expect(Settings.load(device: "B", from: defaults) == VideoPreset.sharp.config(codec: "h264"))
    }
}
