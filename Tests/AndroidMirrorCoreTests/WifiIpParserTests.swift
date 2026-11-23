import Testing
@testable import AndroidMirrorCore

@Suite struct WifiIpParserTests {
    @Test func extractSrcIp() {
        let out = "192.168.33.0/24 dev wlan0 proto kernel scope link src 192.168.33.232"
        #expect(WifiIpParser.srcIp(fromIpRouteOutput: out) == "192.168.33.232")
    }

    @Test func extractFromMultipleLines() {
        let out = """
        default via 192.168.33.1 dev wlan0
        192.168.33.0/24 dev wlan0 proto kernel scope link src 192.168.33.232
        """
        #expect(WifiIpParser.srcIp(fromIpRouteOutput: out) == "192.168.33.232")
    }

    @Test func noSrcReturnsNil() {
        #expect(WifiIpParser.srcIp(fromIpRouteOutput: "default via 192.168.33.1 dev wlan0") == nil)
    }

    @Test func emptyReturnsNil() {
        #expect(WifiIpParser.srcIp(fromIpRouteOutput: "") == nil)
    }
}
