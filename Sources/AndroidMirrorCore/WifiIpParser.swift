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
}
