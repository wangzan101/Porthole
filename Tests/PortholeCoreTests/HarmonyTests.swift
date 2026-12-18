import Foundation
import Testing
@testable import PortholeCore

@Suite struct HdcTargetParserTests {
    @Test func parsesVerboseListing() {
        let out = "HOSTESTSERIAL0001\t\tUSB\tConnected\tlocalhost\thdc\n"
            + "192.168.1.9:5555\t\tTCP\tOffline\tlocalhost\thdc\n"
            + "ABC123\t\tUSB\tUnauthorized\tlocalhost\thdc\n"
            + "USBOFF01\t\tUSB\tOffline\tlocalhost\thdc\n"
        let d = HdcTargetParser.parse(out)
        #expect(d.count == 4)
        #expect(d[0].serial == "HOSTESTSERIAL0001")
        #expect(d[0].isOnline)
        #expect(d[0].isUsb)
        #expect(d[0].isHarmony)
        #expect(d[1].isWifi)
        #expect(!d[1].isOnline)
        // 无线离线没有数据线可插，HarmonyTracker 会自动 tconn
        #expect(d[1].unavailableHint == "无线连接已断开，正在自动重连…")
        #expect(d[2].unavailableHint == "请在手机上点「允许调试」")
        #expect(d[3].isUsb && !d[3].isOnline)
        #expect(d[3].unavailableHint == "设备离线，请重新插拔数据线")
    }

    @Test func emptyAndFailLines() {
        #expect(HdcTargetParser.parse("[Empty]\n").isEmpty)
        #expect(HdcTargetParser.parse("[Fail]Not match target founded\n").isEmpty)
    }

    @Test func withModelKeepsPlatform() {
        let d = HdcTargetParser.parse("SN1\t\tUSB\tConnected\tlocalhost\thdc\n")[0].withModel("HUAWEI Mate 80 Pro Max")
        #expect(d.isHarmony)
        #expect(d.displayName == "HUAWEI Mate 80 Pro Max")
    }

    @Test func androidDefaultsUnchanged() {
        let d = Device(serial: "x", state: "unauthorized")
        #expect(d.platform == .android)
        #expect(d.unavailableHint == "请在手机上点「允许 USB 调试」")
    }
}

private func be32(_ v: Int) -> [UInt8] {
    [UInt8((v >> 24) & 0xFF), UInt8((v >> 16) & 0xFF), UInt8((v >> 8) & 0xFF), UInt8(v & 0xFF)]
}

private func grpcFrame(_ body: [UInt8]) -> [UInt8] { [0] + be32(body.count) + body }

/// 真机（Mate 80 Pro Max / uitest 7.0.0.1）抓到的第一条消息：SPS + PPS。
private let realConfigMessage: [UInt8] = [
    0x1a, 0x0b, 0x0a, 0x05, 0x66, 0x6c, 0x61, 0x67, 0x73, 0x12, 0x02, 0x08, 0x08,
    0x1a, 0x0e, 0x0a, 0x03, 0x70, 0x74, 0x73, 0x12, 0x07, 0x08, 0x9a, 0x96, 0xcf, 0x99, 0xa8, 0x34,
    0x1a, 0x09, 0x0a, 0x03, 0x6c, 0x65, 0x6e, 0x12, 0x02, 0x08, 0x1f,
    0x1a, 0x29, 0x0a, 0x04, 0x64, 0x61, 0x74, 0x61, 0x12, 0x21, 0x2a, 0x1f,
    0x00, 0x00, 0x00, 0x01, 0x67, 0x64, 0x00, 0x34, 0xac, 0xb7, 0x02, 0x98, 0x0b, 0x2b, 0x2f, 0x35,
    0x01, 0x0d, 0x05, 0x07, 0x84, 0x02, 0x17, 0x00, 0x00, 0x00, 0x01, 0x68, 0xee, 0x3c, 0xb0,
]

@Suite struct GrpcMessageBufferTests {
    @Test func splitsAcrossChunks() {
        var buf = GrpcMessageBuffer()
        let stream = grpcFrame([1, 2, 3]) + grpcFrame([]) + grpcFrame(Array(repeating: 9, count: 300))
        #expect(buf.append(Array(stream[0..<3])).isEmpty)
        let a = buf.append(Array(stream[3..<20]))
        #expect(a == [[1, 2, 3], []])
        let b = buf.append(Array(stream[20...]))
        #expect(b.count == 1 && b[0].count == 300)
    }

    @Test func compressedMessageMarksCorrupt() {
        var buf = GrpcMessageBuffer()
        #expect(buf.append([1, 0, 0, 0, 1, 7]).isEmpty)
        #expect(buf.isCorrupt)
        #expect(buf.append(grpcFrame([1])).isEmpty)
    }
}

@Suite struct HosCastPacketTests {
    @Test func parsesRealConfigPacket() throws {
        let p = try #require(HosCastPacket.parse(realConfigMessage))
        #expect(p.isConfig)
        #expect(!p.isKeyframe)
        #expect(p.pts == 1797497539354)
        #expect(p.data.count == 31)
        #expect(p.data.starts(with: [0, 0, 0, 1, 0x67]))
        #expect(VideoStreamParser.extractSPSPPS(p.data) != nil)
    }

    @Test func throughGrpcBuffer() {
        var buf = GrpcMessageBuffer()
        let msgs = buf.append(grpcFrame(realConfigMessage))
        #expect(msgs.count == 1)
        #expect(HosCastPacket.parse(msgs[0])?.flags == HosCastPacket.flagConfig)
    }

    @Test func rejectsGarbage() {
        #expect(HosCastPacket.parse([0xFF, 0xFF, 0xFF]) == nil)
        #expect(HosCastPacket.parse([]) == nil) // 没有 data
    }
}

@Suite struct HosAgentTests {
    private func json(_ d: Data) -> [String: Any] {
        #expect(d.last == 0x0A)
        return (try? JSONSerialization.jsonObject(with: d.dropLast())) as? [String: Any] ?? [:]
    }

    @Test func gestureRequest() {
        let o = json(HosAgentRequest.gesture("touchDown", x: 660, y: 1500))
        #expect(o["module"] as? String == "com.ohos.devicetest.hypiumApiHelper")
        #expect(o["method"] as? String == "Gestures")
        let params = o["params"] as? [String: Any]
        #expect(params?["api"] as? String == "touchDown")
        let args = params?["args"] as? [String: Any]
        #expect(args?["x"] as? Int == 660)
        #expect(args?["y"] as? Int == 1500)
    }

    @Test func mouseScrollRequest() {
        let o = json(HosAgentRequest.mouseScroll(x: 10, y: 20, down: false, ticks: 3))
        let params = o["params"] as? [String: Any]
        #expect(params?["this"] as? String == "Driver#0")
        let args = params?["args"] as? [Any]
        #expect(args?.count == 6)
        #expect(args?[1] as? Bool == false)
        #expect(args?[2] as? Int == 3)
        #expect(args?[3] is NSNull)
        #expect(args?[5] as? Int == 500)
    }

    @Test func replies() {
        let size = Data(#"{"result":{"width":1320,"height":2848},"pts":1}"#.utf8)
        #expect(HosAgentReply.exception(size) == nil)
        #expect(HosAgentReply.displaySize(size)?.width == 1320)
        #expect(HosAgentReply.displaySize(size)?.height == 2848)
        let busy = Data(#"{"result":null,"exception":"Disallow concurrent use"}"#.utf8)
        let e = HosAgentReply.exception(busy)
        #expect(e.map(HosAgentReply.isBusy) == true)
        #expect(HosAgentReply.exception(Data(#"{"result":null,"pts":2}"#.utf8)) == nil)
        #expect(HosAgentReply.exception(Data("oops".utf8)) != nil)
    }
}

@Suite struct HarmonyKeymapTests {
    @Test func calibratedKeys() {
        #expect(HarmonyKeymap.keycode(forHidUsage: 0x04) == 2017) // A
        #expect(HarmonyKeymap.keycode(forHidUsage: 0x1D) == 2042) // Z
        #expect(HarmonyKeymap.keycode(forHidUsage: 0x1E) == 2001) // 1
        #expect(HarmonyKeymap.keycode(forHidUsage: 0x27) == 2000) // 0
        #expect(HarmonyKeymap.keycode(forHidUsage: 0x28) == 2054) // Enter
        #expect(HarmonyKeymap.keycode(forHidUsage: 0x2A) == 2055) // 退格
        #expect(HarmonyKeymap.keycode(forHidUsage: 0x2C) == 2050) // 空格
        #expect(HarmonyKeymap.keycode(forHidUsage: 0x52) == 2012) // ↑
        #expect(HarmonyKeymap.keycode(forHidUsage: 0x4F) == 2015) // →
        #expect(HarmonyKeymap.keycode(forHidUsage: 0xE0) == nil)
    }

    @Test func everyMacKeyWithAndroidMappingAlsoMaps() {
        for usage in UInt8(0x04)...UInt8(0x52) where KeycodeMap.androidKeycode(forHidUsage: usage) != nil {
            #expect(HarmonyKeymap.keycode(forHidUsage: usage) != nil, "HID \(usage)")
        }
    }

    @Test func pressWithModifiers() {
        let mods = HarmonyKeymap.modifierKeycodes(control: false, shift: true, option: false, command: true)
        #expect(mods == [2072, 2047])
        #expect(HarmonyKeymap.uinputPress(2017, modifiers: mods)
                == ["-K", "-d", "2072", "-d", "2047", "-d", "2017", "-u", "2017", "-u", "2047", "-u", "2072"])
        #expect(HarmonyKeymap.uinputPress(2) == ["-K", "-d", "2", "-u", "2"])
    }
}

@Suite struct HarmonyScrollTests {
    @Test func accumulatesWholeTicks() {
        var s = HarmonyScrollAccumulator()
        #expect(s.add(vscroll: -0.5) == 1)   // 往下 1.5 格 → 先发 1
        #expect(s.add(vscroll: -0.5) == 2)   // 余 0.5 + 1.5
        #expect(s.add(vscroll: 0.1) == 0)    // 换方向，清余量，攒 0.3
        #expect(s.add(vscroll: 1) == -3)
    }
}

@Suite struct HosShellTests {
    @Test func quoting() {
        #expect(HosShell.singleQuoted("it's") == #"'it'\''s'"#)
    }

    @Test func textInputSplitsLines() {
        #expect(HosShell.textInputCommand("蓝牙") == "uitest uiInput text '蓝牙'")
        #expect(HosShell.textInputCommand("a\nb")
                == "uitest uiInput text 'a'; uinput -K -d 2054 -u 2054; uitest uiInput text 'b'")
        #expect(HosShell.textInputCommand("") == nil)
    }
}

@Suite struct HosCastParamsTests {
    @Test func presetsOnMate80() {
        let long = 2848
        let balanced = HosCastParams.make(config: VideoPreset.balanced.config, screenLongSide: long)
        // 帧率请求目标的两倍（45→90→120，30→60，60→120），屏幕降到 60 Hz 时仍能到目标帧率
        #expect(balanced == HosCastParams(scale: 2, frameRate: 120, bitRate: 8_000_000))
        let fluent = HosCastParams.make(config: VideoPreset.fluent.config, screenLongSide: long)
        #expect(fluent == HosCastParams(scale: 4, frameRate: 60, bitRate: 4_000_000))
        let sharp = HosCastParams.make(config: VideoPreset.sharp.config, screenLongSide: long)
        // 2848 / 1920 ≈ 1.48 → 取最接近的 1，出原生分辨率（长边会略超 maxSize，这是有意的）
        #expect(sharp == HosCastParams(scale: 1, frameRate: 120, bitRate: 12_000_000))
        #expect(balanced.arguments == "-m 0 -scale 2 -frameRate 120 -bitRate 8000000 -iFrameInterval 2000")
        #expect(sharp.arguments == "-m 0 -scale 1 -frameRate 120 -bitRate 12000000 -iFrameInterval 2000")
    }

    @Test func smallScreenNoDownscale() {
        #expect(HosCastParams.make(config: VideoPreset.balanced.config, screenLongSide: 1000).scale == 1)
    }

    /// 取最接近 maxSize 的整数倍（.5 往大取），所以编码长边可能略超 maxSize。
    @Test func scaleRoundsToNearest() {
        let balanced = VideoPreset.balanced.config // maxSize 1440
        #expect(HosCastParams.make(config: balanced, screenLongSide: 2160).scale == 2) // 1.5 → 2
        #expect(HosCastParams.make(config: balanced, screenLongSide: 3600).scale == 3) // 2.5 → 3
        #expect(HosCastParams.make(config: balanced, screenLongSide: 2150).scale == 1) // 1.49 → 1
        #expect(HosCastParams.make(config: balanced, screenLongSide: 2170).scale == 2) // 1.51 → 2
    }

    @Test func scaleCappedAtFive() {
        #expect(HosCastParams.make(config: VideoPreset.fluent.config, screenLongSide: 10_000).scale == 5)
    }
}

@Suite struct HosComponentsTests {
    @Test func versionParsing() throws {
        let v = try #require(UitestVersion("7.0.0.1\n"))
        #expect(v.description == "7.0.0.1")
        #expect(UitestVersion("6.0.2.1")! < v)
        #expect(UitestVersion("6.0.2.3")! > UitestVersion("6.0.2.1")!)
        #expect(UitestVersion("4.1.4.6")! == UitestVersion("4.1.4.6.0")!)
        #expect(UitestVersion("command not found") == nil)
    }

    @Test func pickCasting() {
        #expect(HosComponents.castingLibrary(uitest: UitestVersion("7.0.0.1")!, isEmulator: false)
                == "libscrcpy/libscrcpy_server_unix_6.8-20260801.z.so")
        #expect(HosComponents.castingLibrary(uitest: UitestVersion("6.0.2.3")!, isEmulator: false)
                == "libscrcpy/libscrcpy_server_unix_6.5-20260313.z.so")
        #expect(HosComponents.castingLibrary(uitest: UitestVersion("5.1.1.2")!, isEmulator: false) == nil)
        #expect(HosComponents.castingLibrary(uitest: UitestVersion("7.0.0.1")!, isEmulator: true) == nil)
        #expect(HosComponents.agentLibrary(isX86: false) == "uitest_agent_1.1.12.so")
    }
}
