import Foundation

/// OpenHarmony 设备连接器 hdc：定位 + 调用。hdc 是华为 DevEco Studio 自带的工具，Porthole 不内置它。
enum Hdc {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var cachedPath: String?

    /// hdc 的路径；找不到返回 nil（装了 DevEco Studio 之后下次调用就能找到）。
    static var path: String? {
        lock.lock(); defer { lock.unlock() }
        if let cachedPath, FileManager.default.isExecutableFile(atPath: cachedPath) { return cachedPath }
        cachedPath = locate()
        return cachedPath
    }

    private static func locate() -> String? {
        let fm = FileManager.default
        let home = fm.homeDirectoryForCurrentUser.path
        var candidates: [String] = []
        if let env = ProcessInfo.processInfo.environment["HDC_PATH"] { candidates.append(env) }
        for apps in ["/Applications", "\(home)/Applications"] {
            let sdk = "\(apps)/DevEco-Studio.app/Contents/sdk/default"
            candidates.append("\(sdk)/openharmony/toolchains/hdc")
            candidates.append("\(sdk)/hms/toolchains/hdc")
        }
        for root in ["\(home)/Library/OpenHarmony/Sdk", "\(home)/Library/Huawei/Sdk"] {
            for version in ((try? fm.contentsOfDirectory(atPath: root)) ?? []).sorted(by: >) {
                candidates.append("\(root)/\(version)/toolchains/hdc")
                candidates.append("\(root)/\(version)/openharmony/toolchains/hdc")
            }
        }
        candidates += ["/opt/homebrew/bin/hdc", "/usr/local/bin/hdc"]
        return candidates.first { fm.isExecutableFile(atPath: $0) }
    }

    /// 跑一条 hdc 命令，等它结束（超时返回 -2）。
    /// 不用 readDataToEndOfFile：hdc 第一次调用会顺手拉起后台 server，它继承了管道，读到 EOF 要等到 server 退出。
    @discardableResult
    static func run(_ args: [String], timeout: TimeInterval = 20) -> (status: Int32, output: String) {
        guard let exe = path else { return (-1, "没找到 hdc") }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: exe)
        p.arguments = args
        p.standardInput = FileHandle.nullDevice
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = pipe
        let collector = ByteCollector()
        let handle = pipe.fileHandleForReading
        handle.readabilityHandler = { h in
            let d = h.availableData
            if d.isEmpty { h.readabilityHandler = nil } else { collector.append(d) }
        }
        let done = DispatchSemaphore(value: 0)
        p.terminationHandler = { _ in done.signal() }
        do { try p.run() } catch {
            handle.readabilityHandler = nil
            return (-1, "无法启动 hdc：\(error.localizedDescription)")
        }
        if done.wait(timeout: .now() + timeout) == .timedOut {
            p.terminate()
            handle.readabilityHandler = nil
            return (-2, collector.string + "\n[hdc 超时]")
        }
        Thread.sleep(forTimeInterval: 0.05) // 等管道里剩下的字节读完
        handle.readabilityHandler = nil
        return (p.terminationStatus, collector.string)
    }

    /// `hdc -t <serial> shell <command>`。命令整条交给设备上的 shell。
    @discardableResult
    static func shell(_ serial: String, _ command: String, timeout: TimeInterval = 20) -> (status: Int32, output: String) {
        run(["-t", serial, "shell", command], timeout: timeout)
    }

    /// 起一条不等结果的 hdc 命令（`uitest start-daemon` 这类）。输出丢掉，调用方自己轮询是否就绪。
    static func spawnDetached(_ args: [String]) -> Process? {
        guard let exe = path else { return nil }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: exe)
        p.arguments = args
        p.standardInput = FileHandle.nullDevice
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return nil }
        return p
    }
}

final class ByteCollector: @unchecked Sendable {
    private let lock = NSLock()
    private var data = Data()

    func append(_ d: Data) {
        lock.lock(); data.append(d); lock.unlock()
    }

    var string: String {
        lock.lock(); defer { lock.unlock() }
        return String(decoding: data, as: UTF8.self)
    }
}
