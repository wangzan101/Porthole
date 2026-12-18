import Foundation

/// 调试用：`PORTHOLE_DEBUG_FPS=1` 时每秒打印一次收到的视频帧数和 pts 跨度，用来核实实际帧率。
final class FpsMeter: @unchecked Sendable {
    static var enabled: Bool { ProcessInfo.processInfo.environment["PORTHOLE_DEBUG_FPS"] == "1" }

    private let lock = NSLock()
    private var windowStart = DispatchTime.now().uptimeNanoseconds
    private var frames = 0
    private var firstPts: UInt64?
    private var lastPts: UInt64 = 0

    func record(pts: UInt64, isConfig: Bool) {
        guard !isConfig else { return }
        lock.lock()
        frames += 1
        if firstPts == nil { firstPts = pts }
        lastPts = pts
        let now = DispatchTime.now().uptimeNanoseconds
        let elapsed = Double(now - windowStart) / 1e9
        guard elapsed >= 1 else { lock.unlock(); return }
        let n = frames, span = lastPts &- (firstPts ?? lastPts)
        windowStart = now; frames = 0; firstPts = nil
        lock.unlock()
        let fps = Double(n) / elapsed
        print(String(format: "[fps] %.1f 帧/秒（%d 帧 / %.2f 秒），pts 跨度 %llu", fps, n, elapsed, span))
    }
}
