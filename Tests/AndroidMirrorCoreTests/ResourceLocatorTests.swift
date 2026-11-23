#if canImport(XCTest)
import XCTest
@testable import AndroidMirrorCore

final class ResourceLocatorTests: XCTestCase {
    func testPicksFirstExisting() {
        let tmp = NSTemporaryDirectory()
        let existing = tmp + "resource_locator_test_\(UUID().uuidString)"
        FileManager.default.createFile(atPath: existing, contents: Data())
        defer { try? FileManager.default.removeItem(atPath: existing) }

        let result = ResourceLocator.firstExisting([tmp + "nonexistent", existing], fallback: "/fallback")
        XCTAssertEqual(result, existing)
    }

    func testFallsBackWhenNoneExist() {
        let tmp = NSTemporaryDirectory()
        let result = ResourceLocator.firstExisting(
            [tmp + "nonexistent_a", tmp + "nonexistent_b"], fallback: "/fallback")
        XCTAssertEqual(result, "/fallback")
    }

    func testEmptyCandidatesFallsBack() {
        let result = ResourceLocator.firstExisting([], fallback: "/fallback")
        XCTAssertEqual(result, "/fallback")
    }
}
#endif
