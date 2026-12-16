import Foundation
import Darwin
import PortholeCore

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
    private var audioFd: Int32 = -1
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
    func run(videoHandler: (Int32) -> VideoResult, audioHandler: (@Sendable (Int32) -> Void)? = nil) {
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
            var outcome = connectAndRun(showSteps: !isRetry, videoHandler: videoHandler, audioHandler: audioHandler)
            cleanup()
            if isStopped() { break }
            let requested = consumeRestartRequest()
            if case .failed = outcome, requested { outcome = .streamed }
            switch outcome {
            case .streamed:
                print("[reconnect] 连接断开，自动重连")
                // 本来就要重连，换键盘模式这件事下一轮自然生效；清掉标记免得留给以后的失败。
                _ = consumeUhidJustDisabled()
                policy.recordSuccess()
                hadStream = true
                lastReason = requested ? "正在应用新设置" : "画面流中断"
                sleepUnlessStopped(0.5)
            case .failed(let reason):
                print("[reconnect] 连接失败: \(reason)")
                lastReason = reason
                // 刚认出手机不支持 UHID：换成 SDK 键盘马上重连，不算一次失败。
                // 下一轮不会再发 uhidCreate，所以不会在这里打转。
                if consumeUhidJustDisabled() {
                    sleepUnlessStopped(0.3)
                    continue loop
                }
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

    /// 完成一次完整连接：push → listen（系统分配端口，多设备互不冲突）→ reverse → spawn(stay_awake=true) → accept(video[,audio],control) → 回调 videoHandler/audioHandler。
    func connectAndRun(
        showSteps: Bool,
        videoHandler: (Int32) -> VideoResult,
        audioHandler: (@Sendable (Int32) -> Void)? = nil
    ) -> Outcome {
        let step: (ConnectionStep) -> Void = { [weak self] s in if showSteps { self?.emit(.connecting(s)) } }
        let scid = String(format: "%08x", UInt32.random(in: 0..<0x80000000))
        let audioEnabled = AppPreferences.audioForwarding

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
        let audioArgs = audioEnabled ? "audio=true audio_source=output audio_codec=raw" : "audio=false"
        spawn.arguments = ["-s", serial, "shell",
            "CLASSPATH=/data/local/tmp/scrcpy-server.jar app_process / com.genymobile.scrcpy.Server \(Self.scrcpyVersion) scid=\(scid) log_level=info \(audioArgs) stay_awake=true video_codec=\(cfg.codec) max_size=\(cfg.maxSize) video_bit_rate=\(cfg.bitRate) max_fps=\(cfg.maxFps)"]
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

        // 5. accept video + [audio] + control（严格按 scrcpy DesktopConnection 顺序）
        step(.waitingForVideo)
        let videoFd = Darwin.accept(listenFd, nil, nil)
        guard videoFd >= 0 else {
            if isStopped() { return .failed("已停止") }
            return .failed(diagnose(serverLog)?.message ?? "手机端服务启动超时（10 秒无响应）")
        }
        var audioFd: Int32 = -1
        if audioEnabled {
            audioFd = Darwin.accept(listenFd, nil, nil)
            guard audioFd >= 0 else {
                Darwin.close(videoFd)
                if isStopped() { return .failed("已停止") }
                return .failed(diagnose(serverLog)?.message ?? "音频通道连接失败")
            }
        }
        let controlFd = Darwin.accept(listenFd, nil, nil)
        guard controlFd >= 0 else {
            Darwin.close(videoFd)
            if audioFd >= 0 { Darwin.close(audioFd) }
            return .failed(diagnose(serverLog)?.message ?? "控制通道连接失败")
        }
        print("[socket] accept video=\(videoFd) audio=\(audioFd) control=\(controlFd)")
        lock.lock()
        self.controlFd = controlFd
        self.audioFd = audioFd
        self.videoFd = videoFd
        lock.unlock()

        // 5.4 读音频 socket（独立线程，不阻塞视频流）。
        // listenFd 设了 10s SO_RCVTIMEO，accept 出来的 audioFd/controlFd 在 macOS 上会继承超时，
        // 必须清零，否则手机静止 10 秒不播声音就会导致音频线程超时退出。
        var noTimeout = timeval(tv_sec: 0, tv_usec: 0)
        Darwin.setsockopt(controlFd, SOL_SOCKET, SO_RCVTIMEO, &noTimeout, socklen_t(MemoryLayout<timeval>.size))
        if audioFd >= 0 {
            Darwin.setsockopt(audioFd, SOL_SOCKET, SO_RCVTIMEO, &noTimeout, socklen_t(MemoryLayout<timeval>.size))
            let capturedAudioFd = audioFd
            DispatchQueue.global(qos: .userInteractive).async {
                if let audioHandler {
                    audioHandler(capturedAudioFd)
                } else {
                    var dump = [UInt8](repeating: 0, count: 4096)
                    while Darwin.recv(capturedAudioFd, &dump, dump.count, 0) > 0 {}
                }
            }
        }

        // 5.5 读控制 socket（server → client 消息，如 UHID_OUTPUT/剪贴板）。
        // 不读会导致 server 发送缓冲累积、阻塞进而断开整个连接。
        startControlDrain(controlFd)

        // 5.6 注册 UHID 物理键盘：让 Android 认为存在物理键盘，从而软键盘不弹出，
        // 英文/数字/中文都可直接经键盘输入（中文依赖手机端 IME 的拼音组合）。
        // 手机打不开 /dev/uhid 时，server 的控制线程会抛 IOException 并以 fatalError 退出，
        // 整个会话当场断掉；所以先探测，不支持就退回 SDK 键盘（能打字，但手机会弹软键盘）。
        if resolveKeyboardMode() == .uhid {
            send(ControlMessage.uhidCreate(
                id: HidKeymap.keyboardId,
                vendorId: 0,
                productId: 0,
                reportDesc: HidKeymap.keyboardReportDescriptor))
        }

        // 5.7 请求设备当前剪贴板，初始化双向同步。
        send(ControlMessage.getClipboard(copyKey: 0))

        // 6. 视频流（阻塞直到断连）
        let result = videoHandler(videoFd)
        lock.lock()
        if self.videoFd == videoFd { self.videoFd = -1; Darwin.close(videoFd) }
        if audioFd >= 0, self.audioFd == audioFd { self.audioFd = -1; Darwin.close(audioFd) }
        lock.unlock()
        switch result {
        case .streamed:
            // 出过画面也要看日志：UHID 注册失败和第一帧到达是并发的，先出帧后断流时
            // 这里是唯一能认出「要换键盘模式」的地方，否则会一直在 UHID 模式下反复重连。
            diagnose(serverLog, waitForOutput: false)
            return .streamed
        case .noData:
            return .failed(diagnose(serverLog)?.message ?? "手机端没有发来画面，连接刚建立就断开了")
        case .undecodable:
            return .failed(diagnose(serverLog)?.message ?? "收到画面但无法解码（编码格式不受支持？可在设置里换 H.264）")
        }
    }

    // MARK: - 键盘模式

    enum KeyboardMode {
        /// UHID 物理键盘：手机不弹软键盘，需要手机上有可读写的 `/dev/uhid`。
        case uhid
        /// 注入 AKEYCODE：所有机型都能用，但手机会弹软键盘。
        case sdk
    }

    private var keyboardModeStorage: KeyboardMode = .uhid
    /// 本次 run 循环里刚发现 UHID 不可用，下一轮换 SDK 键盘重连，这次失败不计入重试次数。
    private var uhidJustDisabled = false

    /// 当前连接用的键盘模式（MirrorSession 据此决定按键怎么发）。
    var keyboardMode: KeyboardMode {
        lock.lock(); defer { lock.unlock() }
        return keyboardModeStorage
    }

    /// 决定这次连接用哪种键盘，并记下来供 MirrorSession 查询。
    private func resolveKeyboardMode() -> KeyboardMode {
        let mode: KeyboardMode = Self.uhidAvailable(serial: serial, key: settingsKey()) ? .uhid : .sdk
        lock.lock(); keyboardModeStorage = mode; lock.unlock()
        if mode == .sdk { print("[uhid] \(serial) 不支持 UHID，使用 SDK 键盘") }
        return mode
    }

    private static let uhidCacheGuard = NSLock()
    /// 每台手机（按 ro.serialno）探测一次就够了，USB / WiFi 两种接法共用结果。
    nonisolated(unsafe) private static var uhidSupportCache: [String: Bool] = [:]

    private static func uhidAvailable(serial: String, key: String) -> Bool {
        // 排查用：在支持 UHID 的机器上强制走 SDK 键盘，验证回退路径。
        if ProcessInfo.processInfo.environment["PORTHOLE_FORCE_SDK_KEYBOARD"] == "1" { return false }
        uhidCacheGuard.lock()
        let cached = uhidSupportCache[key]
        uhidCacheGuard.unlock()
        if let cached { return cached }

        // DAC 不允许时这里就能挡掉；SELinux 拦截的情况 test 看不出来，靠连接失败后的日志兜底。
        let (st, out) = runAdbRaw(["-s", serial, "shell",
                                   "test -r /dev/uhid && test -w /dev/uhid && echo \(ServerErrorClassifier.uhidProbeToken)"])
        let ok = st == 0 && ServerErrorClassifier.uhidProbeSucceeded(out)
        setUhidSupport(ok, for: key)
        return ok
    }

    private static func setUhidSupport(_ supported: Bool, for key: String) {
        uhidCacheGuard.lock(); uhidSupportCache[key] = supported; uhidCacheGuard.unlock()
    }

    /// 诊断服务端日志；认出 UHID 打不开时记下这台手机不支持，下次连接自动换 SDK 键盘。
    @discardableResult
    private func diagnose(_ log: ServerLog, waitForOutput: Bool = true) -> ServerErrorClassifier.Diagnosis? {
        // server 的输出经管道异步读入，连接刚断时日志可能还没到，稍等一下再判断。
        if waitForOutput, !isStopped() {
            let deadline = Date().addingTimeInterval(1)
            while log.isEmpty, Date() < deadline { Thread.sleep(forTimeInterval: 0.05) }
        }
        guard let d = ServerErrorClassifier.diagnose(log.snapshot()) else { return nil }
        if d.kind == .uhidUnavailable {
            print("[uhid] \(serial) 打不开 /dev/uhid，改用 SDK 键盘重连")
            Self.setUhidSupport(false, for: settingsKey())
            lock.lock(); uhidJustDisabled = true; lock.unlock()
        }
        return d
    }

    private func consumeUhidJustDisabled() -> Bool {
        lock.lock(); defer { lock.unlock() }
        let v = uhidJustDisabled
        uhidJustDisabled = false
        return v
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
        let afd = audioFd
        let cfd = controlFd
        let lfd = listenFd
        videoFd = -1
        audioFd = -1
        controlFd = -1
        listenFd = -1
        lock.unlock()
        if vfd >= 0 { Darwin.close(vfd) }
        if afd >= 0 { Darwin.close(afd) }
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
        let afd = audioFd
        audioFd = -1
        let fd = controlFd
        controlFd = -1
        let proc = serverProcess
        serverProcess = nil
        let scid = currentScid
        currentScid = nil
        lock.unlock()
        if afd >= 0 { Darwin.close(afd) }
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
    private func runAdb(_ args: [String], timeout: TimeInterval = 20) -> (Int32, String) {
        Self.runAdbRaw(["-s", serial] + args, timeout: timeout)
    }

    // MARK: - WiFi 无线连接

    /// 不带 `-s` 前缀的 adb 命令（`adb connect` / `adb devices` 等），带超时保护避免僵死进程卡住 UI。
    @discardableResult
    static func runAdbRaw(_ args: [String], timeout: TimeInterval = 12) -> (Int32, String) {
        runProcess(adbPath, args: args, timeout: timeout, label: "adb")
    }

    private static func runProcess(_ executablePath: String, args: [String], timeout: TimeInterval, label: String) -> (Int32, String) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: executablePath)
        p.arguments = args
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = pipe
        let done = DispatchSemaphore(value: 0)
        p.terminationHandler = { _ in done.signal() }
        // run 失败时管道写端无人关闭，readDataToEndOfFile 会永久阻塞，必须提前返回。
        do { try p.run() } catch { return (-1, "无法启动 \(label)（\(executablePath)）：\(error.localizedDescription)") }

        final class DataBox: @unchecked Sendable {
            var data = Data()
        }
        let box = DataBox()
        let readGroup = DispatchGroup()
        readGroup.enter()
        DispatchQueue.global(qos: .utility).async {
            box.data = pipe.fileHandleForReading.readDataToEndOfFile()
            readGroup.leave()
        }

        if done.wait(timeout: .now() + timeout) == .timedOut {
            p.terminate()
            if done.wait(timeout: .now() + 1) == .timedOut {
                kill(p.processIdentifier, SIGKILL)
            }
            _ = readGroup.wait(timeout: .now() + 1)
            return (-1, "timed out: \(label) 响应超时，请重试或检查网络连接")
        }
        _ = readGroup.wait(timeout: .now() + 2)
        return (p.terminationStatus, String(data: box.data, encoding: .utf8) ?? "")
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

    /// 通过 USB 启用 adb over WiFi/热点：取最匹配的无线 IP → `adb tcpip 5555` → `adb connect ip:5555`。
    /// 成功返回 WiFi serial（`ip:5555`），之后可拔 USB；失败返回给用户看的原因，
    /// 并用 `adb usb` 把手机恢复成只走 USB（不让手机一直开着网络调试端口）。
    static func enableWifiOverUsb(usbSerial: String) -> Result<String, WifiError> {
        // 先取全量网卡与路由 IP（tcpip 会重启 adbd 断开 USB，必须在 tcpip 之前取）。
        let marker = "__PORTHOLE_ROUTE__"
        let (_, netOut) = runAdbRaw(["-s", usbSerial, "shell", "ip -4 addr show; echo \(marker); ip route"])
        let sections = netOut.components(separatedBy: marker)
        let ipAddrOut = sections.first ?? ""
        let ipRouteOut = sections.count > 1 ? sections[1] : ""
        let subnets = hostSubnets()
        guard let ip = WifiIpParser.bestWirelessIp(
            ipAddrOutput: ipAddrOut,
            ipRouteOutput: ipRouteOut,
            preferredHostSubnets: subnets
        ) else {
            print("[wifi] 获取无线/热点 IP 失败: \(netOut)")
            return .failure(WifiError("手机没有连上 WiFi，也没有开启可用热点"))
        }
        print("[wifi] 选中设备无线 IP: \(ip)")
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

    /// 枚举 Mac 本机活跃 IPv4 接口（排除 lo0），供与手机网卡做同子网匹配。
    static func hostSubnets() -> [HostSubnet] {
        var ifaddrPtr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddrPtr) == 0, let firstAddr = ifaddrPtr else { return [] }
        defer { freeifaddrs(ifaddrPtr) }

        var subnets: [HostSubnet] = []
        var ptr: UnsafeMutablePointer<ifaddrs>? = firstAddr
        while let current = ptr {
            let flags = Int32(current.pointee.ifa_flags)
            let isUp = (flags & IFF_UP) != 0
            let isLoopback = (flags & IFF_LOOPBACK) != 0
            if isUp, !isLoopback,
               let addr = current.pointee.ifa_addr,
               addr.pointee.sa_family == UInt8(AF_INET),
               let mask = current.pointee.ifa_netmask {
                let ipStr = ipv4String(from: addr)
                let maskStr = ipv4String(from: mask)
                if let ipStr, let maskStr, !WifiIpParser.isIgnoredIp(ipStr) {
                    subnets.append(HostSubnet(ip: ipStr, netmask: maskStr))
                }
            }
            ptr = current.pointee.ifa_next
        }
        return subnets
    }

    private static func ipv4String(from sa: UnsafePointer<sockaddr>) -> String? {
        var addrIn = sockaddr_in()
        memcpy(&addrIn, sa, MemoryLayout<sockaddr_in>.size)
        var buf = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
        guard inet_ntop(AF_INET, &addrIn.sin_addr, &buf, socklen_t(INET_ADDRSTRLEN)) != nil else { return nil }
        let bytes = buf.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }
        return String(decoding: bytes, as: UTF8.self)
    }

    /// 优先读取 Mac Wi-Fi 网卡对应的网关 IP（避免同时插着有线网口时误抓成网口网关）。
    static func currentDefaultGateway() -> String? {
        let (hwStatus, hwOut) = runProcess("/usr/sbin/networksetup", args: ["-listallhardwareports"], timeout: 4, label: "networksetup")
        if hwStatus == 0, let wifiIface = WifiIpParser.parseWifiInterfaceName(fromHardwarePortsOutput: hwOut) {
            let (ipStatus, routerOut) = runProcess("/usr/sbin/ipconfig", args: ["getoption", wifiIface, "router"], timeout: 4, label: "ipconfig")
            let router = routerOut.trimmingCharacters(in: .whitespacesAndNewlines)
            if ipStatus == 0, WifiIpParser.ipv4ToUInt32(router) != nil, !WifiIpParser.isIgnoredIp(router) {
                return router
            }
            let (nsStatus, nsOut) = runProcess("/usr/sbin/netstat", args: ["-rn", "-f", "inet"], timeout: 4, label: "netstat")
            if nsStatus == 0, let gw = WifiIpParser.parseWifiGateway(fromNetstatOutput: nsOut, wifiInterface: wifiIface) {
                return gw
            }
        }
        let (rtStatus, rtOut) = runProcess("/sbin/route", args: ["-n", "get", "default"], timeout: 4, label: "route")
        guard rtStatus == 0 else { return nil }
        return WifiIpParser.parseDefaultGateway(fromRouteGetOutput: rtOut)
    }

    /// 音频流切换到 remote_submix 后，将虚拟通道的媒体音量拉至满格（0 dB 无衰减）。
    /// Android 分别保存 speaker 与 remote_submix 的音量，因此不会改变断开镜像后手机自己的外放音量。
    static func ensureRemoteSubmixAudible(serial: String) {
        let (ds, dout) = runAdbRaw(["-s", serial, "shell", "dumpsys audio | grep -A 10 'STREAM_MUSIC:'"], timeout: 5)
        guard ds == 0, dout.contains("remote_submix") else { return }
        let (gs, gout) = runAdbRaw(["-s", serial, "shell", "cmd media_session volume --stream 3 --get"], timeout: 5)
        guard gs == 0, let vol = AudioStreamParser.parseVolumeRange(fromMediaSessionOutput: gout) else { return }
        if vol.current < vol.max {
            _ = runAdbRaw(["-s", serial, "shell", "cmd media_session volume --stream 3 --set \(vol.max)"], timeout: 5)
            print("[audio] 已将 \(serial) 的 remote_submix 媒体音量从 \(vol.current) 调至 \(vol.max)（不影响手机外放音量）")
        }
    }

    /// 执行 Android 11+ 无线调试配对（`adb pair <ip:port> <code>`）。
    static func pairWifi(hostPort: String, code: String) -> Result<String, WifiError> {
        let target = hostPort.trimmingCharacters(in: .whitespacesAndNewlines)
        let pairingCode = code.trimmingCharacters(in: .whitespacesAndNewlines)
        guard target.contains(":") else {
            return .failure(WifiError("请填写配对地址与端口，例如 192.168.43.1:37123"))
        }
        guard !pairingCode.isEmpty else {
            return .failure(WifiError("请输入 6 位无线配对码"))
        }
        let (ps, pout) = runAdbRaw(["pair", target, pairingCode])
        print("[wifi] pair \(target): \(pout.trimmingCharacters(in: .whitespacesAndNewlines))")
        if ps == 0, pout.lowercased().contains("successfully paired") {
            return .success(target)
        }
        return .failure(WifiError(WifiPairFailure.message(forAdbOutput: pout, target: target)))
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

    var isEmpty: Bool {
        lock.lock(); defer { lock.unlock() }
        return buffer.isEmpty
    }

    /// 当前已读到的全部输出，交给 `ServerErrorClassifier` 判断。
    func snapshot() -> String {
        lock.lock(); defer { lock.unlock() }
        return buffer
    }
}
