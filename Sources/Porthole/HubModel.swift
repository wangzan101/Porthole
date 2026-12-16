import CoreGraphics
import Foundation
import Observation
import PortholeCore

/// 设备数据中心：设备列表（track-devices 推送）、每台设备的镜像状态、编码设置、无线连接操作。
/// 控制台窗口和菜单栏图标共用这一个模型。
@MainActor @Observable
final class HubModel {
    /// adb 报告的原始设备列表。
    private(set) var devices: [Device] = []
    /// 展示用的行：同一台手机的 USB + WiFi 合并。
    private(set) var entries: [DeviceEntry] = []
    private(set) var hasLoaded = false

    /// 正在镜像的设备 → 连接状态（会话结束即移除）。
    var sessionStates: [String: ConnectionState] = [:] {
        didSet { if Set(oldValue.keys) != Set(sessionStates.keys) { regroup() } }
    }

    /// 正在执行「切换为无线」的 USB serial。
    private(set) var switchingToWifi: Set<String> = []
    /// 列表下方的一次性提示（成功 / 失败）。
    private(set) var notice: (text: String, isError: Bool)?

    /// 无线连接输入框与热点快捷连接。
    var manualHost = ""
    private(set) var manualBusy = false
    private(set) var manualError: String?
    private(set) var hotspotGateway: String?
    private(set) var hotspotBusy = false
    /// 无数据线配对（adb pair）。
    var showPairingPanel = false
    var pairHost = ""
    var pairCode = ""
    private(set) var pairBusy = false
    private(set) var pairError: String?
    private(set) var pairNotice: String?

    /// 默认编码设置（没单独设置过的手机都用它）。
    private(set) var defaultConfig = Settings.load()
    /// 单独设置过的手机：settingsKey → 设置。
    private(set) var deviceConfigs = Settings.loadDeviceOverrides()
    /// 插上 USB 自动开始镜像。
    var autoMirrorUsb = AppPreferences.autoMirrorUsb {
        didSet { AppPreferences.autoMirrorUsb = autoMirrorUsb }
    }
    /// 息屏镜像：镜像期间关掉手机屏幕（所有手机共用，立刻生效）。
    var screenOffWhileMirroring = AppPreferences.screenOffWhileMirroring {
        didSet {
            guard screenOffWhileMirroring != oldValue else { return }
            AppPreferences.screenOffWhileMirroring = screenOffWhileMirroring
            onScreenOffChanged?(screenOffWhileMirroring)
        }
    }
    /// 息屏镜像开关变了（新值）。
    @ObservationIgnored var onScreenOffChanged: ((Bool) -> Void)?
    /// 声音转发到 Mac：镜像时手机静音，由 Mac 播放（需要重连生效）。
    var audioForwarding = AppPreferences.audioForwarding {
        didSet {
            guard audioForwarding != oldValue else { return }
            AppPreferences.audioForwarding = audioForwarding
            onAudioForwardingChanged?(audioForwarding)
        }
    }
    /// 声音转发开关变了（新值）。
    @ObservationIgnored var onAudioForwardingChanged: ((Bool) -> Void)?
    /// 查到的新版本（nil = 没有）：控制台顶部的提示条、菜单栏和镜像窗口的小圆点都看它。
    var availableUpdate: (version: String, notes: String)?
    /// 点了「更新」：直接下载安装。
    @ObservationIgnored var onInstallUpdate: (() -> Void)?
    /// 点了提示条上的关闭：跳过这个版本。
    @ObservationIgnored var onSkipUpdate: (() -> Void)?
    /// 设备列表刚更新完（更新重开后用来接回之前的镜像）。
    @ObservationIgnored var onDevicesUpdated: (() -> Void)?
    /// 每天自动检查新版本。
    var autoCheckUpdates = AppPreferences.autoCheckUpdates {
        didSet { AppPreferences.autoCheckUpdates = autoCheckUpdates }
    }
    /// 滚动速度滑块位置（所有手机共用，立刻生效）。
    var scrollSpeed = AppPreferences.scrollSpeed {
        didSet { AppPreferences.scrollSpeed = scrollSpeed }
    }
    /// 镜像中手机的实时缩略图（serial → 图）；只在控制台可见时刷新，会话结束即移除。
    var thumbnails: [String: CGImage] = [:]
    /// 控制台窗口是否可见（看不见时不刷新缩略图）。
    var consoleVisible = false
    /// 从镜像窗口 ⚙️ 跳过来时要突出显示的那一行（serial），片刻后自动清除。
    private(set) var highlightedSerial: String?
    @ObservationIgnored private var highlightTask: Task<Void, Never>?

    @ObservationIgnored var onConnect: ((Device) -> Void)?
    @ObservationIgnored var onDisconnect: ((String) -> Void)?
    @ObservationIgnored var onShowMirror: ((String) -> Void)?
    @ObservationIgnored var onReconnect: ((String) -> Void)?
    /// 给某台正在镜像的手机发导航键（serial, AKEYCODE）。
    @ObservationIgnored var onNavKey: ((String, UInt32) -> Void)?
    /// 编码设置变了：参数为 settingsKey；nil 表示默认设置变了。
    @ObservationIgnored var onVideoConfigChanged: ((String?) -> Void)?
    /// 新插入（或刚授权）的 USB 设备，用于「插上自动镜像」。启动时已在的设备不算。
    @ObservationIgnored var onUsbAttached: (([Device]) -> Void)?

    @ObservationIgnored private let tracker = DeviceTracker()
    /// WiFi serial → 手机 ro.serialno，用来认出「同一台手机」。
    @ObservationIgnored private var physicalSerials: [String: String] = [:]
    @ObservationIgnored private var lookingUp: Set<String> = []

    func start() {
        tracker.onChange = { [weak self] list in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.update(list) } }
        }
        tracker.start()
        refreshNetworkContext()
    }

    func stop() {
        tracker.stop()
    }

    func isMirroring(_ serial: String) -> Bool { sessionStates[serial] != nil }

    // MARK: - 编码设置

    /// 某个连接对应的设置 key：手机的 ro.serialno。USB serial 本身就是；WiFi 用查到的 ro.serialno，
    /// 还没查到时先用 WiFi serial（与 ConnectionManager.settingsKey 一致）。
    func settingsKey(for serial: String) -> String {
        ConnectionManager.isWifiSerial(serial) ? (physicalSerials[serial] ?? serial) : serial
    }

    func config(forKey key: String) -> VideoConfig { deviceConfigs[key] ?? defaultConfig }

    func hasOwnConfig(_ key: String) -> Bool { deviceConfigs[key] != nil }

    func setConfig(_ config: VideoConfig, forKey key: String) {
        let change = DeviceOverrideChange.set(config, current: deviceConfigs[key], default: defaultConfig)
        guard change != .none else { return }
        deviceConfigs[key] = config
        Settings.save(config, device: key)
        if change == .saveAndReconnect { onVideoConfigChanged?(key) }
    }

    /// 删掉这台手机的单独设置，改回跟随默认；正在镜像的会重连生效。
    func clearConfig(forKey key: String) {
        guard deviceConfigs.removeValue(forKey: key) != nil else { return }
        Settings.removeDeviceOverride(key)
        onVideoConfigChanged?(key)
    }

    func setDefaultConfig(_ config: VideoConfig) {
        guard config != defaultConfig else { return }
        defaultConfig = config
        Settings.save(config)
        onVideoConfigChanged?(nil)
    }

    /// 控制台里突出显示某一行（镜像窗口点 ⚙️ 时）。
    func highlight(_ serial: String) {
        highlightedSerial = serial
        highlightTask?.cancel()
        highlightTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1.6))
            guard !Task.isCancelled else { return }
            self?.highlightedSerial = nil
        }
    }

    private func update(_ list: [Device]) {
        let previous = devices
        let wasLoaded = hasLoaded
        if list != devices { devices = list }
        hasLoaded = true
        resolvePhysicalSerials()
        regroup()
        if wasLoaded {
            let fresh = DeviceGrouping.newlyOnlineUsb(previous: previous, current: list)
                .filter { !switchingToWifi.contains($0.serial) }
            if !fresh.isEmpty { onUsbAttached?(fresh) }
        }
        onDevicesUpdated?()
    }

    private func regroup() {
        let e = DeviceGrouping.entries(devices, physicalSerials: physicalSerials, pinned: Set(sessionStates.keys))
        if e != entries { entries = e }
    }

    /// 后台查 WiFi 设备的 ro.serialno（每个 serial 只查一次）。
    private func resolvePhysicalSerials() {
        for d in devices where d.isWifi && d.isOnline && physicalSerials[d.serial] == nil && !lookingUp.contains(d.serial) {
            let serial = d.serial
            lookingUp.insert(serial)
            Task {
                let phys = await Task.detached { ConnectionManager.physicalSerial(of: serial) }.value
                lookingUp.remove(serial)
                guard let phys else { return }
                physicalSerials[serial] = phys
                regroup()
            }
        }
    }

    // MARK: - 无线

    /// USB 设备一键开启无线调试并连上（之后可拔线）。
    func switchToWifi(_ device: Device) async {
        guard device.isUsb, !switchingToWifi.contains(device.serial) else { return }
        switchingToWifi.insert(device.serial)
        notice = nil
        let usb = device.serial
        let result = await Task.detached { ConnectionManager.enableWifiOverUsb(usbSerial: usb) }.value
        // tcpip / usb 会让 USB 设备短暂掉线再回来，别把它当成「新插入」触发自动镜像。
        try? await Task.sleep(for: .seconds(2))
        switchingToWifi.remove(device.serial)
        switch result {
        case .success(let wifi):
            physicalSerials[wifi] = usb
            regroup()
            notice = ("\(device.displayName) 已通过 WiFi 连接（\(wifi)），现在可以拔掉数据线", false)
        case .failure(let e):
            notice = ("\(device.displayName) 切换无线失败：\(e.message)", true)
        }
    }

    /// 断开一个 WiFi 连接（adb disconnect）。
    func disconnectWifi(_ serial: String) {
        if isMirroring(serial) { onDisconnect?(serial) }
        Task.detached { _ = ConnectionManager.runAdbRaw(["disconnect", serial]) }
    }

    func dismissNotice() { notice = nil }

    /// 刷新 Mac 当前网络上下文（检测当前热点/路由器网关 IP）。
    func refreshNetworkContext() {
        Task {
            let gw = await Task.detached { ConnectionManager.currentDefaultGateway() }.value
            if hotspotGateway != gw { hotspotGateway = gw }
        }
    }

    /// 一键连接当前热点/网关手机（默认 5555 端口），成功后直接开始镜像。
    func connectHotspotGateway() async {
        guard !hotspotBusy, !manualBusy else { return }
        hotspotBusy = true
        manualError = nil
        let gw = await Task.detached { ConnectionManager.currentDefaultGateway() }.value
        hotspotGateway = gw
        guard let gw else {
            hotspotBusy = false
            manualError = "未检测到默认网关，请先让 Mac 连上手机热点或 WiFi"
            return
        }
        let ok = await connectWifiAndStart(host: gw, isHotspotShortcut: true)
        hotspotBusy = false
        if ok { manualHost = "" }
    }

    /// 手动 `adb connect`，成功后直接开始镜像。
    func connectManual() async {
        let host = manualHost.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !host.isEmpty, !manualBusy, !hotspotBusy else { return }
        manualBusy = true
        manualError = nil
        let ok = await connectWifiAndStart(host: host, isHotspotShortcut: false)
        manualBusy = false
        if ok { manualHost = "" }
    }

    /// 执行 Android 11+ 无线调试配对（`adb pair`）。
    func pairWifi() async {
        guard !pairBusy else { return }
        pairBusy = true
        pairError = nil
        pairNotice = nil
        let hostPort = pairHost.trimmingCharacters(in: .whitespacesAndNewlines)
        let code = pairCode.trimmingCharacters(in: .whitespacesAndNewlines)
        let result = await Task.detached { ConnectionManager.pairWifi(hostPort: hostPort, code: code) }.value
        pairBusy = false
        switch result {
        case .success:
            pairCode = ""
            if let ip = hostPort.split(separator: ":").first, manualHost.trimmingCharacters(in: .whitespaces).isEmpty {
                manualHost = "\(ip):"
            }
            pairNotice = "配对成功！请把手机「无线调试」主界面上的端口填到上方连接框后点「连接」。"
        case .failure(let e):
            pairError = e.message
        }
    }

    private func connectWifiAndStart(host: String, isHotspotShortcut: Bool) async -> Bool {
        let result = await Task.detached { ConnectionManager.connectWifi(host: host) }.value
        let serial: String
        switch result {
        case .success(let s):
            serial = s
        case .failure(let e):
            if isHotspotShortcut && e.message.contains("拒绝连接") {
                manualError = "热点网关 \(host):5555 尚未开启调试端口。请先插一次数据线点「切换为无线连接」（拔线后手机不重启前一直有效）；若手机支持在热点下开启「无线调试」，也可用下方配对码连接。"
            } else {
                manualError = e.message
            }
            return false
        }
        let list = await Task.detached { ConnectionManager.listDevices() }.value
        update(list)
        let device = devices.first { $0.serial == serial } ?? Device(serial: serial, state: "device")
        onConnect?(device)
        return true
    }
}
