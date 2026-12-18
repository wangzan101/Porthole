import Foundation

/// WiFi 连接相关的纯解析工具。
public enum WifiIpParser {
    /// 从 `ip route` 输出中提取默认路由的 `src` IP（设备 WiFi 地址）。
    /// 例如 `192.168.33.0/24 dev wlan0 proto kernel scope link src 192.168.33.232` → `192.168.33.232`。
    public static func srcIp(fromIpRouteOutput output: String) -> String? {
        for line in output.split(separator: "\n") {
            let tokens = line.split(separator: " ")
            for (i, t) in tokens.enumerated() {
                if t == "src", i + 1 < tokens.count {
                    return String(tokens[i + 1])
                }
            }
        }
        return nil
    }

    /// 从鸿蒙 `ifconfig wlan0` 输出中提取 IPv4 地址（`inet addr:192.168.1.23  Bcast:…`）。
    public static func inetAddr(fromIfconfigOutput output: String) -> String? {
        guard let range = output.range(of: "inet addr:") else { return nil }
        let rest = output[range.upperBound...]
        let ip = rest.prefix { $0.isNumber || $0 == "." }
        let parts = ip.split(separator: ".")
        guard parts.count == 4, parts.allSatisfy({ Int($0).map { (0...255).contains($0) } ?? false }) else { return nil }
        return String(ip)
    }
}

/// 把 `adb connect` 的失败输出翻译成给用户看的原因。
public enum WifiConnectFailure {
    public static func message(forAdbOutput output: String, target: String) -> String {
        let o = output.lowercased()
        if o.contains("no route to host") {
            return "Mac 访问不到手机（\(target)）。请确认两者在同一网络、路由器没开 AP 隔离，并在「系统设置 → 隐私与安全性 → 本地网络」里允许本 App"
        }
        if o.contains("connection refused") {
            return "手机拒绝连接（\(target)），无线调试未开启或端口不对"
        }
        if o.contains("timed out") || o.contains("timeout") {
            return "连接 \(target) 超时，请确认手机和 Mac 在同一 WiFi"
        }
        if o.contains("unauthorized") || o.contains("failed to authenticate") {
            return "手机未授权这台 Mac，请在手机上点「允许」后重试"
        }
        return "连不上 \(target)。请确认手机和 Mac 在同一 WiFi，且已开启无线调试"
    }
}
