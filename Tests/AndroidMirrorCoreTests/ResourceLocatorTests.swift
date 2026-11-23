import Foundation
import Testing
@testable import AndroidMirrorCore

@Suite struct ResourceLocatorTests {
    @Test func picksFirstExisting() {
        let tmp = NSTemporaryDirectory()
        let existing = tmp + "resource_locator_test_\(UUID().uuidString)"
        FileManager.default.createFile(atPath: existing, contents: Data())
        defer { try? FileManager.default.removeItem(atPath: existing) }

        let result = ResourceLocator.firstExisting([tmp + "nonexistent", existing], fallback: "/fallback")
        #expect(result == existing)
    }

    @Test func fallsBackWhenNoneExist() {
        let tmp = NSTemporaryDirectory()
        let result = ResourceLocator.firstExisting(
            [tmp + "nonexistent_a", tmp + "nonexistent_b"], fallback: "/fallback")
        #expect(result == "/fallback")
    }

    @Test func emptyCandidatesFallsBack() {
        let result = ResourceLocator.firstExisting([], fallback: "/fallback")
        #expect(result == "/fallback")
    }
}
