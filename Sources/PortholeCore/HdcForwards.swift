import Foundation

/// `hdc fport ls` 里的一条转发。
public struct HdcForward: Equatable, Sendable {
    public let local: String   // 如 tcp:57062
    public let remote: String  // 如 tcp:8012、localabstract:porthole_7e01ba51

    public init(local: String, remote: String) {
        self.local = local
        self.remote = remote
    }

    /// `hdc fport ls` 输出 → 这台手机的转发（每行：序列号 本地 远端 [Forward]）。
    public static func parse(_ output: String, serial: String) -> [HdcForward] {
        output.split(whereSeparator: \.isNewline).compactMap { line in
            let t = line.split(whereSeparator: { $0 == " " || $0 == "\t" }).map(String.init)
            guard t.count >= 3, t[0] == serial else { return nil }
            return HdcForward(local: t[1], remote: t[2])
        }
    }

    /// 上次 App 被强杀留下、该拆的转发：
    /// - 视频转发 `localabstract:porthole_*`：socket 名是我们自己起的，见到就拆；
    /// - 控制转发 `tcp:端口 → tcp:8012`：8012 是 uitest agent 的公共端口，DevEco 等工具也会建，只拆记录里自己建过的端口。
    public static func stale(_ forwards: [HdcForward], recordedAgentPorts: Set<Int>) -> [HdcForward] {
        forwards.filter { f in
            if f.remote.hasPrefix("localabstract:porthole_") { return true }
            guard f.remote == "tcp:8012", f.local.hasPrefix("tcp:"), let port = Int(f.local.dropFirst(4)) else { return false }
            return recordedAgentPorts.contains(port)
        }
    }
}
