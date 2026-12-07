import Foundation

/// 单次连接的各个步骤（用于给用户展示进度）。
public enum ConnectionStep: Equatable, Sendable {
    case pushingServer
    case openingTunnel
    case launchingServer
    case waitingForVideo

    public var label: String {
        switch self {
        case .pushingServer: return "正在推送服务…"
        case .openingTunnel: return "正在建立通道…"
        case .launchingServer: return "正在启动手机端服务…"
        case .waitingForVideo: return "等待画面…"
        }
    }
}

/// 状态在界面上的色调：进行中（绿）、处理中（灰）、要用户留意（橙）。
public enum StatusTone: Sendable {
    case active, busy, warning
}

/// 一个镜像会话的连接状态。
public enum ConnectionState: Equatable, Sendable {
    /// 正在连接（首次）。
    case connecting(ConnectionStep)
    /// 画面已出来。
    case streaming
    /// 连接中断后自动重连中（attempt 从 1 开始）。
    case reconnecting(attempt: Int, reason: String)
    /// 设备不在线（被拔掉 / WiFi 断开 / 未授权），等它回来。
    case waitingForDevice(hint: String)
    /// 多次失败后放弃，等用户点重试。
    case failed(reason: String)
    /// 用户主动断开。
    case stopped

    /// 浮层标题。
    public var title: String {
        switch self {
        case .connecting(let step): return step.label
        case .streaming: return "镜像中"
        case .reconnecting(let attempt, _): return attempt > 1 ? "连接中断，正在重连（第 \(attempt) 次）…" : "连接中断，正在重连…"
        case .waitingForDevice: return "等待设备重新连接…"
        case .failed: return "连接失败"
        case .stopped: return "已断开"
        }
    }

    /// 浮层副标题（原因 / 提示）。
    public var detail: String? {
        switch self {
        case .reconnecting(_, let reason): return reason
        case .waitingForDevice(let hint): return hint
        case .failed(let reason): return reason
        default: return nil
        }
    }

    /// 是否在进行中（显示转圈）。
    public var isBusy: Bool {
        switch self {
        case .connecting, .reconnecting, .waitingForDevice: return true
        default: return false
        }
    }

    /// 控制台状态胶囊的色调。
    public var tone: StatusTone {
        switch self {
        case .streaming: return .active
        case .waitingForDevice, .failed: return .warning
        case .connecting, .reconnecting, .stopped: return .busy
        }
    }

    /// 首页列表上的简短状态。
    public var shortLabel: String {
        switch self {
        case .connecting, .reconnecting: return "连接中…"
        case .streaming: return "镜像中"
        case .waitingForDevice: return "等待设备…"
        case .failed: return "连接失败"
        case .stopped: return "已断开"
        }
    }
}

/// 重连策略：连续失败 maxConsecutiveFailures 次后放弃（进入 failed），成功出画面后清零。
public struct ReconnectPolicy: Equatable, Sendable {
    public let maxConsecutiveFailures: Int
    public private(set) var consecutiveFailures = 0

    public init(maxConsecutiveFailures: Int = 3) {
        self.maxConsecutiveFailures = maxConsecutiveFailures
    }

    /// 记一次失败；返回是否还应继续重试。
    public mutating func recordFailure() -> Bool {
        consecutiveFailures += 1
        return consecutiveFailures < maxConsecutiveFailures
    }

    /// 连接成功（拿到画面流）后清零。
    public mutating func recordSuccess() {
        consecutiveFailures = 0
    }

    /// 重试前的等待秒数（1s、2s、4s… 封顶 5s）。
    public var backoff: TimeInterval {
        min(5, pow(2, Double(max(0, consecutiveFailures - 1))))
    }
}
