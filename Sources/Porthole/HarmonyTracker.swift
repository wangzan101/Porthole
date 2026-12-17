import Foundation
import PortholeCore

/// 轮询 `hdc list targets -v` 监视鸿蒙设备插拔（hdc 没有安卓 track-devices 那样的推送）。
/// 没装 hdc 时安静地空转，每 10 秒再找一次。onChange 在后台线程触发，只在列表变化时给完整列表。
final class HarmonyTracker: @unchecked Sendable {
    var onChange: (([Device]) -> Void)?

    private let lock = NSLock()
    private var running = false
    private var last: [Device]?
    /// serial → 型号（`const.product.name`）；空串 = 查过但没查到，不再重试。
    private var models: [String: String] = [:]

    func start() {
        lock.lock()
        guard !running else { lock.unlock(); return }
        running = true
        lock.unlock()
        Thread.detachNewThread { [weak self] in self?.loop() }
    }

    func stop() {
        lock.lock(); running = false; lock.unlock()
    }

    private var isRunning: Bool {
        lock.lock(); defer { lock.unlock() }
        return running
    }

    private func loop() {
        while isRunning {
            var interval = 1.5
            if Hdc.path == nil {
                publish([])
                interval = 10
            } else {
                let (status, out) = Hdc.run(["list", "targets", "-v"], timeout: 8)
                if status == -1 {
                    publish([])
                } else if status != -2 { // 超时：这一轮不更新，免得设备闪一下消失
                    let devices = HdcTargetParser.parse(out).map { d in
                        d.isOnline ? d.withModel(model(for: d.serial)) : d
                    }
                    publish(devices)
                }
            }
            let deadline = Date().addingTimeInterval(interval)
            while isRunning, Date() < deadline { Thread.sleep(forTimeInterval: 0.1) }
        }
    }

    private func publish(_ list: [Device]) {
        lock.lock()
        let changed = last != list
        last = list
        lock.unlock()
        if changed { onChange?(list) }
    }

    private func model(for serial: String) -> String? {
        lock.lock(); let cached = models[serial]; lock.unlock()
        if let cached { return cached.isEmpty ? nil : cached }
        let (_, out) = Hdc.shell(serial, "param get const.product.name", timeout: 8)
        let name = out.trimmingCharacters(in: .whitespacesAndNewlines)
        let valid = !name.isEmpty && name.count < 60 && !name.lowercased().contains("fail")
        lock.lock(); models[serial] = valid ? name : ""; lock.unlock()
        return valid ? name : nil
    }
}
