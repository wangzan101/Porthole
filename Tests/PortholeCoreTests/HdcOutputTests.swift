import Testing
@testable import PortholeCore

@Suite struct HdcOutputTests {
    @Test func deviceGone() {
        #expect(HdcOutput.isDeviceGone("[Fail][E001005] Device not found or connected"))
        #expect(HdcOutput.isDeviceGone("[Fail]Device not found or connected\n"))
    }

    @Test func notDeviceGone() {
        #expect(!HdcOutput.isDeviceGone("7.0.0.1\n"))
        #expect(!HdcOutput.isDeviceGone("/system/bin/uitest: not found"))
        #expect(!HdcOutput.isDeviceGone(""))
    }
}
