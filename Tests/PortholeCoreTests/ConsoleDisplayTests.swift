import CoreGraphics
import Foundation
import Testing
@testable import PortholeCore

/// 控制台展示用的小逻辑：档位参数文案、滚动倍率文案、状态色调、缩略图尺寸。
@Suite struct ConsoleDisplayTests {
    @Test func presetSpecs() {
        #expect(VideoPreset.fluent.specs == "720p · 30 帧")
        #expect(VideoPreset.balanced.specs == "1440p · 45 帧")
        #expect(VideoPreset.sharp.specs == "1920p · 60 帧")
    }

    @Test func multiplierLabels() {
        #expect(ScrollSpeed.multiplierLabel(for: 0) == "1.0×")
        #expect(ScrollSpeed.multiplierLabel(for: 0.5) == "1.4×")
        #expect(ScrollSpeed.multiplierLabel(for: -1) == "0.5×")
        #expect(ScrollSpeed.multiplierLabel(for: 1) == "2.0×")
        // 慢端小于 1 倍时保留两位有效数字，0.25 不会被舍成 0.2
        #expect(ScrollSpeed.multiplierLabel(for: -2) == "0.25×")
        #expect(ScrollSpeed.multiplierLabel(for: -1.75) == "0.3×")
        #expect(ScrollSpeed.multiplierLabel(for: -0.25) == "0.84×")
    }

    @Test func statusTones() {
        #expect(ConnectionState.streaming.tone == .active)
        #expect(ConnectionState.connecting(.pushingServer).tone == .busy)
        #expect(ConnectionState.failed(reason: "x").tone == .warning)
        #expect(ConnectionState.waitingForDevice(hint: "x").tone == .warning)
        #expect(ConnectionState.stopped.tone == .busy)
    }

    @Test func thumbnailFitPortrait() {
        let s = ThumbnailSize.fit(width: 1080, height: 2400, into: CGSize(width: 44, height: 90))
        #expect(s.height == 90)
        #expect(abs(s.width - 40.5) < 0.01)
    }

    @Test func thumbnailFitLandscape() {
        let s = ThumbnailSize.fit(width: 2400, height: 1080, into: CGSize(width: 44, height: 90))
        #expect(s.width == 44)
        #expect(abs(s.height - 19.8) < 0.01)
    }

    @Test func thumbnailFitZero() {
        #expect(ThumbnailSize.fit(width: 0, height: 0, into: CGSize(width: 44, height: 90)) == .zero)
    }
}
