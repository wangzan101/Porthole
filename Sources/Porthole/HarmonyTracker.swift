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
    /// 离线的鸿蒙无线连接 → 上次自动 tconn 的时间（每台最多 5 秒一次）。
    private var lastTconn: [String: Date] = [:]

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
                        // 离线的行不去查（查不到），但查过的型号照样带上：插过线再拔掉，控制台和窗口标题仍显示型号。
                        d.isOnline ? d.withModel(model(for: d.serial)) : d.withModel(cachedModel(d.serial))
                    }
                    reconnectOfflineWifi(devices)
                    publish(devices)
                }
            }
            let deadline = Date().addingTimeInterval(interval)
            while isRunning, Date() < deadline { Thread.sleep(forTimeInterval: 0.1) }
        }
    }

    /// 鸿蒙无线连接掉线后 hdc 不会自己重连（列表里一直挂着 Offline），这里每 5 秒 tconn 一次。
    /// 用户点「断开 WiFi 连接」（tconn -remove）后这条就不在列表里了，不会再连。
    private func reconnectOfflineWifi(_ devices: [Device]) {
        for d in devices where d.isHarmony && d.isWifi && d.state == "offline" {
            lock.lock()
            let recent = lastTconn[d.serial].map { Date().timeIntervalSince($0) < 5 } ?? false
            if !recent { lastTconn[d.serial] = Date() }
            lock.unlock()
            if recent { continue }
            let (_, out) = Hdc.run(["tconn", d.serial], timeout: 5)
            let msg = out.trimmingCharacters(in: .whitespacesAndNewlines)
                .replacingOccurrences(of: #"(\d{1,3}\.){3}\d{1,3}"#, with: "<ip>", options: .regularExpression)
            print("[wifi] 鸿蒙无线连接离线，自动重连：\(msg)")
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
        let name = Self.readModel(serial: serial)
        lock.lock(); models[serial] = name ?? ""; lock.unlock()
        return name
    }

    private func cachedModel(_ serial: String) -> String? {
        lock.lock(); defer { lock.unlock() }
        return models[serial].flatMap { $0.isEmpty ? nil : $0 }
    }

    /// 读一次型号（`const.product.name`，如 HUAWEI Mate 80 Pro Max）；读不到返回 nil。会阻塞，别在主线程调。
    static func readModel(serial: String) -> String? {
        let (_, out) = Hdc.shell(serial, "param get const.product.name", timeout: 8)
        let name = out.trimmingCharacters(in: .whitespacesAndNewlines)
        let valid = !name.isEmpty && name.count < 60 && !name.lowercased().contains("fail")
        return valid ? name : nil
    }
}
