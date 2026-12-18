import Testing
@testable import PortholeCore

@Suite struct HarmonyWifiTests {
    @Test func inetAddrFromIfconfig() {
        let out = """
        wlan0     Link encap:Ethernet  HWaddr 00:11:22:33:44:55
                  inet addr:192.168.31.23  Bcast:192.168.31.255  Mask:255.255.255.0
                  UP BROADCAST RUNNING MULTICAST  MTU:1500  Metric:1
        """
        #expect(WifiIpParser.inetAddr(fromIfconfigOutput: out) == "192.168.31.23")
    }

    @Test func inetAddrMissing() {
        #expect(WifiIpParser.inetAddr(fromIfconfigOutput: "wlan0: error fetching interface information") == nil)
        #expect(WifiIpParser.inetAddr(fromIfconfigOutput: "inet addr:999.1.1.1 ") == nil)
        #expect(WifiIpParser.inetAddr(fromIfconfigOutput: "") == nil)
    }

    @Test func harmonyWifiTwinGroupsWithUsb() {
        let usb = Device(serial: "SN1", state: "device", hasUsbField: true, platform: .harmony)
        let wifi = Device(serial: "192.168.31.23:5555", state: "device", platform: .harmony)
        let e = DeviceGrouping.entries([usb, wifi], physicalSerials: [wifi.serial: "SN1"])
        #expect(e.count == 1)
        #expect(e.first?.twin == wifi)
        // 没有记录（手动连的）：单独成行
        #expect(DeviceGrouping.entries([usb, wifi], physicalSerials: [:]).count == 2)
    }

    @Test func harmonyWifiOfflineHint() {
        #expect(Device(serial: "192.168.31.23:5555", state: "offline", platform: .harmony).unavailableHint
                == "无线连接已断开，正在自动重连…")
        #expect(Device(serial: "SN1", state: "offline", hasUsbField: true, platform: .harmony).unavailableHint
                == "设备离线，请重新插拔数据线")
    }
}
