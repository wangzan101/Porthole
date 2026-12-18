import Testing
@testable import PortholeCore

@Suite struct HosRouteTests {
    let usbOn = Device(serial: "SN1", state: "device", hasUsbField: true, platform: .harmony)
    let usbOff = Device(serial: "SN1", state: "offline", hasUsbField: true, platform: .harmony)
    let wifiOn = Device(serial: "192.168.31.23:5555", state: "device", platform: .harmony)
    let wifiOff = Device(serial: "192.168.31.23:5555", state: "offline", platform: .harmony)

    @Test func prefersUsb() {
        #expect(HosRoute.pick(phone: "SN1", wifiTwins: [wifiOn.serial], devices: [usbOn, wifiOn]) == usbOn)
    }

    @Test func fallsBackToWifiWhenUnplugged() {
        #expect(HosRoute.pick(phone: "SN1", wifiTwins: [wifiOn.serial], devices: [usbOff, wifiOn]) == wifiOn)
        #expect(HosRoute.pick(phone: "SN1", wifiTwins: [wifiOn.serial], devices: [wifiOn]) == wifiOn)
    }

    @Test func waitsWhenBothDown() {
        #expect(HosRoute.pick(phone: "SN1", wifiTwins: [wifiOff.serial], devices: [usbOff, wifiOff]) == nil)
        #expect(HosRoute.waitingHint(phone: "SN1", wifiTwins: [wifiOff.serial], devices: [usbOff, wifiOff])
                == "无线连接已断开，正在自动重连…")
    }

    @Test func noTwinUsesUsbOnly() {
        #expect(HosRoute.pick(phone: "SN1", wifiTwins: [], devices: [usbOff, wifiOn]) == nil)
        #expect(HosRoute.waitingHint(phone: "SN1", wifiTwins: [], devices: [usbOff]) == "设备离线，请重新插拔数据线")
        #expect(HosRoute.waitingHint(phone: "SN1", wifiTwins: [], devices: []) == "设备已断开，请重新插入 USB 数据线")
    }

    /// 鸿蒙拔线后（USB 离线、无线在线）仍合成一行，排在可用的前面；安卓不这样合。
    @Test func groupingKeepsHarmonyTwinWhenUsbOffline() {
        let e = DeviceGrouping.entries([usbOff, wifiOn], physicalSerials: [wifiOn.serial: "SN1"])
        #expect(e.count == 1)
        #expect(e.first?.device == usbOff && e.first?.twin == wifiOn)
        let aUsb = Device(serial: "PHONE1", state: "offline", hasUsbField: true)
        let aWifi = Device(serial: "192.168.31.24:5555", state: "device")
        #expect(DeviceGrouping.entries([aUsb, aWifi], physicalSerials: [aWifi.serial: "PHONE1"]).count == 2)
    }
}
