import Testing
@testable import PortholeCore

@Suite struct TrackpadGestureTests {
    @Test func verticalSwipeLocksHorizontalJitterAndIgnoresMomentum() {
        var tracker = TrackpadScrollTracker()
        // 开始接触，先有微小横向偏移（未达 3.5pt 阈值）
        let e1 = tracker.handleScroll(
            locationX: 200, locationY: 400, viewWidth: 400, viewHeight: 800,
            deltaX: 1.5, deltaY: -1.0, phase: .began, isMomentum: false, speed: 0
        )
        #expect(e1.isEmpty)
        #expect(!tracker.isActive)

        // 自然滚动向上推手指：deltaY < 0 → 视图 y 向上增大；锁定纵轴后忽略横向 1.5
        let e2 = tracker.handleScroll(
            locationX: 200, locationY: 400, viewWidth: 400, viewHeight: 800,
            deltaX: 0.5, deltaY: -10.0, phase: .changed, isMomentum: false, speed: 0
        )
        #expect(e2 == [
            TrackpadTouchEvent(action: .down, x: 200, y: 400),
            TrackpadTouchEvent(action: .move, x: 200, y: 411),
        ])
        #expect(tracker.isActive)

        // 继续向上滑动且带轻微横向抖动，x 必须保持不变
        let e3 = tracker.handleScroll(
            locationX: 200, locationY: 400, viewWidth: 400, viewHeight: 800,
            deltaX: -8.0, deltaY: -20.0, phase: .changed, isMomentum: false, speed: 0
        )
        #expect(e3 == [TrackpadTouchEvent(action: .move, x: 200, y: 431)])

        // 手指离开触控板，立刻发 UP
        let e4 = tracker.handleScroll(
            locationX: 200, locationY: 400, viewWidth: 400, viewHeight: 800,
            deltaX: 0, deltaY: 0, phase: .ended, isMomentum: false, speed: 0
        )
        #expect(e4 == [TrackpadTouchEvent(action: .up, x: 200, y: 431)])
        #expect(!tracker.isActive)

        // 系统后续惯性事件必须彻底屏蔽
        let e5 = tracker.handleScroll(
            locationX: 200, locationY: 400, viewWidth: 400, viewHeight: 800,
            deltaX: 0, deltaY: -30.0, phase: .none, isMomentum: true, speed: 0
        )
        #expect(e5.isEmpty)
    }

    @Test func horizontalSwipeMovesHorizontallyAndLocksVerticalJitter() {
        var tracker = TrackpadScrollTracker()
        _ = tracker.handleScroll(
            locationX: 200, locationY: 400, viewWidth: 400, viewHeight: 800,
            deltaX: 0, deltaY: 0, phase: .began, isMomentum: false, speed: 0
        )
        // 向左划：deltaX = -15, deltaY = 2 -> 锁定横轴，y 不变
        let e = tracker.handleScroll(
            locationX: 200, locationY: 400, viewWidth: 400, viewHeight: 800,
            deltaX: -15, deltaY: 2, phase: .changed, isMomentum: false, speed: 0
        )
        #expect(e == [
            TrackpadTouchEvent(action: .down, x: 200, y: 400),
            TrackpadTouchEvent(action: .move, x: 185, y: 400),
        ])
    }

    @Test func tinyBrushDoesNotTriggerTap() {
        var tracker = TrackpadScrollTracker()
        let e1 = tracker.handleScroll(
            locationX: 200, locationY: 400, viewWidth: 400, viewHeight: 800,
            deltaX: 0.5, deltaY: -1.0, phase: .began, isMomentum: false, speed: 0
        )
        let e2 = tracker.handleScroll(
            locationX: 200, locationY: 400, viewWidth: 400, viewHeight: 800,
            deltaX: 0, deltaY: 0, phase: .ended, isMomentum: false, speed: 0
        )
        #expect(e1.isEmpty)
        #expect(e2.isEmpty)
        #expect(!tracker.isActive)
    }

    @Test func momentumWithoutEndedReleasesActiveFinger() {
        var tracker = TrackpadScrollTracker()
        _ = tracker.handleScroll(
            locationX: 200, locationY: 400, viewWidth: 400, viewHeight: 800,
            deltaX: 0, deltaY: -10, phase: .began, isMomentum: false, speed: 0
        )
        #expect(tracker.isActive)

        let m = tracker.handleScroll(
            locationX: 200, locationY: 400, viewWidth: 400, viewHeight: 800,
            deltaX: 0, deltaY: -12, phase: .none, isMomentum: true, speed: 0
        )
        #expect(m == [TrackpadTouchEvent(action: .up, x: 200, y: 410)])
        #expect(!tracker.isActive)
    }
}
