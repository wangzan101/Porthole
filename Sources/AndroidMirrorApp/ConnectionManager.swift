import Foundation
import Darwin
import AndroidMirrorCore

/// adb + socket 连接管理，负责 push/reverse/spawn/accept 与断线重连。
final class ConnectionManager: @unchecked Sendable {
    // 依赖路径：优先 bundle 内资源（打包态），否则 fallback 到 Homebrew（开发态 swift run）。
    static var adbPath: String {
        let candidates = [Bundle.main.url(forResource: "adb", withExtension: nil)?.path].compactMap { $0 }
        return ResourceLocator.firstExisting(candidates, fallback: "/opt/homebrew/bin/adb")
    }
    static var serverPath: String {
        let candidates = [Bundle.main.url(forResource: "scrcpy-server", withExtension: "jar")?.path].compactMap { $0 }
        return ResourceLocator.firstExisting(candidates, fallback: "/opt/homebrew/Cellar/scrcpy/5.0.1/share/scrcpy/scrcpy-server")
    }
    static let port: UInt16 = 27183
    static let scrcpyVersion = "5.0.1"

    /// 设备序列号（运行时可注入；重连循环中由 serialProvider 更新）。
    var serial: String

    private var controlFd: Int32 = -1
    private var videoFd: Int32 = -1
    private var stopped = false
    private let lock = NSLock()

    /// 设备剪贴板内容（server 主动上报）回调，在 drain 线程触发。
    var onDeviceClipboard: ((String) -> Void)?

    init(serial: String) {
        self.serial = serial
        // 避免 server 断开后写已关闭 socket 触发 SIGPIPE 打死进程。
        signal(SIGPIPE, SIG_IGN)
    }

    // MARK: - 控制消息发送

    /// 后台线程持续读控制 socket，解析 server → client 消息（剪贴板 / ACK / UHID output）。
    /// 若不读，server 端 net_send 阻塞、缓冲满后会断开 video/control 连接，表现为画面周期性冻结。
    private func startControlDrain(_ fd: Int32) {
        DispatchQueue.global(qos: .utility).async { [weak self] in
            var buffer = [UInt8]()
            var buf = [UInt8](repeating: 0, count: 4096)
            while true {
                let n = Darwin.recv(fd, &buf, buf.count, 0)
                if n <= 0 { break } // 对端关闭或出错，退出
                buffer.append(contentsOf: buf[0..<n])
                while let (kind, consumed) = DeviceMessage.parse(buffer) {
                    self?.handleDeviceMessage(kind)
                    buffer.removeFirst(consumed)
                }
                if buffer.count > (1 << 18) { buffer.removeAll() } // 防御：异常时清空
            }
        }
    }

    private func handleDeviceMessage(_ kind: DeviceMessage.Kind) {
        switch kind {
        case .clipboard(let text):
            onDeviceClipboard?(text)
        case .ackClipboard, .uhidOutput:
            break // ACK / UHID output 当前不消费
        }
    }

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

    /// 循环重连：每次重连前经 serialProvider 拿最新目标设备（可能已切换/拔插），
    /// 无可用设备则短暂等待后重试（实现「插上自动连」）。stop() 可中断循环。
    func run(videoHandler: (Int32) -> Void, serialProvider: () -> String?) {
        while !isStopped() {
            guard let target = serialProvider() else {
                Thread.sleep(forTimeInterval: 0.5)
                continue
            }
            serial = target
            if connectAndRun(videoHandler: videoHandler) {
                print("[reconnect] 连接断开，1 秒后自动重连")
                cleanup()
                Thread.sleep(forTimeInterval: 1)
            } else {
                print("[reconnect] 连接失败，2 秒后重试")
                Thread.sleep(forTimeInterval: 2)
            }
        }
        print("[reconnect] 已停止")
    }

    // MARK: - 单次连接

    /// 完成一次完整连接：push → reverse → listen → spawn(stay_awake=true) → accept(video,control) → 回调 videoHandler。
    /// 成功返回 true（videoHandler 阻塞读流直到断开），失败返回 false。
    func connectAndRun(videoHandler: (Int32) -> Void) -> Bool {
        // WiFi 保活：serial 是 ip:port 时先确保 adb 已连接（断连后自动重连）。
        ensureWifiConnected()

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
        let cfg = Settings.load()
        spawn.arguments = ["-s", serial, "shell",
            "CLASSPATH=/data/local/tmp/scrcpy-server.jar app_process / com.genymobile.scrcpy.Server \(Self.scrcpyVersion) scid=\(scid) log_level=info audio=false stay_awake=true video_codec=\(cfg.codec) max_size=\(cfg.maxSize) bit_rate=\(cfg.bitRate) max_fps=\(cfg.maxFps)"]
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
        self.videoFd = videoFd
        lock.unlock()

        // 5.5 读控制 socket（server → client 消息，如 UHID_OUTPUT/剪贴板）。
        // 不读会导致 server 发送缓冲累积、阻塞进而断开整个连接。
        startControlDrain(controlFd)

        // 5.6 注册 UHID 物理键盘：让 Android 认为存在物理键盘，从而软键盘不弹出，
        // 英文/数字/中文都可直接经键盘输入（中文依赖手机端 IME 的拼音组合）。
        let uhidCreate = ControlMessage.uhidCreate(
            id: HidKeymap.keyboardId,
            vendorId: 0,
            productId: 0,
            reportDesc: HidKeymap.keyboardReportDescriptor)
        send(uhidCreate)
        print("[uhid] 已注册键盘设备 id=\(HidKeymap.keyboardId)")

        // 5.7 请求设备当前剪贴板，初始化双向同步。
        send(ControlMessage.getClipboard(copyKey: 0))

        // 6. 视频流（阻塞直到断连）
        videoHandler(videoFd)
        Darwin.close(videoFd)
        lock.lock()
        if self.videoFd == videoFd { self.videoFd = -1 }
        lock.unlock()
        return true
    }

    /// 强制断开当前连接（关闭 video/control socket），触发 run 循环自动重连，
    /// 使新的编码参数（设置页修改后）在下次连接时生效。
    func disconnect() {
        lock.lock()
        let vfd = videoFd
        let cfd = controlFd
        videoFd = -1
        controlFd = -1
        lock.unlock()
        if vfd >= 0 { Darwin.close(vfd) }
        if cfd >= 0 { Darwin.close(cfd) }
    }

    private func isStopped() -> Bool {
        lock.lock(); defer { lock.unlock() }
        return stopped
    }

    /// 停止重连循环（切换设备/退出时调用）：置位停止标志并断开当前连接。
    func stop() {
        lock.lock()
        stopped = true
        lock.unlock()
        disconnect()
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

    // MARK: - WiFi 无线连接

    /// 不带 `-s` 前缀的 adb 命令（`adb connect` / `adb devices` 等）。
    @discardableResult
    static func runAdbRaw(_ args: [String]) -> (Int32, String) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: adbPath)
        p.arguments = args
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = pipe
        try? p.run()
        p.waitUntilExit()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        return (p.terminationStatus, String(data: data, encoding: .utf8) ?? "")
    }

    /// 从 `adb devices` 解析出设备列表。
    static func listDevices() -> [Device] {
        let (_, out) = runAdbRaw(["devices"])
        var result: [Device] = []
        for line in out.split(separator: "\n") {
            let parts = line.split(separator: "\t")
            if parts.count == 2 {
                result.append(Device(serial: String(parts[0]), state: String(parts[1])))
            }
        }
        return result
    }

    /// serial 是否为 WiFi/TCP 地址（形如 `ip:port`）。
    static func isWifiSerial(_ s: String) -> Bool {
        s.contains(":")
    }

    /// 通过 USB 启用 adb over WiFi：取 WiFi IP → `adb tcpip 5555` → `adb connect ip:5555`。
    /// 返回 WiFi serial（`ip:5555`），失败返回 nil。启用后可拔 USB。
    static func enableWifiOverUsb(usbSerial: String) -> String? {
        // 先取 IP（tcpip 会重启 adbd 断开 USB，必须在 tcpip 之前取）。
        let (_, ipOut) = runAdbRaw(["-s", usbSerial, "shell", "ip", "route"])
        guard let ip = WifiIpParser.srcIp(fromIpRouteOutput: ipOut) else {
            print("[wifi] 获取 WiFi IP 失败: \(ipOut)")
            return nil
        }
        print("[wifi] 设备 WiFi IP: \(ip)")
        let (ts, _) = runAdbRaw(["-s", usbSerial, "tcpip", "5555"])
        if ts != 0 { print("[wifi] adb tcpip 返回 \(ts)") }
        // 等 adbd 重启（tcpip 会重启设备端 adbd）。
        Thread.sleep(forTimeInterval: 2)
        return connectWifi(host: ip, port: 5555)
    }

    /// 手动 `adb connect` 一个 WiFi 设备，成功返回 serial，失败返回 nil。
    static func connectWifi(host: String, port: Int = 5555) -> String? {
        let target = host.contains(":") ? host : "\(host):\(port)"
        let (cs, cout) = runAdbRaw(["connect", target])
        print("[wifi] connect \(target): \(cout.trimmingCharacters(in: .whitespacesAndNewlines))")
        guard cs == 0 else { return nil }
        return target
    }

    /// 若 serial 是 WiFi 且已断开，自动 `adb connect` 重连（供重连循环调用）。
    private func ensureWifiConnected() {
        guard Self.isWifiSerial(serial) else { return }
        let connected = Self.listDevices().contains { $0.serial == serial && $0.state == "device" }
        guard !connected else { return }
        print("[wifi] \(serial) 已断开，尝试重连")
        _ = Self.connectWifi(host: serial)
    }
}
