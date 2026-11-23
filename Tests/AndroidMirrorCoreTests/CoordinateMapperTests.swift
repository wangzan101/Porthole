import Testing
@testable import AndroidMirrorCore

@Suite struct CoordinateMapperTests {
    @Test func mapCenter() {
        let r = CoordinateMapper.mapToDevice(px: 210, py: 450, viewW: 420, viewH: 900, videoW: 1260, videoH: 2800)
        #expect(r.x == 630)
        #expect(r.y == 1400)
    }

    @Test func mapTopLeftCorner() {
        let r = CoordinateMapper.mapToDevice(px: 0, py: 0, viewW: 420, viewH: 900, videoW: 1260, videoH: 2800)
        #expect(r.x == 0)
        #expect(r.y == 2799)
    }

    @Test func mapClamp() {
        let r = CoordinateMapper.mapToDevice(px: 9999, py: 9999, viewW: 420, viewH: 900, videoW: 1260, videoH: 2800)
        #expect(r.x == 1259)
        #expect(r.y == 0)
    }

    @Test func scrollValue() {
        let v = CoordinateMapper.scrollValue(fromDeltaY: 8, scale: 1.0 / 3.0)
        #expect(abs((v) - (0.166)) <= 0.001)
        #expect(CoordinateMapper.scrollValue(fromDeltaY: 10000, scale: 1.0 / 3.0) == 1.0)
        #expect(CoordinateMapper.scrollValue(fromDeltaY: -10000, scale: 1.0 / 3.0) == -1.0)
    }
}
