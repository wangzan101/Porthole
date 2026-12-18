import CryptoKit
import Darwin
import Foundation
import PortholeCore

/// 鸿蒙（HarmonyOS NEXT）手机的连接管理，对应安卓那边的 `ConnectionManager`。
///
/// 设备端用华为 uitest 的两个扩展（都从 DevEco 的 hosScrcpy jar 里来）：
/// - 投屏：`libscrcpy_server_unix_<版本>`（按 uitest 版本选，uitest 7.x 用 6.8，见 `HosComponents`）屏幕采集 + H.264 编码，
///   gRPC 跑在 abstract socket 上，经 `hdc fport` 转到 Mac 本地端口；
///   Mac 端没有 HTTP/2 客户端，用系统自带的 curl（`--http2-prior-knowledge`）拉 `ScrcpyService/onStart` 的服务端流。
/// - 控制：uitest agent，设备 tcp:8012 上的换行 JSON，触摸、滚轮、屏幕尺寸；
///   按键走 `uinput`，文字走 `uitest uiInput text`（输入见 HosConnectionManager+Input.swift）。
final class HosConnectionManager: @unchecked Sendable {
    /// 手机是谁：USB 序列号（手动填地址连的无线设备就是 ip:port）。运行锁、画质设置按它。
    let phoneSerial: String
    /// 这次连接走的线路（USB 序列号或无线 ip:port），每次重连前选一次；所有 hdc 命令都发到这里。
    /// 单独一把锁：输入代码里有拿着 `lock` 读 serial 的地方，共用会死锁。
    var serial: String { routeLock.lock(); defer { routeLock.unlock() }; return route }
    private let routeLock = NSLock()
    private var route: String
    var onState: ((ConnectionState) -> Void)?

    /// 保护下面的可变状态（agent 连接另有 agentLock）。
    let lock = NSLock()
    var stopped = false
    var restartRequested = false
    var live = Live()
    var screen: (width: Int, height: Int)?

    /// 手机上的组件文件名。带内容哈希、只增不改：手机上已有的同名文件可能被系统锁住，覆盖会报 operation not permitted。
    var castingExtension = ""
    var agentExtension = ""

    /// 当前连接占着的资源，cleanup 时释放。
    struct Live {
        var curl: Process?
        var launchers: [Process] = []
        var castPids: [String] = []
        var castPort = 0
        var castSocket = ""
        var agentPort = 0
    }

    // agent 连接：一问一答，agentLock 串行化。
    let agentLock = NSLock()
    var agentFd: Int32 = -1
    var agentBuf: [UInt8] = []
    var driverReady = false
    var lastAgentRetry = Date.distantPast

    // 输入合并：触摸移动和滚轮只留最新的，Mac 事件比手机跑得快时不会越积越多。
    var pendingMove: (x: Int, y: Int)?
    var moveScheduled = false
    var scrollAccumulator = HarmonyScrollAccumulator()
    var pendingTicks = 0
    var scrollPoint = (x: 0, y: 0)
    var scrollScheduled = false
    var pendingShell: [String] = []
    var shellWorkerBusy = false
    /// 排队中、还没发到手机的键盘按键数（按住键时系统自动重复，太多就丢，免得越积越慢）。
    var pendingKeys = 0
    /// 等着发到手机的文字段（Mac 输入法上屏的中文、⌘V）。一段要约 1 秒，发送期间新上屏的文字合进下一段；
    /// 中间夹了按键 / 触摸就另起一段，保证顺序。
    var textBatches: [String] = []
    var textBatchOpen = false
    var inFlightText = ""
    /// 还没到手机的文字（主线程外回调），镜像画面上先显示出来。
    var onPendingText: ((String) -> Void)?
    let agentQueue = DispatchQueue(label: "porthole.hos.agent", qos: .userInteractive)
    let keyQueue = DispatchQueue(label: "porthole.hos.keys", qos: .userInitiated)

    init(serial: String) {
        phoneSerial = serial
        route = serial
        signal(SIGPIPE, SIG_IGN)
    }

    private func setRoute(_ s: String) {
        routeLock.lock()
        let changed = route != s
        route = s
        routeLock.unlock()
        if changed {
            let shown = s.replacingOccurrences(of: #"(\d{1,3}\.){3}\d{1,3}"#, with: "<ip>", options: .regularExpression)
            print("[hos] 线路切换到 \(shown)")
        }
    }

    /// 手机物理屏幕尺寸（触摸坐标用的是它，不是编码后的视频尺寸）。
    var screenSize: (width: Int, height: Int)? {
        lock.lock(); defer { lock.unlock() }
        return screen
    }

    // MARK: - 重连循环

    /// 阻塞，在后台线程调用。流程和安卓的 `ConnectionManager.run` 一样：设备不在线就等，
    /// 连续失败 3 次放弃，出过画面后断开会自动重连。
    /// - onStreamStart: 每次新流开始前调用（重置解码器）。
    /// - onPacket: 视频包（在读流线程回调）。
    /// - streamResult: 这条流有没有出过画面。
    func run(onStreamStart: () -> Void,
             onPacket: @escaping @Sendable (HosCastPacket) -> Void,
             streamResult: @escaping @Sendable () -> ConnectionManager.VideoResult) {
        let serialLock = Self.runLock(for: phoneSerial)
        serialLock.lock()
        defer { serialLock.unlock() }
        var policy = ReconnectPolicy()
        var hadStream = false
        var lastReason = ""
        var waitedForDevice = false
        loop: while !isStopped() {
            var devices = Self.listTargets()
            if phoneSerial.contains(":"), devices.first(where: { $0.serial == phoneSerial })?.isOnline != true {
                _ = Hdc.run(["tconn", phoneSerial], timeout: 8)
                devices = Self.listTargets()
            }
            let wifiTwins = HosWifiTwins.wifiSerials(for: phoneSerial)
            guard let device = HosRoute.pick(phone: phoneSerial, wifiTwins: wifiTwins, devices: devices) else {
                emit(.waitingForDevice(hint: HosRoute.waitingHint(phone: phoneSerial, wifiTwins: wifiTwins, devices: devices)))
                waitedForDevice = true
                sleepUnlessStopped(1)
                continue
            }
            setRoute(device.serial)
            if waitedForDevice {
                waitedForDevice = false
                sleepUnlessStopped(1.5)
                if isStopped() { break }
            }

            let isRetry = hadStream || policy.consecutiveFailures > 0
            if isRetry { emit(.reconnecting(attempt: policy.consecutiveFailures + 1, reason: lastReason)) }
            _ = consumeRestartRequest()
            var outcome = connectAndRun(showSteps: !isRetry, onStreamStart: onStreamStart,
                                        onPacket: onPacket, streamResult: streamResult)
            cleanup()
            if isStopped() { break }
            let requested = consumeRestartRequest()
            if case .failed = outcome, requested { outcome = .streamed }
            switch outcome {
            case .streamed:
                print("[hos] 连接断开，自动重连")
                policy.recordSuccess()
                hadStream = true
                lastReason = requested ? "正在应用新设置" : "画面流中断"
                sleepUnlessStopped(0.5)
            case .failed(let reason):
                print("[hos] 连接失败: \(reason)")
                if Self.listTargets().first(where: { $0.serial == serial })?.isOnline != true {
                    // 连接途中这条线路掉了（拔线、无线闪断、tmode port 重启 hdcd）：回到开头等设备 / 换线路，不算失败，
                    // 免得连续 3 次后放弃、窗口停在一句不相干的错误上。
                    print("[hos] 线路已不在线，等设备，不计失败")
                    lastReason = "连接中断"
                    waitedForDevice = true
                    sleepUnlessStopped(1)
                    continue
                }
                lastReason = reason
                if !policy.recordFailure() {
                    emit(.failed(reason: reason))
                    break loop
                }
                sleepUnlessStopped(policy.backoff)
            }
        }
        if isStopped() { emit(.stopped) }
        print("[hos] 循环结束")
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

    private static func listTargets() -> [Device] {
        HdcTargetParser.parse(Hdc.run(["list", "targets", "-v"], timeout: 8).output)
    }

    private func emit(_ state: ConnectionState) { onState?(state) }

    func isStopped() -> Bool {
        lock.lock(); defer { lock.unlock() }
        return stopped
    }

    private func checkStopped() throws {
        if isStopped() { throw HosError("已停止") }
    }

    private func sleepUnlessStopped(_ seconds: TimeInterval) {
        let deadline = Date().addingTimeInterval(seconds)
        while !isStopped(), Date() < deadline { Thread.sleep(forTimeInterval: 0.1) }
    }

    private func consumeRestartRequest() -> Bool {
        lock.lock(); defer { lock.unlock() }
        let r = restartRequested
        restartRequested = false
        return r
    }

    /// 断开当前视频流，run 循环会自动重连（改了画质设置后用）。
    func disconnect() {
        lock.lock()
        restartRequested = true
        let curl = live.curl
        lock.unlock()
        curl?.terminate()
    }

    /// 停止重连循环。
    func stop() {
        lock.lock(); stopped = true; lock.unlock()
        disconnect()
    }

    // MARK: - 单次连接

    private func connectAndRun(showSteps: Bool,
                               onStreamStart: () -> Void,
                               onPacket: @escaping @Sendable (HosCastPacket) -> Void,
                               streamResult: @escaping @Sendable () -> ConnectionManager.VideoResult) -> ConnectionManager.Outcome {
        let step: (ConnectionStep) -> Void = { [weak self] s in if showSteps { self?.emit(.connecting(s)) } }
        let socketName = "porthole_" + String(format: "%08x", UInt32.random(in: 0..<0x80000000))
        do {
            step(.pushingServer)
            try checkStopped()
            removeStale()
            try prepareComponents()

            step(.openingTunnel)
            try setUpAgent()
            try checkStopped()
            guard let size = screenSize else { throw HosError("读不到手机屏幕尺寸") }
            // 画质按这台手机的 USB 序列号存（手动连的无线设备按 HosWifiTwins 反查）
            let params = HosCastParams.make(config: Settings.load(device: HosWifiTwins.usbSerial(for: phoneSerial) ?? phoneSerial),
                                            screenLongSide: max(size.width, size.height))

            step(.launchingServer)
            _ = Hdc.shell(serial, "power-shell wakeup", timeout: 5)
            let port = try startCasting(socketName: socketName, params: params)
            try checkStopped()

            step(.waitingForVideo)
            return try stream(port: port, onStreamStart: onStreamStart, onPacket: onPacket, streamResult: streamResult)
        } catch let e as HosError {
            return .failed(e.message)
        } catch {
            return .failed(error.localizedDescription)
        }
    }

    /// 上次 App 被强杀留下的投屏 daemon 和转发。agent daemon 不动（别的工具可能在用，也会自己退出）。
    /// 控制转发（→ tcp:8012）只拆 HosForwardStore 里记过的端口：DevEco 等工具也会建到 8012 的转发。
    private func removeStale() {
        let (_, ps) = Hdc.shell(serial, "ps -ef | grep porthole_casting | grep -v grep", timeout: 8)
        let pids = Self.pids(in: ps)
        if !pids.isEmpty {
            print("[hos] 清理残留投屏进程 \(pids)")
            _ = Hdc.shell(serial, "kill -9 \(pids.joined(separator: " "))", timeout: 8)
        }
        lock.lock(); let current = live.agentPort; lock.unlock()
        let recorded = HosForwardStore.ports(serial: serial).subtracting([current]) // 正在用的别拆
        let (_, out) = Hdc.run(["-t", serial, "fport", "ls"], timeout: 8)
        for f in HdcForward.stale(HdcForward.parse(out, serial: serial), recordedAgentPorts: recorded) {
            print("[hos] 拆掉残留转发 \(f.local) → \(f.remote)")
            _ = Hdc.run(["-t", serial, "fport", "rm", f.local, f.remote], timeout: 8) // 参数要分开传，不能拼成一个带引号的字符串
        }
        HosForwardStore.set(serial: serial, ports: current > 0 ? [current] : [])
    }

    /// `ps -ef` 输出里每行的第二列是 pid。
    static func pids(in ps: String) -> [String] {
        ps.split(whereSeparator: \.isNewline).compactMap { line in
            let t = line.split(whereSeparator: { $0 == " " || $0 == "\t" })
            guard t.count >= 2, Int(t[1]) != nil else { return nil }
            return String(t[1])
        }
    }

    static func lastLine(_ s: String) -> String {
        s.split(whereSeparator: \.isNewline).last.map(String.init) ?? "未知错误"
    }

    /// 系统分配一个空闲的本地端口（hdc fport 要指定端口号）。
    static func freePort() throws -> Int {
        let fd = Darwin.socket(AF_INET, SOCK_STREAM, 0)
        guard fd >= 0 else { throw HosError("创建本地 socket 失败") }
        defer { Darwin.close(fd) }
        var addr = sockaddr_in()
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = 0
        addr.sin_addr.s_addr = UInt32(0x7f000001).bigEndian
        var len = socklen_t(MemoryLayout<sockaddr_in>.size)
        let ok = withUnsafeMutablePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.bind(fd, $0, len) == 0 && Darwin.getsockname(fd, $0, &len) == 0
            }
        }
        guard ok else { throw HosError("找不到空闲的本地端口") }
        return Int(UInt16(bigEndian: addr.sin_port))
    }

    // MARK: 设备端组件

    private func prepareComponents() throws {
        guard Hdc.path != nil else { throw HosError("没找到 hdc。请先安装 DevEco Studio（它自带 hdc）") }
        let (_, versionOut) = Hdc.shell(serial, "/system/bin/uitest --version", timeout: 10)
        guard let uitest = UitestVersion(versionOut) else {
            if HdcOutput.isDeviceGone(versionOut) {
                throw HosError("手机连接中断（\(Self.lastLine(versionOut))）")
            }
            throw HosError("手机上没有可用的 uitest，需要 HarmonyOS NEXT 系统（\(Self.lastLine(versionOut))）")
        }
        let (_, abi) = Hdc.shell(serial, "param get const.product.cpu.abilist", timeout: 10)
        let isEmulator = abi.contains("x86_64")
        guard let castingEntry = HosComponents.castingLibrary(uitest: uitest, isEmulator: isEmulator) else {
            throw HosError(isEmulator ? "暂不支持鸿蒙模拟器（没有 x86_64 的投屏组件）" : "手机系统太旧（uitest \(uitest)），需要 HarmonyOS NEXT")
        }
        let casting = try HosAssets.component(castingEntry)
        let agent = try HosAssets.component(HosComponents.agentLibrary(isX86: false))
        let castingName = try Self.remoteName("porthole_casting", suffix: ".z.so", local: casting)
        let agentName = try Self.remoteName("porthole_agent", suffix: ".so", local: agent)
        try push(casting, to: "/data/local/tmp/" + castingName)
        try push(agent, to: "/data/local/tmp/" + agentName)
        lock.lock(); castingExtension = castingName; agentExtension = agentName; lock.unlock()
    }

    /// `<base>_<md5 前 8 位><suffix>`：内容相同文件名就相同，内容变了就换新名字。
    private static func remoteName(_ base: String, suffix: String, local: String) throws -> String {
        guard let data = FileManager.default.contents(atPath: local) else { throw HosError("读不到组件文件 \(local)") }
        let md5 = Insecure.MD5.hash(data: data).map { String(format: "%02x", $0) }.joined()
        return "\(base)_\(md5.prefix(8))\(suffix)"
    }

    /// 手机上的文件和本地一致就不推了（正在被 daemon 用着的 .so 不要去覆盖）。
    private func push(_ local: String, to remote: String) throws {
        guard let data = FileManager.default.contents(atPath: local) else { throw HosError("读不到组件文件 \(local)") }
        let md5 = Insecure.MD5.hash(data: data).map { String(format: "%02x", $0) }.joined()
        if Hdc.shell(serial, "md5sum \(remote)", timeout: 10).output.contains(md5) { return }
        let (_, out) = Hdc.run(["-t", serial, "file", "send", local, remote], timeout: 60)
        guard out.contains("finish") else { throw HosError("推送投屏组件失败：\(Self.lastLine(out))") }
    }

    // MARK: 控制通道（agent）

    private func agentListening() -> Bool {
        let (_, out) = Hdc.shell(serial, "cat /proc/net/tcp | grep -i :1F4C", timeout: 8)
        return out.contains("00000000:0000 0A")
    }

    /// 保证 agent 可用：设备上没人监听 8012 就起 daemon，建本地转发并连上，读一次屏幕尺寸。可重复调用。
    func setUpAgent() throws {
        if !agentListening() {
            guard let launcher = Hdc.spawnDetached(["-t", serial, "shell",
                "uitest start-daemon singleness --extension-name \(agentExtension)"]) else {
                throw HosError("无法启动 hdc")
            }
            lock.lock(); live.launchers.append(launcher); lock.unlock()
            var up = false
            for _ in 0..<16 {
                try checkStopped()
                Thread.sleep(forTimeInterval: 0.4)
                if agentListening() { up = true; break }
            }
            guard up else { throw HosError("手机端控制服务没有启动（8012 端口无人监听）") }
        }
        lock.lock(); var port = live.agentPort; lock.unlock()
        if port == 0 {
            port = try Self.freePort()
            let (_, out) = Hdc.run(["-t", serial, "fport", "tcp:\(port)", "tcp:8012"], timeout: 10)
            guard out.contains("OK") else { throw HosError("建立控制通道转发失败：\(Self.lastLine(out))") }
            lock.lock(); live.agentPort = port; lock.unlock()
            HosForwardStore.add(serial: serial, port: port)
        }
        try connectAgent(port: port)
        agentLock.lock(); driverReady = false; agentLock.unlock()
        guard let reply = agentCall(HosAgentRequest.displaySize()), let size = HosAgentReply.displaySize(reply) else {
            throw HosError("读不到手机屏幕尺寸")
        }
        lock.lock(); screen = size; lock.unlock()
    }

    private func connectAgent(port: Int) throws {
        let fd = Darwin.socket(AF_INET, SOCK_STREAM, 0)
        guard fd >= 0 else { throw HosError("创建本地 socket 失败") }
        var addr = sockaddr_in()
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = UInt16(port).bigEndian
        addr.sin_addr.s_addr = UInt32(0x7f000001).bigEndian
        let rc = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.connect(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard rc == 0 else { Darwin.close(fd); throw HosError("连不上手机控制通道（errno \(errno)）") }
        var tv = timeval(tv_sec: 5, tv_usec: 0)
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
        agentLock.lock()
        closeAgentLocked()
        agentFd = fd
        agentBuf.removeAll()
        agentLock.unlock()
    }

    func closeAgentLocked() {
        if agentFd >= 0 { Darwin.close(agentFd) }
        agentFd = -1
        agentBuf.removeAll()
        driverReady = false
    }

    /// 发一条 agent 请求，等一行回复；nil = 连接坏了。设备被别的工具占着（Disallow concurrent use）时短暂退避重试。
    func agentCall(_ request: Data) -> Data? {
        agentLock.lock(); defer { agentLock.unlock() }
        for attempt in 0..<12 {
            guard let line = exchangeLocked(request) else { return nil }
            if let e = HosAgentReply.exception(line), HosAgentReply.isBusy(e) {
                Thread.sleep(forTimeInterval: min(0.02, 0.0005 * pow(2, Double(attempt))))
                continue
            }
            return line
        }
        return nil
    }

    private func exchangeLocked(_ request: Data) -> Data? {
        guard agentFd >= 0 else { return nil }
        let sent = request.withUnsafeBytes { Darwin.send(agentFd, $0.baseAddress, $0.count, 0) }
        guard sent == request.count else { closeAgentLocked(); return nil }
        var chunk = [UInt8](repeating: 0, count: 4096)
        while true {
            if let idx = agentBuf.firstIndex(of: 0x0A) {
                let line = Data(agentBuf[..<idx])
                agentBuf.removeSubrange(...idx)
                return line
            }
            let n = Darwin.recv(agentFd, &chunk, chunk.count, 0)
            if n <= 0 { closeAgentLocked(); return nil }
            agentBuf.append(contentsOf: chunk[0..<n])
        }
    }

    // MARK: 投屏通道

    private func startCasting(socketName: String, params: HosCastParams) throws -> Int {
        let command = "uitest start-daemon singleness --extension-name \(castingExtension) \(params.arguments) -scrcpy_socket_name \(socketName)"
        guard let launcher = Hdc.spawnDetached(["-t", serial, "shell", command]) else { throw HosError("无法启动 hdc") }
        lock.lock(); live.launchers.append(launcher); live.castSocket = socketName; lock.unlock()
        var up = false
        for _ in 0..<20 {
            try checkStopped()
            Thread.sleep(forTimeInterval: 0.3)
            if Hdc.shell(serial, "cat /proc/net/unix | grep \(socketName)", timeout: 8).output.contains("@" + socketName) { up = true; break }
        }
        guard up else { throw HosError("手机端投屏服务没有启动（组件可能和这个系统版本不兼容）") }
        let pids = Self.pids(in: Hdc.shell(serial, "ps -ef | grep \(socketName) | grep -v grep", timeout: 8).output)
        lock.lock(); live.castPids = pids; lock.unlock()
        let port = try Self.freePort()
        let (_, out) = Hdc.run(["-t", serial, "fport", "tcp:\(port)", "localabstract:\(socketName)"], timeout: 10)
        guard out.contains("OK") else { throw HosError("建立投屏通道转发失败：\(Self.lastLine(out))") }
        lock.lock(); live.castPort = port; lock.unlock()
        return port
    }

    private func curlProcess(port: Int, method: String) -> Process {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/curl")
        p.arguments = ["--http2-prior-knowledge", "-sS", "-N",
                       "-H", "content-type: application/grpc", "-H", "te: trailers",
                       "--data-binary", "@" + HosAssets.emptyBodyPath,
                       "http://127.0.0.1:\(port)/ScrcpyService/\(method)"]
        p.standardInput = FileHandle.nullDevice
        return p
    }

    /// 请求一个关键帧。画面静止时组件不发帧，连上之后要靠它拿到第一帧；解码丢帧后也用它恢复。
    func requestKeyframe() {
        lock.lock(); let port = live.castPort; lock.unlock()
        guard port > 0 else { return }
        let p = curlProcess(port: port, method: "onRequestIDRFrame")
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        try? p.run()
    }

    private func stream(port: Int, onStreamStart: () -> Void,
                        onPacket: @escaping @Sendable (HosCastPacket) -> Void,
                        streamResult: @escaping @Sendable () -> ConnectionManager.VideoResult) throws -> ConnectionManager.Outcome {
        let curl = curlProcess(port: port, method: "onStart")
        let out = Pipe(), err = Pipe()
        curl.standardOutput = out
        curl.standardError = err
        let errLog = ByteCollector()
        err.fileHandleForReading.readabilityHandler = { h in
            let d = h.availableData
            if d.isEmpty { h.readabilityHandler = nil } else { errLog.append(d) }
        }
        onStreamStart()
        do { try curl.run() } catch { throw HosError("无法启动 curl：\(error.localizedDescription)") }
        lock.lock(); live.curl = curl; lock.unlock()

        let packets = Counter()
        let fpsMeter = FpsMeter.enabled ? FpsMeter() : nil
        // 连上后主动要关键帧；0.6 秒还没来数据就再要一次。
        DispatchQueue.global().asyncAfter(deadline: .now() + 0.6) { [weak self] in self?.requestKeyframe() }
        DispatchQueue.global().asyncAfter(deadline: .now() + 2.5) { [weak self] in
            if packets.value == 0 { self?.requestKeyframe() }
        }
        // 首帧看门狗：10 秒内没数据、或有数据但解不出画面就放弃本次连接。
        DispatchQueue.global().asyncAfter(deadline: .now() + 10) {
            if packets.value == 0 || streamResult() != .streamed { curl.terminate() }
        }

        var buffer = GrpcMessageBuffer()
        let handle = out.fileHandleForReading
        while true {
            let data = handle.availableData
            if data.isEmpty { break }
            for message in buffer.append([UInt8](data)) {
                guard let packet = HosCastPacket.parse(message) else { continue }
                packets.increment()
                fpsMeter?.record(pts: packet.pts, isConfig: packet.isConfig)
                onPacket(packet)
            }
            if buffer.isCorrupt { curl.terminate(); break }
        }
        curl.waitUntilExit()
        err.fileHandleForReading.readabilityHandler = nil
        print("[hos] 流结束，共 \(packets.value) 包，curl 退出码 \(curl.terminationStatus)")
        if isStopped() { return .failed("已停止") }
        switch streamResult() {
        case .streamed:
            return .streamed
        case .noData:
            let why = errLog.string.trimmingCharacters(in: .whitespacesAndNewlines)
            return .failed(why.isEmpty ? "手机端没有发来画面，连接刚建立就断开了" : "投屏通道出错：\(Self.lastLine(why))")
        case .undecodable:
            return .failed("收到画面但无法解码")
        }
    }

    // MARK: - 清理

    /// 释放这次连接的资源：停流、杀掉本次起的投屏 daemon（只杀自己的 pid）、拆转发。agent daemon 留着。
    func cleanup() {
        lock.lock()
        let l = live
        live = Live()
        screen = nil
        pendingMove = nil
        pendingTicks = 0
        pendingShell.removeAll()
        textBatches.removeAll()
        textBatchOpen = false
        inFlightText = ""
        lock.unlock()
        onPendingText?("")
        l.curl?.terminate()
        for p in l.launchers where p.isRunning { p.terminate() }
        if agentFd >= 0 { Darwin.shutdown(agentFd, SHUT_RDWR) } // 唤醒可能还卡在 recv 的输入线程
        agentLock.lock(); closeAgentLocked(); agentLock.unlock()
        if !l.castPids.isEmpty { _ = Hdc.shell(serial, "kill -9 \(l.castPids.joined(separator: " "))", timeout: 8) }
        if l.castPort > 0 { _ = Hdc.run(["-t", serial, "fport", "rm", "tcp:\(l.castPort)", "localabstract:\(l.castSocket)"], timeout: 8) }
        if l.agentPort > 0 {
            _ = Hdc.run(["-t", serial, "fport", "rm", "tcp:\(l.agentPort)", "tcp:8012"], timeout: 8)
            HosForwardStore.remove(serial: serial, port: l.agentPort)
        }
    }
}

final class Counter: @unchecked Sendable {
    private let lock = NSLock()
    private var n = 0
    func increment() { lock.lock(); n += 1; lock.unlock() }
    var value: Int { lock.lock(); defer { lock.unlock() }; return n }
}
