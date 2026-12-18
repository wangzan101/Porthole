import Foundation
import PortholeCore

/// 用 `adb track-devices -l` 推送式监视设备插拔 / 授权变化（替代每 2 秒轮询 `adb devices`）。
/// adb server 重启或进程退出时 1 秒后自动重开。onChange 在后台线程触发，每次给完整列表。
final class DeviceTracker: @unchecked Sendable {
    var onChange: (([Device]) -> Void)?

    private let lock = NSLock()
    private var process: Process?
    private var running = false
    private var reportedLaunchFailure = false

    func start() {
        lock.lock()
        guard !running else { lock.unlock(); return }
        running = true
        lock.unlock()
        Thread.detachNewThread { [weak self] in self?.loop() }
    }

    func stop() {
        lock.lock()
        running = false
        let p = process
        lock.unlock()
        p?.terminate()
    }

    private var isRunning: Bool {
        lock.lock(); defer { lock.unlock() }
        return running
    }

    private func loop() {
        while isRunning {
            trackOnce()
            if isRunning { Thread.sleep(forTimeInterval: 1) }
        }
    }

    /// 跑一次 track-devices 直到它退出（adb server 被杀 / adb 不存在）。
    private func trackOnce() {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: ConnectionManager.adbPath)
        p.arguments = ["track-devices", "-l"]
        let out = Pipe()
        p.standardOutput = out
        p.standardError = FileHandle.nullDevice
        do { try p.run() } catch {
            if !reportedLaunchFailure {
                reportedLaunchFailure = true
                print("[tracker] 无法启动 adb: \(error.localizedDescription)")
            }
            onChange?([])
            return
        }
        reportedLaunchFailure = false
        lock.lock(); process = p; lock.unlock()

        var buffer = TrackDevicesBuffer()
        let handle = out.fileHandleForReading
        while true {
            let data = handle.availableData
            if data.isEmpty { break } // EOF：进程退出
            for message in buffer.append([UInt8](data)) {
                onChange?(DeviceListParser.parse(message))
            }
        }
        p.waitUntilExit()
        lock.lock(); process = nil; lock.unlock()
        print("[tracker] track-devices 退出（\(p.terminationStatus)）")
    }
}
