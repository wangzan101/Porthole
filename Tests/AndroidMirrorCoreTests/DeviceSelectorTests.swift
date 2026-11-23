import XCTest
@testable import AndroidMirrorCore

final class DeviceSelectorTests: XCTestCase {
    func testPrefersExplicitSelectionWhenOnline() {
        let devices = [
            Device(serial: "abc", state: "device"),
            Device(serial: "192.168.1.5:5555", state: "device"),
        ]
        XCTAssertEqual(DeviceSelector.preferred(devices: devices, preferredSerial: "192.168.1.5:5555"), "192.168.1.5:5555")
    }

    func testFallsBackToUsbWhenPreferredOffline() {
        let devices = [
            Device(serial: "abc", state: "device"),
            Device(serial: "192.168.1.5:5555", state: "offline"),
        ]
        XCTAssertEqual(DeviceSelector.preferred(devices: devices, preferredSerial: "192.168.1.5:5555"), "abc")
    }

    func testUsbFirstThenWifi() {
        // 顺序上 WiFi 在前，但 USB 应优先选中。
        let devices = [
            Device(serial: "192.168.1.5:5555", state: "device"),
            Device(serial: "abc", state: "device"),
        ]
        XCTAssertEqual(DeviceSelector.preferred(devices: devices, preferredSerial: nil), "abc")
    }

    func testWifiWhenNoUsb() {
        let devices = [Device(serial: "192.168.1.5:5555", state: "device")]
        XCTAssertEqual(DeviceSelector.preferred(devices: devices, preferredSerial: nil), "192.168.1.5:5555")
    }

    func testExcludesLoopback() {
        let devices = [Device(serial: "127.0.0.1:15556", state: "device")]
        XCTAssertNil(DeviceSelector.preferred(devices: devices, preferredSerial: nil))
    }

    func testExcludesOffline() {
        let devices = [Device(serial: "abc", state: "offline")]
        XCTAssertNil(DeviceSelector.preferred(devices: devices, preferredSerial: nil))
    }

    func testNilWhenNoDevices() {
        XCTAssertNil(DeviceSelector.preferred(devices: [], preferredSerial: nil))
    }
}
