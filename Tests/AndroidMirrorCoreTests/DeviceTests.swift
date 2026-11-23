import Testing
@testable import AndroidMirrorCore

@Suite struct DeviceTests {
    @Test func parseLongListing() {
        let out = """
        List of devices attached
        A94VUT2C28001694       device usb:1310720X product:ANP-AN00 model:ANP_AN00 device:HNANP transport_id:3
        emulator-5554          device product:sdk_gphone64_arm64 model:sdk_gphone64_arm64 device:emu64a transport_id:2
        192.168.1.8:5555       device product:husky model:Pixel_8_Pro device:husky transport_id:4
        R5CT00000            unauthorized usb:336592896X transport_id:5
        ZX1G22                 no permissions (missing udev rules?); see [http://developer.android.com/tools/device.html] usb:1-1 transport_id:6

        """
        let d = DeviceListParser.parse(out)
        #expect(d.count == 5)

        #expect(d[0].serial == "A94VUT2C28001694")
        #expect(d[0].isOnline)
        #expect(d[0].transport == .usb)
        #expect(d[0].displayName == "ANP AN00")
        #expect(d[0].unavailableHint == nil)

        #expect(d[1].transport == .emulator)
        #expect(!d[1].isUsb)

        #expect(d[2].transport == .wifi)
        #expect(d[2].isWifi)
        #expect(d[2].displayName == "Pixel 8 Pro")

        #expect(d[3].state == "unauthorized")
        #expect(!d[3].isOnline)
        #expect(d[3].displayName == "R5CT00000")
        #expect(d[3].unavailableHint == "请在手机上点「允许 USB 调试」")

        #expect(d[4].state.hasPrefix("no permissions"))
        #expect(d[4].unavailableHint == "没有访问权限，请重新插拔")
    }

    @Test func parseShortListingStillWorks() {
        let out = "List of devices attached\nabc\tdevice\n10.0.0.2:5555\toffline\n"
        let d = DeviceListParser.parse(out)
        #expect(d.map(\.serial) == ["abc", "10.0.0.2:5555"])
        #expect(d[1].state == "offline")
        #expect(d[1].transport == .wifi)
    }

    @Test func ignoresDaemonNoise() {
        let out = "* daemon not running; starting now at tcp:5037\n* daemon started successfully\nList of devices attached\n"
        #expect(DeviceListParser.parse(out).isEmpty)
    }
}

@Suite struct ConnectionStateTests {
    @Test func policyGivesUpAfterMaxFailures() {
        var p = ReconnectPolicy(maxConsecutiveFailures: 3)
        let r1 = p.recordFailure(), r2 = p.recordFailure(), r3 = p.recordFailure()
        #expect(r1 && r2 && !r3)
    }

    @Test func policyResetsOnSuccess() {
        var p = ReconnectPolicy(maxConsecutiveFailures: 2)
        _ = p.recordFailure()
        p.recordSuccess()
        #expect(p.consecutiveFailures == 0)
        let again = p.recordFailure()
        #expect(again)
    }

    @Test func backoffGrowsAndCaps() {
        var p = ReconnectPolicy(maxConsecutiveFailures: 10)
        _ = p.recordFailure(); #expect(p.backoff == 1)
        _ = p.recordFailure(); #expect(p.backoff == 2)
        _ = p.recordFailure(); #expect(p.backoff == 4)
        _ = p.recordFailure(); #expect(p.backoff == 5)
    }

    @Test func busyAndLabels() {
        #expect(ConnectionState.connecting(.pushingServer).isBusy)
        #expect(!ConnectionState.streaming.isBusy)
        #expect(!ConnectionState.failed(reason: "x").isBusy)
        #expect(ConnectionState.failed(reason: "端口被占用").detail == "端口被占用")
        #expect(ConnectionState.reconnecting(attempt: 2, reason: "r").shortLabel == "连接中…")
    }
}

@Suite struct VideoPresetTests {
    @Test func matchingIgnoresCodec() {
        let c = VideoPreset.sharp.config(codec: "h264")
        #expect(c.codec == "h264")
        #expect(VideoPreset.matching(c) == .sharp)
    }

    @Test func unknownConfigFallsBackToBalanced() {
        let c = VideoConfig(codec: "h265", maxSize: "999", bitRate: "1", maxFps: "1")
        #expect(VideoPreset.matching(c) == .balanced)
    }
}
