import Testing
@testable import PortholeCore

@Suite struct KeycodeMapTests {
    @Test func navigationConstants() {
        #expect(KeycodeMap.home == 3)
        #expect(KeycodeMap.back == 4)
        #expect(KeycodeMap.appSwitch == 187)
    }
}
