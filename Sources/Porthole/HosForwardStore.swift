import Foundation

/// 自己建过的鸿蒙控制转发端口（按手机序列号），存在 `~/Library/Application Support/Porthole/hos-forwards.json`。
/// App 被强杀时来不及拆转发，下次连接时据此只拆自己的，不碰 DevEco 等工具建的 8012 转发。
enum HosForwardStore {
    private static let lock = NSLock()
    private static var url: URL { HosAssets.supportDir.appendingPathComponent("hos-forwards.json") }

    static func ports(serial: String) -> Set<Int> {
        lock.lock(); defer { lock.unlock() }
        return Set(load()[serial] ?? [])
    }

    static func add(serial: String, port: Int) {
        update { d in
            var ports = d[serial] ?? []
            if !ports.contains(port) { ports.append(port) }
            d[serial] = ports
        }
    }

    static func remove(serial: String, port: Int) {
        update { d in
            d[serial]?.removeAll { $0 == port }
            if d[serial]?.isEmpty == true { d[serial] = nil }
        }
    }

    static func set(serial: String, ports: [Int]) {
        update { d in d[serial] = ports.isEmpty ? nil : ports.sorted() }
    }

    private static func update(_ change: (inout [String: [Int]]) -> Void) {
        lock.lock(); defer { lock.unlock() }
        var d = load()
        let before = d
        change(&d)
        guard d != before else { return }
        save(d)
    }

    private static func load() -> [String: [Int]] {
        guard let data = try? Data(contentsOf: url),
              let d = try? JSONDecoder().decode([String: [Int]].self, from: data) else { return [:] }
        return d
    }

    private static func save(_ d: [String: [Int]]) {
        try? FileManager.default.createDirectory(at: HosAssets.supportDir, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        if let data = try? encoder.encode(d) { try? data.write(to: url, options: .atomic) }
    }
}
