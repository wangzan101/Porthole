import Foundation
import Darwin
import AndroidMirrorCore

/// adb + socket 连接管理，负责 push/reverse/spawn/accept 与断线重连。
final class ConnectionManager {
    // 常量（写死）
    static let adbPath = "/opt/homebrew/bin/adb"
    static let serverPath = "/opt/homebrew/Cellar/scrcpy/5.0.1/share/scrcpy/scrcpy-server"
    static let port: UInt16 = 27183
    static let scrcpyVersion = "5.0.1"

    /// 设备序列号（运行时可注入）。
    let serial: String

    private var controlFd: Int32 = -1
    private let lock = NSLock()

    init(serial: String) {
        self.serial = serial
        // 避免 server 断开后写已关闭 socket 触发 SIGPIPE 打死进程。
        signal(SIGPIPE, SIG_IGN)
    }

    // MARK: - 控制消息发送

    func send(_ bytes: [UInt8]) {
        lock.lock()
        let fd = controlFd
        lock.unlock()
        guard fd >= 0 else { return }
        bytes.withUnsafeBytes { raw in
            _ = Darwin.send(fd, raw.baseAddress, raw.count, 0)
        }
    }

    // MARK: - 断线重连

    /// 循环重连：连接失败 sleep 2s 重试，正常断开 cleanup 后 sleep 1s 重连。
    func run(videoHandler: (Int32) -> Void) {
        while true {
            if connectAndRun(videoHandler: videoHandler) {
                print("[reconnect] 连接断开，1 秒后自动重连")
                cleanup()
                Thread.sleep(forTimeInterval: 1)
            } else {
                print("[reconnect] 连接失败，2 秒后重试")
                Thread.sleep(forTimeInterval: 2)
            }
        }
    }

    // MARK: - 单次连接

    /// 完成一次完整连接：push → reverse → listen → spawn(stay_awake=true) → accept(video,control) → 回调 videoHandler。
    /// 成功返回 true（videoHandler 阻塞读流直到断开），失败返回 false。
    func connectAndRun(videoHandler: (Int32) -> Void) -> Bool {
        let scid = String(format: "%08x", UInt32.random(in: 0..<0x80000000))

        // 1. push server
        let (ps, _) = runAdb(["push", Self.serverPath, "/data/local/tmp/scrcpy-server.jar"])
        guard ps == 0 else { print("[adb] push 失败"); return false }
        print("[adb] push 成功")

        // 2. reverse
        let (rs, _) = runAdb(["reverse", "localabstract:scrcpy_\(scid)", "tcp:\(Self.port)"])
        guard rs == 0 else { print("[adb] reverse 失败"); return false }

        // 3. 本地监听
        let listenFd = Darwin.socket(AF_INET, SOCK_STREAM, 0)
        guard listenFd >= 0 else { print("[socket] 创建 socket 失败"); return false }
        var addr = sockaddr_in()
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = Self.port.bigEndian
        addr.sin_addr.s_addr = INADDR_ANY
        var reuse: Int32 = 1
        Darwin.setsockopt(listenFd, SOL_SOCKET, SO_REUSEADDR, &reuse, socklen_t(MemoryLayout<Int32>.size))
        let bindRet = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.bind(listenFd, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard bindRet == 0, Darwin.listen(listenFd, 2) == 0 else {
            print("[socket] bind/listen 失败")
            Darwin.close(listenFd)
            return false
        }
        print("[socket] 监听 \(Self.port)")

        // accept 超时：server 启动失败时避免永久阻塞，超时返回 false 触发重连。
        var tv = timeval(tv_sec: 10, tv_usec: 0)
        Darwin.setsockopt(listenFd, SOL_SOCKET, SO_RCVTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))

        // 4. 启动 server（非阻塞），stay_awake 保持屏幕常亮
        let spawn = Process()
        spawn.executableURL = URL(fileURLWithPath: Self.adbPath)
        spawn.arguments = ["-s", serial, "shell",
            "CLASSPATH=/data/local/tmp/scrcpy-server.jar app_process / com.genymobile.scrcpy.Server \(Self.scrcpyVersion) scid=\(scid) log_level=info audio=false stay_awake=true"]
        spawn.standardOutput = FileHandle.nullDevice
        spawn.standardError = FileHandle.nullDevice
        do {
            try spawn.run()
        } catch {
            print("[adb] server 启动失败: \(error)")
            Darwin.close(listenFd)
            return false
        }
        print("[adb] server 已启动")

        // 5. accept video + control
        let videoFd = Darwin.accept(listenFd, nil, nil)
        guard videoFd >= 0 else {
            print("[socket] accept video 失败")
            Darwin.close(listenFd)
            return false
        }
        let controlFd = Darwin.accept(listenFd, nil, nil)
        Darwin.close(listenFd)
        guard controlFd >= 0 else {
            print("[socket] accept control 失败")
            Darwin.close(videoFd)
            return false
        }
        print("[socket] accept video=\(videoFd) control=\(controlFd)")
        lock.lock()
        self.controlFd = controlFd
        lock.unlock()

        // 6. 视频流（阻塞直到断连）
        videoHandler(videoFd)
        Darwin.close(videoFd)
        return true
    }

    // MARK: - 清理

    func cleanup() {
        lock.lock()
        let fd = controlFd
        controlFd = -1
        lock.unlock()
        if fd >= 0 { Darwin.close(fd) }
        _ = runAdb(["reverse", "--remove-all"])
        // 杀 server：app_process 的 argv 是 com.genymobile.scrcpy.Server（"scrcpy-server" 只出现在 sh 包装的 CLASSPATH 里，匹配不到）。
        _ = runAdb(["shell", "pkill", "-f", "com.genymobile.scrcpy.Server"])
    }

    // MARK: - socket 读工具

    static func readAll(_ fd: Int32, _ buf: UnsafeMutableRawPointer, _ len: Int) -> Bool {
        var received = 0
        while received < len {
            let n = Darwin.recv(fd, buf.advanced(by: received), len - received, 0)
            if n <= 0 { return false }
            received += n
        }
        return true
    }

    static func readU32(_ fd: Int32) -> UInt32? {
        var b = [UInt8](repeating: 0, count: 4)
        guard readAll(fd, &b, 4) else { return nil }
        return Binary.readU32be(b, 0)
    }

    // MARK: - adb

    @discardableResult
    private func runAdb(_ args: [String]) -> (Int32, String) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: Self.adbPath)
        p.arguments = ["-s", serial] + args
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = pipe
        try? p.run()
        p.waitUntilExit()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        return (p.terminationStatus, String(data: data, encoding: .utf8) ?? "")
    }
}
