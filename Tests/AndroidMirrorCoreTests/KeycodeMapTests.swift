import Testing
@testable import AndroidMirrorCore

@Suite struct KeycodeMapTests {
    @Test func navigationConstants() {
        #expect(KeycodeMap.home == 3)
        #expect(KeycodeMap.back == 4)
        #expect(KeycodeMap.appSwitch == 187)
    }
}
