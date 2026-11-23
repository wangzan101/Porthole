import Foundation
import Observation
import AndroidMirrorCore

/// 设备数据中心：设备列表（track-devices 推送）、每台设备的镜像状态、无线连接操作。
/// 设备列表窗口和菜单栏图标共用这一个模型。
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

    /// 无线连接输入框。
    var manualHost = ""
    private(set) var manualBusy = false
    private(set) var manualError: String?

    @ObservationIgnored var onConnect: ((Device) -> Void)?
    @ObservationIgnored var onDisconnect: ((String) -> Void)?
    @ObservationIgnored var onShowMirror: ((String) -> Void)?
    @ObservationIgnored var onOpenSettings: (() -> Void)?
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
    }

    func stop() {
        tracker.stop()
    }

    func isMirroring(_ serial: String) -> Bool { sessionStates[serial] != nil }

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

    /// 手动 `adb connect`，成功后直接开始镜像。
    func connectManual() async {
        let host = manualHost.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !host.isEmpty, !manualBusy else { return }
        manualBusy = true
        manualError = nil
        let result = await Task.detached { ConnectionManager.connectWifi(host: host) }.value
        manualBusy = false
        let serial: String
        switch result {
        case .success(let s): serial = s
        case .failure(let e):
            manualError = e.message
            return
        }
        manualHost = ""
        let list = await Task.detached { ConnectionManager.listDevices() }.value
        update(list)
        let device = devices.first { $0.serial == serial } ?? Device(serial: serial, state: "device")
        onConnect?(device)
    }
}
