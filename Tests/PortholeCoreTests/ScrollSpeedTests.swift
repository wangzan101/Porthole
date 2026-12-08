import Testing
@testable import PortholeCore

@Suite struct ScrollSpeedTests {
    @Test func defaultKeepsOriginalFeel() {
        // 原先写死的换算：触控板 dy/96，滚轮 dy*8/96。
        #expect(abs(ScrollSpeed.scrollValue(delta: 12, precise: true, speed: 0) - 0.125) < 1e-6)
        #expect(abs(ScrollSpeed.scrollValue(delta: 1, precise: false, speed: 0) - 1.0 / 12.0) < 1e-6)
    }

    @Test func endsAreQuarterAndDouble() {
        let base = ScrollSpeed.scrollValue(delta: 12, precise: true, speed: 0)
        #expect(abs(ScrollSpeed.scrollValue(delta: 12, precise: true, speed: 1) - base * 2) < 1e-6)
        #expect(abs(ScrollSpeed.scrollValue(delta: 12, precise: true, speed: -2) - base / 4) < 1e-6)
    }

    @Test func positionIsClamped() {
        #expect(ScrollSpeed.multiplier(for: 5) == 2)
        #expect(ScrollSpeed.multiplier(for: -5) == 0.25)
        #expect(ScrollSpeed.clamped(0.3) == 0.3)
    }

    @Test func wheelAndTrackpadKeepRatio() {
        for speed in [-2.0, -1, -0.5, 0, 0.5, 1] {
            let pad = ScrollSpeed.scrollValue(delta: 2, precise: true, speed: speed)
            let wheel = ScrollSpeed.scrollValue(delta: 2, precise: false, speed: speed)
            #expect(abs(wheel - pad * 8) < 1e-5)
        }
    }

    @Test func saturatesAtProtocolLimit() {
        #expect(ScrollSpeed.scrollValue(delta: 500, precise: true, speed: 1) == 1)
        #expect(ScrollSpeed.scrollValue(delta: -500, precise: false, speed: 1) == -1)
        #expect(ScrollSpeed.scrollValue(delta: 0, precise: true, speed: 1) == 0)
    }
}
