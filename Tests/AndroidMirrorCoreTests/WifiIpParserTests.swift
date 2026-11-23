#if canImport(XCTest)
import XCTest
@testable import AndroidMirrorCore

final class WifiIpParserTests: XCTestCase {
    func testExtractSrcIp() {
        let out = "192.168.33.0/24 dev wlan0 proto kernel scope link src 192.168.33.232"
        XCTAssertEqual(WifiIpParser.srcIp(fromIpRouteOutput: out), "192.168.33.232")
    }

    func testExtractFromMultipleLines() {
        let out = """
        default via 192.168.33.1 dev wlan0
        192.168.33.0/24 dev wlan0 proto kernel scope link src 192.168.33.232
        """
        XCTAssertEqual(WifiIpParser.srcIp(fromIpRouteOutput: out), "192.168.33.232")
    }

    func testNoSrcReturnsNil() {
        XCTAssertNil(WifiIpParser.srcIp(fromIpRouteOutput: "default via 192.168.33.1 dev wlan0"))
    }

    func testEmptyReturnsNil() {
        XCTAssertNil(WifiIpParser.srcIp(fromIpRouteOutput: ""))
    }
}
#endif
