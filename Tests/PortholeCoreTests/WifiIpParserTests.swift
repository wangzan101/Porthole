import Testing
@testable import PortholeCore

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

    @Test func parseIpAddrMultiLineAndSingleLine() {
        let out = """
        1: lo: <LOOPBACK,UP,LOWER_UP> mtu 65536
            inet 127.0.0.1/8 scope host lo
        14: rmnet_data1: <UP,LOWER_UP> mtu 1500
            inet 10.123.45.6/30 scope global rmnet_data1
        28: swlan0: <BROADCAST,MULTICAST,UP,LOWER_UP> mtu 1500
            inet 192.168.43.1/24 brd 192.168.43.255 scope global swlan0
        """
        let addrs = WifiIpParser.parseIpAddr(out)
        #expect(addrs.count == 3)
        #expect(addrs[2] == NetworkInterfaceAddress(interface: "swlan0", ip: "192.168.43.1", prefixLength: 24))

        let singleLine = "28: wlan1    inet 172.20.10.1/28 brd 172.20.10.15 scope global wlan1"
        let parsedSingle = WifiIpParser.parseIpAddr(singleLine)
        #expect(parsedSingle == [NetworkInterfaceAddress(interface: "wlan1", ip: "172.20.10.1", prefixLength: 28)])
    }

    @Test func bestWirelessIpPrefersMatchingHostSubnetAndIgnoresCellular() {
        let ipAddr = """
        1: lo: <LOOPBACK,UP>
            inet 127.0.0.1/8 scope host lo
        14: rmnet_data0: <UP>
            inet 10.88.12.3/30 scope global rmnet_data0
        24: wlan0: <UP>
            inet 192.168.1.50/24 scope global wlan0
        28: swlan0: <UP>
            inet 192.168.43.1/24 scope global swlan0
        """
        // 当 Mac 连在手机热点（192.168.43.15/24）上时，必须精准选中热点口 192.168.43.1
        let hotspotIp = WifiIpParser.bestWirelessIp(
            ipAddrOutput: ipAddr,
            preferredHostSubnets: [HostSubnet(ip: "192.168.43.15", netmask: "255.255.255.0")]
        )
        #expect(hotspotIp == "192.168.43.1")

        // 只开移动数据+热点，没传子网时，过滤掉 rmnet_data0 并选中热点接口 swlan0
        let onlyHotspot = """
        14: rmnet_data0: <UP>
            inet 10.88.12.3/30 scope global rmnet_data0
        28: swlan0: <UP>
            inet 192.168.43.1/24 scope global swlan0
        """
        #expect(WifiIpParser.bestWirelessIp(ipAddrOutput: onlyHotspot) == "192.168.43.1")
    }

    @Test func parseDefaultGateway() {
        let routeOut = """
           route to: default
        destination: default
               mask: default
            gateway: 192.168.43.1
          interface: en0
              flags: <UP,GATEWAY,DONE,STATIC,PRCLONING,GLOBAL>
        """
        #expect(WifiIpParser.parseDefaultGateway(fromRouteGetOutput: routeOut) == "192.168.43.1")
        #expect(WifiIpParser.parseDefaultGateway(fromRouteGetOutput: "no gateway here") == nil)
    }

    @Test func parseWifiInterfaceAndGatewayIgnoresEthernet() {
        let ports = """
        Hardware Port: AX88772E
        Device: en6
        Ethernet Address: 9c:69:d3:10:8a:cb

        Hardware Port: Wi-Fi
        Device: en0
        Ethernet Address: 68:5e:dd:64:ef:0c
        """
        let iface = WifiIpParser.parseWifiInterfaceName(fromHardwarePortsOutput: ports)
        #expect(iface == "en0")

        let netstat = """
        Destination        Gateway            Flags               Netif Expire
        default            192.168.23.1       UGScg                 en6
        default            10.245.140.30      UGScIg                en0
        """
        #expect(WifiIpParser.parseWifiGateway(fromNetstatOutput: netstat, wifiInterface: "en0") == "10.245.140.30")
    }
}

@Suite struct WifiConnectFailureTests {
    @Test func noRoute() {
        let m = WifiConnectFailure.message(forAdbOutput: "failed to connect to '1.2.3.4:5555': No route to host", target: "1.2.3.4:5555")
        #expect(m.contains("本地网络"))
    }

    @Test func refused() {
        let m = WifiConnectFailure.message(forAdbOutput: "failed to connect to 1.2.3.4:5555: Connection refused", target: "1.2.3.4:5555")
        #expect(m.contains("拒绝"))
    }

    @Test func fallback() {
        #expect(WifiConnectFailure.message(forAdbOutput: "", target: "x").contains("连不上 x"))
    }

    @Test func pairFailureWrongCode() {
        let m = WifiPairFailure.message(forAdbOutput: "Failed: Wrong password or pairing code", target: "192.168.43.1:37123")
        #expect(m.contains("配对码错误"))
    }
}
