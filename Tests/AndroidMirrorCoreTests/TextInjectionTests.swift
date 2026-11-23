#if canImport(XCTest)
import XCTest
@testable import AndroidMirrorCore

final class TextInjectionTests: XCTestCase {
    func testStepsMixed() {
        let steps = TextInjection.steps(for: "a5你B")
        XCTAssertEqual(steps, [
            .keycode(keycode: 29, metastate: 0), // a
            .keycode(keycode: 12, metastate: 0), // 5
            .text("你"),                          // 中文走 text
            .keycode(keycode: 30, metastate: 1), // B（大写带 shift）
        ])
    }

    func testStepsAllText() {
        XCTAssertEqual(TextInjection.steps(for: "你好"), [.text("你好")])
    }

    func testStepsAllKeycode() {
        XCTAssertEqual(TextInjection.steps(for: "123"), [
            .keycode(keycode: 8, metastate: 0),
            .keycode(keycode: 9, metastate: 0),
            .keycode(keycode: 10, metastate: 0),
        ])
    }

    func testStepsEmpty() {
        XCTAssertEqual(TextInjection.steps(for: ""), [])
    }
}
#endif
