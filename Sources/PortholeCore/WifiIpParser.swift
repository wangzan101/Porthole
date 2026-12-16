import Foundation

/// WiFi / 热点网络接口地址。
public struct NetworkInterfaceAddress: Equatable, Sendable {
    public let interface: String
    public let ip: String
    public let prefixLength: Int

    public init(interface: String, ip: String, prefixLength: Int = 24) {
        self.interface = interface
        self.ip = ip
        self.prefixLength = prefixLength
    }
}

/// Mac 侧本地网段信息，用于与手机端网卡 IP 做同子网匹配。
public struct HostSubnet: Equatable, Sendable {
    public let ip: String
    public let netmask: String

    public init(ip: String, netmask: String) {
        self.ip = ip
        self.netmask = netmask
    }
}

/// WiFi 与热点连接相关的纯解析工具。
public enum WifiIpParser {
    /// 从 `ip route` 输出中提取第一个 `src` IP（保留给兼容与基础场景）。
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

    /// 解析 `ip -4 addr show`（含 `-o` 单行与默认多行格式）中的所有 IPv4 地址。
    public static func parseIpAddr(_ output: String) -> [NetworkInterfaceAddress] {
        var result: [NetworkInterfaceAddress] = []
        var currentIface: String?
        for rawLine in output.split(whereSeparator: \.isNewline) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty else { continue }
            let tokens = line.split(whereSeparator: { $0 == " " || $0 == "\t" }).map(String.init)

            // 形如 `24: swlan0: <BROADCAST,...>` 或 `-o` 格式 `24: swlan0    inet 192.168.43.1/24 ...`
            if let first = tokens.first, first.hasSuffix(":"), Int(first.dropLast()) != nil, tokens.count >= 2 {
                let rawName = tokens[1].trimmingCharacters(in: CharacterSet(charactersIn: ":"))
                let cleanName = rawName.split(separator: "@", maxSplits: 1).first.map(String.init) ?? rawName
                currentIface = cleanName
            }

            if let inetIdx = tokens.firstIndex(of: "inet"), inetIdx + 1 < tokens.count {
                let cidr = tokens[inetIdx + 1]
                let parts = cidr.split(separator: "/", maxSplits: 1)
                let ip = String(parts[0])
                let prefix = parts.count > 1 ? (Int(parts[1]) ?? 24) : 24
                let iface = currentIface ?? tokens.last ?? ""
                if !iface.isEmpty, ipv4ToUInt32(ip) != nil {
                    result.append(NetworkInterfaceAddress(interface: iface, ip: ip, prefixLength: prefix))
                }
            }
        }
        return result
    }

    /// 选择最适合 ADB 无线连接（含普通 WiFi 与手机热点）的设备 IP。
    public static func bestWirelessIp(
        ipAddrOutput: String,
        ipRouteOutput: String = "",
        preferredHostSubnets: [HostSubnet] = []
    ) -> String? {
        var candidates = parseIpAddr(ipAddrOutput)
            .filter { !isIgnoredInterface($0.interface) && !isIgnoredIp($0.ip) }

        if candidates.isEmpty, !ipRouteOutput.isEmpty {
            candidates = parseIpRouteCandidates(ipRouteOutput)
                .filter { !isIgnoredInterface($0.interface) && !isIgnoredIp($0.ip) }
        }

        guard !candidates.isEmpty else {
            return srcIp(fromIpRouteOutput: ipRouteOutput).flatMap { isIgnoredIp($0) ? nil : $0 }
        }

        // 1. 优先匹配与 Mac 处于同一子网的网卡（热点与同 WiFi 均会直接命中）。
        let subnetMatches = candidates.filter { addr in
            preferredHostSubnets.contains { sub in
                addr.ip != sub.ip && sameSubnet(addr.ip, sub.ip, netmask: sub.netmask)
            }
        }
        if let bestMatch = subnetMatches.max(by: { interfacePriority($0.interface) < interfacePriority($1.interface) }) {
            return bestMatch.ip
        }

        // 2. 否则按网卡优先级选取（wlan* / ap* / swlan* 等优先于普通接口）。
        return candidates.max(by: { interfacePriority($0.interface) < interfacePriority($1.interface) })?.ip
    }

    /// 从 macOS `route -n get default` 输出提取默认网关 IP。
    public static func parseDefaultGateway(fromRouteGetOutput output: String) -> String? {
        for rawLine in output.split(whereSeparator: \.isNewline) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            guard line.hasPrefix("gateway:") else { continue }
            let gw = line.dropFirst("gateway:".count).trimmingCharacters(in: .whitespaces)
            if ipv4ToUInt32(gw) != nil, !isIgnoredIp(gw) {
                return gw
            }
        }
        return nil
    }

    /// 从 `networksetup -listallhardwareports` 输出中提取 Wi-Fi 网卡名（例如 `en0`）。
    public static func parseWifiInterfaceName(fromHardwarePortsOutput output: String) -> String? {
        var inWifiSection = false
        for rawLine in output.split(whereSeparator: \.isNewline) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("Hardware Port:") {
                let portName = line.dropFirst("Hardware Port:".count).trimmingCharacters(in: .whitespaces).lowercased()
                inWifiSection = (portName == "wi-fi" || portName == "airport")
            } else if inWifiSection, line.hasPrefix("Device:") {
                let dev = line.dropFirst("Device:".count).trimmingCharacters(in: .whitespaces)
                return dev.isEmpty ? nil : dev
            }
        }
        return nil
    }

    /// 从 `netstat -rn -f inet` 输出中提取指定网卡（如 Wi-Fi `en0`）对应的 `default` 网关 IP。
    public static func parseWifiGateway(fromNetstatOutput output: String, wifiInterface: String) -> String? {
        for rawLine in output.split(whereSeparator: \.isNewline) {
            let tokens = rawLine.split(whereSeparator: { $0 == " " || $0 == "\t" }).map(String.init)
            guard tokens.count >= 4,
                  tokens[0] == "default",
                  tokens[3] == wifiInterface,
                  ipv4ToUInt32(tokens[1]) != nil,
                  !isIgnoredIp(tokens[1]) else { continue }
            return tokens[1]
        }
        return nil
    }

    public static func isIgnoredInterface(_ name: String) -> Bool {
        let lower = name.lowercased()
        let ignoredPrefixes = ["lo", "tun", "tap", "ppp", "rmnet", "v4-rmnet", "ccmni", "pdp", "wwan", "clat", "dummy", "ifb"]
        return ignoredPrefixes.contains { lower == $0 || lower.hasPrefix($0) }
    }

    public static func isIgnoredIp(_ ip: String) -> Bool {
        ip.hasPrefix("127.") || ip.hasPrefix("169.254.") || ip == "0.0.0.0"
    }

    public static func sameSubnet(_ ipA: String, _ ipB: String, netmask: String) -> Bool {
        guard let a = ipv4ToUInt32(ipA),
              let b = ipv4ToUInt32(ipB),
              let mask = ipv4ToUInt32(netmask),
              mask != 0 else { return false }
        return (a & mask) == (b & mask)
    }

    public static func ipv4ToUInt32(_ ip: String) -> UInt32? {
        let parts = ip.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 4 else { return nil }
        var value: UInt32 = 0
        for part in parts {
            guard let octet = UInt8(part) else { return nil }
            value = (value << 8) | UInt32(octet)
        }
        return value
    }

    private static func interfacePriority(_ name: String) -> Int {
        let lower = name.lowercased()
        if lower.hasPrefix("wlan") || lower.hasPrefix("wifi") { return 100 }
        if lower.hasPrefix("swlan") || lower.hasPrefix("ap") || lower.hasPrefix("softap") { return 90 }
        if lower.hasPrefix("eth") || lower.hasPrefix("en") || lower.hasPrefix("rndis") { return 70 }
        return 50
    }

    private static func parseIpRouteCandidates(_ output: String) -> [NetworkInterfaceAddress] {
        var result: [NetworkInterfaceAddress] = []
        for line in output.split(whereSeparator: \.isNewline) {
            let tokens = line.split(separator: " ").map(String.init)
            guard let srcIdx = tokens.firstIndex(of: "src"), srcIdx + 1 < tokens.count else { continue }
            let ip = tokens[srcIdx + 1]
            let iface: String
            if let devIdx = tokens.firstIndex(of: "dev"), devIdx + 1 < tokens.count {
                iface = tokens[devIdx + 1]
            } else {
                iface = ""
            }
            if ipv4ToUInt32(ip) != nil {
                result.append(NetworkInterfaceAddress(interface: iface, ip: ip))
            }
        }
        return result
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
            return "手机拒绝连接（\(target)），无线调试端口未开启或端口不对"
        }
        if o.contains("timed out") || o.contains("timeout") {
            return "连接 \(target) 超时，请确认手机和 Mac 在同一 WiFi 或热点网络"
        }
        if o.contains("unauthorized") || o.contains("failed to authenticate") {
            return "手机未授权这台 Mac，请在手机上点「允许」后重试"
        }
        return "连不上 \(target)。请确认手机和 Mac 在同一 WiFi 或热点网络，且已开启无线调试"
    }
}

/// 把 `adb pair` 的失败输出翻译成给用户看的原因。
public enum WifiPairFailure {
    public static func message(forAdbOutput output: String, target: String) -> String {
        let o = output.lowercased()
        if o.contains("wrong password") || o.contains("failed") && o.contains("code") {
            return "配对码错误，请核对手机「无线调试」弹窗中的 6 位配对码"
        }
        if o.contains("connection refused") {
            return "手机拒绝配对（\(target)），请确认手机上的配对弹窗仍处于打开状态且端口正确"
        }
        if o.contains("timed out") || o.contains("timeout") || o.contains("no route to host") {
            return "配对超时或访问不到 \(target)，请确认手机和 Mac 在同一网络并已允许本 App 访问本地网络"
        }
        return "配对失败（\(target)），请检查配对地址、端口和 6 位配对码是否正确"
    }
}
