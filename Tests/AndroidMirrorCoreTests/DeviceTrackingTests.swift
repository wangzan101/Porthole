import Testing
@testable import AndroidMirrorCore

@Suite struct TrackDevicesBufferTests {
    private func frame(_ s: String) -> [UInt8] {
        let body = Array(s.utf8)
        return Array(String(format: "%04x", body.count).utf8) + body
    }

    @Test func singleMessage() {
        var b = TrackDevicesBuffer()
        #expect(b.append(frame("abc device\n")) == ["abc device\n"])
    }

    @Test func splitAcrossChunks() {
        var b = TrackDevicesBuffer()
        let f = frame("serial1 device usb:1\n")
        #expect(b.append(Array(f[0..<3])).isEmpty)
        #expect(b.append(Array(f[3..<10])).isEmpty)
        #expect(b.append(Array(f[10...])) == ["serial1 device usb:1\n"])
    }

    @Test func multipleInOneChunk() {
        var b = TrackDevicesBuffer()
        #expect(b.append(frame("a device\n") + frame("")) == ["a device\n", ""])
    }

    @Test func emptyListIsZeroLength() {
        var b = TrackDevicesBuffer()
        #expect(b.append(Array("0000".utf8)) == [""])
    }

    @Test func garbageIsDropped() {
        var b = TrackDevicesBuffer()
        #expect(b.append(Array("zzzzhello".utf8)).isEmpty)
        #expect(b.append(frame("x device\n")) == ["x device\n"])
    }
}

@Suite struct DeviceGroupingTests {
    let usb = Device(serial: "PHONE1", state: "device", model: "Pixel_8", hasUsbField: true)
    let wifi = Device(serial: "192.168.1.8:5555", state: "device", model: "Pixel_8")
    let emu = Device(serial: "emulator-5554", state: "device")
    let offline = Device(serial: "OLD", state: "offline", hasUsbField: true)

    @Test func mergesWifiTwinIntoUsb() {
        let e = DeviceGrouping.entries([wifi, usb], physicalSerials: [wifi.serial: "PHONE1"])
        #expect(e.map(\.device.serial) == ["PHONE1"])
        #expect(e.first?.twin == wifi)
    }

    @Test func keepsWifiWhenPhysicalUnknown() {
        let e = DeviceGrouping.entries([usb, wifi], physicalSerials: [:])
        #expect(e.map(\.device.serial) == ["PHONE1", "192.168.1.8:5555"])
        #expect(e.allSatisfy { $0.twin == nil })
    }

    @Test func keepsWifiWhenUsbGone() {
        let e = DeviceGrouping.entries([wifi], physicalSerials: [wifi.serial: "PHONE1"])
        #expect(e.map(\.device.serial) == [wifi.serial])
    }

    @Test func pinnedWifiStaysSeparate() {
        let e = DeviceGrouping.entries([usb, wifi], physicalSerials: [wifi.serial: "PHONE1"], pinned: [wifi.serial])
        #expect(e.map(\.device.serial) == ["PHONE1", wifi.serial])
        #expect(e.first?.twin == nil)
    }

    @Test func onlineFirst() {
        let e = DeviceGrouping.entries([offline, emu], physicalSerials: [:])
        #expect(e.map(\.device.serial) == ["emulator-5554", "OLD"])
    }

    @Test func newlyOnlineUsbOnly() {
        let fresh = DeviceGrouping.newlyOnlineUsb(previous: [emu], current: [emu, usb, wifi])
        #expect(fresh.map(\.serial) == ["PHONE1"])
        let again = DeviceGrouping.newlyOnlineUsb(previous: [usb], current: [usb])
        #expect(again.isEmpty)
        let authorized = DeviceGrouping.newlyOnlineUsb(
            previous: [Device(serial: "PHONE1", state: "unauthorized", hasUsbField: true)], current: [usb])
        #expect(authorized.map(\.serial) == ["PHONE1"])
    }
}
