#if canImport(XCTest)
import XCTest
@testable import AndroidMirrorCore

final class CoordinateMapperTests: XCTestCase {
    func testMapCenter() {
        let r = CoordinateMapper.mapToDevice(px: 210, py: 450, viewW: 420, viewH: 900, videoW: 1260, videoH: 2800)
        XCTAssertEqual(r.x, 630)
        XCTAssertEqual(r.y, 1400)
    }

    func testMapTopLeftCorner() {
        let r = CoordinateMapper.mapToDevice(px: 0, py: 0, viewW: 420, viewH: 900, videoW: 1260, videoH: 2800)
        XCTAssertEqual(r.x, 0)
        XCTAssertEqual(r.y, 2799)
    }

    func testMapClamp() {
        let r = CoordinateMapper.mapToDevice(px: 9999, py: 9999, viewW: 420, viewH: 900, videoW: 1260, videoH: 2800)
        XCTAssertEqual(r.x, 1259)
        XCTAssertEqual(r.y, 0)
    }

    func testScrollValue() {
        let v = CoordinateMapper.scrollValue(fromDeltaY: 8, scale: 1.0 / 3.0)
        XCTAssertEqual(v, 0.166, accuracy: 0.001)
        XCTAssertEqual(CoordinateMapper.scrollValue(fromDeltaY: 10000, scale: 1.0 / 3.0), 1.0)
        XCTAssertEqual(CoordinateMapper.scrollValue(fromDeltaY: -10000, scale: 1.0 / 3.0), -1.0)
    }
}
#endif
