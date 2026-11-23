import Foundation
import Observation
import AndroidMirrorCore

/// 设备列表窗口的数据模型：定时刷新 adb 设备（后台线程），并反映当前镜像会话状态。
@MainActor @Observable
final class HubModel {
    private(set) var devices: [Device] = []
    private(set) var hasLoaded = false

    /// 当前正在镜像的设备与状态。
    var activeSerial: String?
    var activeState: ConnectionState?

    /// 无线连接输入框。
    var manualHost = ""
    private(set) var manualBusy = false
    private(set) var manualError: String?

    @ObservationIgnored var onConnect: ((Device) -> Void)?
    @ObservationIgnored var onDisconnect: (() -> Void)?
    @ObservationIgnored var onShowMirror: (() -> Void)?
    @ObservationIgnored var onOpenSettings: (() -> Void)?

    @ObservationIgnored private var pollTask: Task<Void, Never>?

    func startPolling() {
        guard pollTask == nil else { return }
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                await self?.refresh()
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }

    func stopPolling() {
        pollTask?.cancel()
        pollTask = nil
    }

    func refresh() async {
        let list = await Task.detached { ConnectionManager.listDevices() }.value
        // 在线的排前面，其余保持 adb 顺序。
        let sorted = list.filter(\.isOnline) + list.filter { !$0.isOnline }
        if sorted != devices { devices = sorted }
        hasLoaded = true
    }

    /// 手动 `adb connect`，成功后直接开始镜像。
    func connectManual() async {
        let host = manualHost.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !host.isEmpty, !manualBusy else { return }
        manualBusy = true
        manualError = nil
        let serial = await Task.detached { ConnectionManager.connectWifi(host: host) }.value
        manualBusy = false
        guard let serial else {
            manualError = "连不上 \(host)。请确认手机和 Mac 在同一 WiFi，且已开启无线调试。"
            return
        }
        manualHost = ""
        await refresh()
        let device = devices.first { $0.serial == serial } ?? Device(serial: serial, state: "device")
        onConnect?(device)
    }
}
