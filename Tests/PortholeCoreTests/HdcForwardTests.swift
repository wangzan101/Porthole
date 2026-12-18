import Testing
@testable import PortholeCore

@Suite struct HdcForwardTests {
    let ls = """
    SN1    tcp:57062 tcp:8012    [Forward]
    SN1    tcp:57818 tcp:8012    [Forward]
    SN1    tcp:57826 localabstract:porthole_7e01ba51    [Forward]
    SN1    tcp:60000 tcp:8012    [Forward]
    SN2    tcp:57000 localabstract:porthole_aaaaaaaa    [Forward]
    SN1    tcp:61000 localabstract:other    [Forward]
    """

    @Test func parseOnlyThisDevice() {
        let f = HdcForward.parse(ls, serial: "SN1")
        #expect(f.count == 5)
        #expect(f.first == HdcForward(local: "tcp:57062", remote: "tcp:8012"))
        #expect(HdcForward.parse("[Empty]\n", serial: "SN1").isEmpty)
    }

    @Test func staleIsOursOnly() {
        let stale = HdcForward.stale(HdcForward.parse(ls, serial: "SN1"), recordedAgentPorts: [57062, 57818])
        #expect(stale == [
            HdcForward(local: "tcp:57062", remote: "tcp:8012"),
            HdcForward(local: "tcp:57818", remote: "tcp:8012"),
            HdcForward(local: "tcp:57826", remote: "localabstract:porthole_7e01ba51"),
        ])
    }

    /// 没记过的 8012 转发（DevEco 等工具建的）不拆。
    @Test func unrecordedAgentForwardKept() {
        let stale = HdcForward.stale(HdcForward.parse(ls, serial: "SN1"), recordedAgentPorts: [])
        #expect(stale == [HdcForward(local: "tcp:57826", remote: "localabstract:porthole_7e01ba51")])
    }
}
