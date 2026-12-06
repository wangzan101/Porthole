import Foundation
import Darwin
import AndroidMirrorCore

/// adb + socket 连接管理，负责 push/reverse/spawn/accept 与断线重连。
final class ConnectionManager: @unchecked Sendable {
    // 依赖路径：优先 bundle 内资源（打包态）→ 仓库 Resources/（开发态 swift build）→ 常见安装位置。
    static let adbPath: String = {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let candidates = [
            Bundle.main.url(forResource: "adb", withExtension: nil)?.path,
            devResourcesDir?.appendingPathComponent("adb").path,
            "/opt/homebrew/bin/adb",
            "/usr/local/bin/adb",
            "\(home)/Library/Android/sdk/platform-tools/adb",
        ].compactMap { $0 }
        return ResourceLocator.firstExisting(candidates, fallback: "/opt/homebrew/bin/adb")
    }()
    static let serverPath: String = {
        let candidates = [
            Bundle.main.url(forResource: "scrcpy-server", withExtension: "jar")?.path,
            devResourcesDir?.appendingPathComponent("scrcpy-server.jar").path,
        ].compactMap { $0 }
        return ResourceLocator.firstExisting(candidates, fallback: "/opt/homebrew/Cellar/scrcpy/\(scrcpyVersion)/share/scrcpy/scrcpy-server")
    }()
    /// 开发态：可执行文件在 <repo>/.build/<triple>/debug/ 下，往上三级是仓库根。
    private static var devResourcesDir: URL? {
        guard let exe = Bundle.main.executableURL?.resolvingSymlinksInPath() else { return nil }
        return exe.deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Resources")
    }
    static let scrcpyVersion = "5.0.1"

    /// 设备序列号（一个 ConnectionManager 只服务一台设备）。
    let serial: String

    private var controlFd: Int32 = -1
    private var videoFd: Int32 = -1
    private var listenFd: Int32 = -1
    private var serverProcess: Process?
    /// 当前 server 的 scid（cleanup 时只杀自己的 server）。
    private var currentScid: String?
    private var restartRequested = false
    private var stopped = false
    private let lock = NSLock()

    /// 编码设置的 key（手机 ro.serialno），首次连接时解析后缓存。
    private var resolvedSettingsKey: String?

    /// 设备剪贴板内容（server 主动上报）回调，在 drain 线程触发。
    var onDeviceClipboard: ((String) -> Void)?
    /// 连接状态变化回调，在连接线程触发。
    var onState: ((ConnectionState) -> Void)?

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

    /// 一次视频流读完后的结果（由 videoHandler 返回）。
    enum VideoResult {
        /// 出过画面。
        case streamed
        /// 一个视频包都没收到就断了（多半是 adb 通道刚恢复还不稳）。
        case noData
        /// 收到了数据但解不出画面（多半是编码格式不支持）。
        case undecodable
    }

    /// 单次连接的结果。
    enum Outcome {
        /// 出过画面，之后流结束（拔线 / 息屏 / 主动 disconnect）。
        case streamed
        /// 没能出画面，附带给用户看的原因。
        case failed(String)
    }

    /// 重连循环（阻塞，在后台线程调用）：设备不在线时等待；连续失败 3 次放弃并上报 failed；
    /// 出过画面后断开会自动重连。stop() 可中断循环。videoHandler 返回本次视频流的结果。
    func run(videoHandler: (Int32) -> VideoResult) {
        // 同一台设备同一时刻只允许一个循环（含收尾 cleanup），避免旧会话的 pkill 杀掉新会话的 server。
        let serialLock = Self.runLock(for: serial)
        serialLock.lock()
        defer { serialLock.unlock() }
        var policy = ReconnectPolicy()
        var hadStream = false
        var lastReason = ""
        var waitedForDevice = false
        loop: while !isStopped() {
            // 1. 设备是否在线（WiFi 设备不在线时先尝试 adb connect）。
            var device = Self.listDevices().first { $0.serial == serial }
            if Self.isWifiSerial(serial), device?.isOnline != true {
                _ = Self.connectWifi(host: serial)
                device = Self.listDevices().first { $0.serial == serial }
            }
            guard let device, device.isOnline else {
                emit(.waitingForDevice(hint: device?.unavailableHint ?? "设备已断开，请重新插入 USB 或检查 WiFi"))
                waitedForDevice = true
                sleepUnlessStopped(1)
                continue
            }
            // 刚插回来的设备 adb 通道还不稳，马上连常会秒断，稍等一下。
            if waitedForDevice {
                waitedForDevice = false
                sleepUnlessStopped(1.5)
                if isStopped() { break }
            }

            // 2. 连接。
            let isRetry = hadStream || policy.consecutiveFailures > 0
            if isRetry {
                emit(.reconnecting(attempt: policy.consecutiveFailures + 1, reason: lastReason))
            }
            _ = consumeRestartRequest()
            var outcome = connectAndRun(showSteps: !isRetry, videoHandler: videoHandler)
            cleanup()
            if isStopped() { break }
            let requested = consumeRestartRequest()
            if case .failed = outcome, requested { outcome = .streamed }
            switch outcome {
            case .streamed:
                print("[reconnect] 连接断开，自动重连")
                policy.recordSuccess()
                hadStream = true
                lastReason = requested ? "正在应用新设置" : "画面流中断"
                sleepUnlessStopped(0.5)
            case .failed(let reason):
                print("[reconnect] 连接失败: \(reason)")
                lastReason = reason
                if !policy.recordFailure() {
                    emit(.failed(reason: reason))
                    break loop
                }
                sleepUnlessStopped(policy.backoff)
            }
        }
        if isStopped() { emit(.stopped) }
        print("[reconnect] 循环结束")
    }

    private static let runLocksGuard = NSLock()
    nonisolated(unsafe) private static var runLocks: [String: NSLock] = [:]

    private static func runLock(for serial: String) -> NSLock {
        runLocksGuard.lock(); defer { runLocksGuard.unlock() }
        if let l = runLocks[serial] { return l }
        let l = NSLock()
        runLocks[serial] = l
        return l
    }

    private func emit(_ state: ConnectionState) {
        onState?(state)
    }

    private func sleepUnlessStopped(_ seconds: TimeInterval) {
        let deadline = Date().addingTimeInterval(seconds)
        while !isStopped(), Date() < deadline {
            Thread.sleep(forTimeInterval: 0.1)
        }
    }

    /// 本设备编码设置的 key：USB / 模拟器直接用 serial；WiFi 连接查 ro.serialno，
    /// 这样同一台手机不管走 USB 还是 WiFi 都用同一份设置（与 HubModel.settingsKey 一致）。
    private func settingsKey() -> String {
        if let k = resolvedSettingsKey { return k }
        guard Self.isWifiSerial(serial) else { resolvedSettingsKey = serial; return serial }
        guard let phys = Self.physicalSerial(of: serial) else { return serial } // 查不到先用 serial，下次再查
        resolvedSettingsKey = phys
        return phys
    }

    // MARK: - 单次连接

    /// 完成一次完整连接：push → listen（系统分配端口，多设备互不冲突）→ reverse → spawn(stay_awake=true) → accept(video,control) → 回调 videoHandler。
    func connectAndRun(showSteps: Bool, videoHandler: (Int32) -> VideoResult) -> Outcome {
        let step: (ConnectionStep) -> Void = { [weak self] s in if showSteps { self?.emit(.connecting(s)) } }
        let scid = String(format: "%08x", UInt32.random(in: 0..<0x80000000))

        // 1. push server
        step(.pushingServer)
        let (ps, pout) = runAdb(["push", Self.serverPath, "/data/local/tmp/scrcpy-server.jar"])
        guard ps == 0 else { return .failed("推送 scrcpy-server 失败：\(Self.lastLine(pout))") }

        // 2. 本地监听：端口填 0 由系统分配空闲端口，每个会话各用各的，可同时镜像多台。
        step(.openingTunnel)
        let listenFd = Darwin.socket(AF_INET, SOCK_STREAM, 0)
        guard listenFd >= 0 else { return .failed("创建本地 socket 失败") }
        var addr = sockaddr_in()
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = 0
        addr.sin_addr.s_addr = UInt32(0x7f000001).bigEndian // 只监听回环，adb reverse 从本机连过来
        var len = socklen_t(MemoryLayout<sockaddr_in>.size)
        let bound = withUnsafeMutablePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.bind(listenFd, $0, len) == 0 && Darwin.getsockname(listenFd, $0, &len) == 0
            }
        }
        guard bound, Darwin.listen(listenFd, 2) == 0 else {
            Darwin.close(listenFd)
            return .failed("创建本地端口失败（errno \(errno)）")
        }
        let port = UInt16(bigEndian: addr.sin_port)
        lock.lock(); self.listenFd = listenFd; currentScid = scid; lock.unlock()
        defer {
            lock.lock()
            if self.listenFd == listenFd { self.listenFd = -1; Darwin.close(listenFd) }
            lock.unlock()
        }

        // 3. reverse：手机上的 localabstract:scrcpy_<scid> → 本机端口。
        //    先清掉上次 App 被强杀留下、不属于任何在用会话的 scrcpy 通道。
        removeStaleReverses(keeping: scid)
        let (rs, rout) = runAdb(["reverse", "localabstract:scrcpy_\(scid)", "tcp:\(port)"])
        guard rs == 0 else { return .failed("建立 adb reverse 通道失败：\(Self.lastLine(rout))") }

        // accept 超时：server 启动失败时避免永久阻塞。
        var tv = timeval(tv_sec: 10, tv_usec: 0)
        Darwin.setsockopt(listenFd, SOL_SOCKET, SO_RCVTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))

        // 4. 启动 server（非阻塞），stay_awake 保持屏幕常亮；输出接管道，失败时取 ERROR 行给用户看。
        step(.launchingServer)
        let spawn = Process()
        spawn.executableURL = URL(fileURLWithPath: Self.adbPath)
        let cfg = Settings.load(device: settingsKey())
        spawn.arguments = ["-s", serial, "shell",
            "CLASSPATH=/data/local/tmp/scrcpy-server.jar app_process / com.genymobile.scrcpy.Server \(Self.scrcpyVersion) scid=\(scid) log_level=info audio=false stay_awake=true video_codec=\(cfg.codec) max_size=\(cfg.maxSize) video_bit_rate=\(cfg.bitRate) max_fps=\(cfg.maxFps)"]
        let outPipe = Pipe()
        spawn.standardOutput = outPipe
        spawn.standardError = outPipe
        let serverLog = ServerLog()
        outPipe.fileHandleForReading.readabilityHandler = { h in
            let data = h.availableData
            if data.isEmpty { h.readabilityHandler = nil; return }
            serverLog.append(String(decoding: data, as: UTF8.self))
        }
        do {
            try spawn.run()
        } catch {
            return .failed("启动手机端服务失败：\(error.localizedDescription)")
        }
        lock.lock(); serverProcess = spawn; lock.unlock()

        // 5. accept video + control
        step(.waitingForVideo)
        let videoFd = Darwin.accept(listenFd, nil, nil)
        guard videoFd >= 0 else {
            if isStopped() { return .failed("已停止") }
            return .failed(serverLog.lastError ?? "手机端服务启动超时（10 秒无响应）")
        }
        let controlFd = Darwin.accept(listenFd, nil, nil)
        guard controlFd >= 0 else {
            Darwin.close(videoFd)
            return .failed(serverLog.lastError ?? "控制通道连接失败")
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
        send(ControlMessage.uhidCreate(
            id: HidKeymap.keyboardId,
            vendorId: 0,
            productId: 0,
            reportDesc: HidKeymap.keyboardReportDescriptor))

        // 5.7 请求设备当前剪贴板，初始化双向同步。
        send(ControlMessage.getClipboard(copyKey: 0))

        // 6. 视频流（阻塞直到断连）
        let result = videoHandler(videoFd)
        lock.lock()
        if self.videoFd == videoFd { self.videoFd = -1; Darwin.close(videoFd) }
        lock.unlock()
        switch result {
        case .streamed:
            return .streamed
        case .noData:
            return .failed(serverLog.lastError ?? "手机端没有发来画面，连接刚建立就断开了")
        case .undecodable:
            return .failed(serverLog.lastError ?? "收到画面但无法解码（编码格式不受支持？可在设置里换 H.264）")
        }
    }

    /// 本进程里正在用的 scid（各设备会话共享），用来区分残留通道。
    private static let scidsGuard = NSLock()
    nonisolated(unsafe) private static var liveScids: Set<String> = []

    private func removeStaleReverses(keeping scid: String) {
        Self.scidsGuard.lock()
        Self.liveScids.insert(scid)
        let live = Self.liveScids
        Self.scidsGuard.unlock()
        let (_, out) = runAdb(["reverse", "--list"])
        for line in out.split(whereSeparator: \.isNewline) {
            guard let name = line.split(separator: " ").first(where: { $0.hasPrefix("localabstract:scrcpy_") }) else { continue }
            let id = String(name.dropFirst("localabstract:scrcpy_".count))
            if !live.contains(id) { _ = runAdb(["reverse", "--remove", String(name)]) }
        }
    }

    /// 强制断开当前连接（关闭 video/control socket），run 循环会自动重连，
    /// 使新的编码参数（设置页修改后）在下次连接时生效。
    func disconnect() {
        lock.lock()
        restartRequested = true
        let vfd = videoFd
        let cfd = controlFd
        let lfd = listenFd
        videoFd = -1
        controlFd = -1
        listenFd = -1
        lock.unlock()
        if vfd >= 0 { Darwin.close(vfd) }
        if cfd >= 0 { Darwin.close(cfd) }
        if lfd >= 0 { Darwin.close(lfd) }
    }

    private func isStopped() -> Bool {
        lock.lock(); defer { lock.unlock() }
        return stopped
    }

    /// 停止重连循环（关窗口 / 断开 / 退出时调用）：置位停止标志并断开当前连接。
    func stop() {
        lock.lock()
        stopped = true
        lock.unlock()
        disconnect()
    }

    /// 取出并清除「主动断开」标记：主动断开导致的断流不算失败。
    private func consumeRestartRequest() -> Bool {
        lock.lock(); defer { lock.unlock() }
        let r = restartRequested
        restartRequested = false
        return r
    }

    private static func lastLine(_ s: String) -> String {
        s.split(whereSeparator: \.isNewline).last.map(String.init) ?? "未知错误"
    }

    // MARK: - 清理

    func cleanup() {
        lock.lock()
        let fd = controlFd
        controlFd = -1
        let proc = serverProcess
        serverProcess = nil
        let scid = currentScid
        currentScid = nil
        lock.unlock()
        if fd >= 0 { Darwin.close(fd) }
        if let proc, proc.isRunning { proc.terminate() }
        guard let scid else { return }
        Self.scidsGuard.lock(); Self.liveScids.remove(scid); Self.scidsGuard.unlock()
        _ = runAdb(["reverse", "--remove", "localabstract:scrcpy_\(scid)"])
        // 只杀本会话的 server（argv 带 scid=xxx），不误伤同一台手机上别的 scrcpy。
        _ = runAdb(["shell", "pkill", "-f", "scid=\(scid)"])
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
        // run 失败时管道写端无人关闭，readDataToEndOfFile 会永久阻塞，必须提前返回。
        do { try p.run() } catch { return (-1, "无法启动 adb（\(Self.adbPath)）：\(error.localizedDescription)") }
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
        do { try p.run() } catch { return (-1, "无法启动 adb（\(adbPath)）：\(error.localizedDescription)") }
        p.waitUntilExit()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        return (p.terminationStatus, String(data: data, encoding: .utf8) ?? "")
    }

    /// 从 `adb devices -l` 解析出设备列表（含型号与未授权/离线设备）。
    static func listDevices() -> [Device] {
        let (_, out) = runAdbRaw(["devices", "-l"])
        return DeviceListParser.parse(out)
    }

    /// 手机的 ro.serialno（WiFi 连接时用来认出和 USB 是同一台手机），失败返回 nil。
    static func physicalSerial(of serial: String) -> String? {
        let (st, out) = runAdbRaw(["-s", serial, "shell", "getprop", "ro.serialno"])
        let v = out.trimmingCharacters(in: .whitespacesAndNewlines)
        guard st == 0, !v.isEmpty, !v.contains(" ") else { return nil }
        return v
    }

    /// serial 是否为 WiFi/TCP 地址（形如 `ip:port`）。
    static func isWifiSerial(_ s: String) -> Bool {
        s.contains(":")
    }

    /// 通过 USB 启用 adb over WiFi：取 WiFi IP → `adb tcpip 5555` → `adb connect ip:5555`。
    /// 成功返回 WiFi serial（`ip:5555`），之后可拔 USB；失败返回给用户看的原因，
    /// 并用 `adb usb` 把手机恢复成只走 USB（不让手机一直开着网络调试端口）。
    static func enableWifiOverUsb(usbSerial: String) -> Result<String, WifiError> {
        // 先取 IP（tcpip 会重启 adbd 断开 USB，必须在 tcpip 之前取）。
        let (_, ipOut) = runAdbRaw(["-s", usbSerial, "shell", "ip", "route"])
        guard let ip = WifiIpParser.srcIp(fromIpRouteOutput: ipOut) else {
            print("[wifi] 获取 WiFi IP 失败: \(ipOut)")
            return .failure(WifiError("手机没有连上 WiFi"))
        }
        print("[wifi] 设备 WiFi IP: \(ip)")
        let (ts, tout) = runAdbRaw(["-s", usbSerial, "tcpip", "5555"])
        guard ts == 0 else { return .failure(WifiError("开启无线调试失败：\(lastLine(tout))")) }
        // tcpip 会重启设备端 adbd，等它在网络上监听；多试几次。
        var result: Result<String, WifiError> = .failure(WifiError("连接超时"))
        for attempt in 0..<4 {
            Thread.sleep(forTimeInterval: attempt == 0 ? 2 : 1.5)
            result = connectWifi(host: ip, port: 5555)
            if case .success = result { return result }
        }
        _ = runAdbRaw(["-s", usbSerial, "wait-for-device"])
        _ = runAdbRaw(["-s", usbSerial, "usb"])
        return result
    }

    /// `adb connect` 一个 WiFi 设备，成功返回 serial，失败返回原因。
    static func connectWifi(host: String, port: Int = 5555) -> Result<String, WifiError> {
        let target = host.contains(":") ? host : "\(host):\(port)"
        let (cs, cout) = runAdbRaw(["connect", target])
        print("[wifi] connect \(target): \(cout.trimmingCharacters(in: .whitespacesAndNewlines))")
        // adb connect 失败时退出码也是 0，要看输出（"already connected to" 也算成功）。
        guard cs == 0, cout.contains("connected to"), !cout.contains("failed") else {
            return .failure(WifiError(WifiConnectFailure.message(forAdbOutput: cout, target: target)))
        }
        return .success(target)
    }
}

/// WiFi 连接失败的原因（给用户看的中文）。
struct WifiError: Error {
    let message: String
    init(_ message: String) { self.message = message }
}

/// 收集手机端 server 输出，取最后一条 ERROR/异常行作为失败原因（线程安全）。
final class ServerLog: @unchecked Sendable {
    private let lock = NSLock()
    private var buffer = ""

    func append(_ text: String) {
        lock.lock(); defer { lock.unlock() }
        buffer += text
        if buffer.count > 16_384 { buffer = String(buffer.suffix(8_192)) }
    }

    var lastError: String? {
        lock.lock(); defer { lock.unlock() }
        let line = buffer.split(whereSeparator: \.isNewline).last {
            $0.contains("ERROR") || $0.contains("Exception")
        }
        guard let line else { return nil }
        let text = line.replacingOccurrences(of: "[server] ERROR: ", with: "")
        return "手机端报错：" + text.trimmingCharacters(in: .whitespaces)
    }
}
