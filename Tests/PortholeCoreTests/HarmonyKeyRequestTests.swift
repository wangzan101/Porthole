import Foundation
import Testing
@testable import PortholeCore

@Suite struct HarmonyKeyRequestTests {
    private func params(_ data: Data?) -> [String: Any]? {
        guard let data, let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        return o["params"] as? [String: Any]
    }

    @Test func plainKeyUsesTriggerKey() {
        let p = params(HosAgentRequest.triggerKey(2024))
        #expect(p?["api"] as? String == "Driver.triggerKey")
        #expect(p?["args"] as? [Int] == [2024])
        #expect(p?["this"] as? String == HosAgentRequest.driverRef)
    }

    @Test func modifiedKeyUsesCombineKeys() {
        let p = params(HosAgentRequest.triggerKey(2017, modifiers: [2072]))
        #expect(p?["api"] as? String == "Driver.triggerCombineKeys")
        #expect(p?["args"] as? [Int] == [2072, 2017])
    }

    @Test func tooManyModifiersFallsBack() {
        #expect(HosAgentRequest.triggerKey(2017, modifiers: [2072, 2047, 2045]) == nil)
    }

    @Test func requestEndsWithNewline() {
        #expect(HosAgentRequest.triggerKey(2024)?.last == 0x0A)
    }
}
