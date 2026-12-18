import Foundation

/// 解析 `hdc list targets -v`。每行：`<序列号>\t\t<连接方式>\t<状态>\t<主机>\thdc`，
/// 没有设备时输出 `[Empty]`。状态换成 adb 的写法，这样 `Device` 的在线判断和提示两边通用。
public enum HdcTargetParser {
    public static func parse(_ output: String) -> [Device] {
        var result: [Device] = []
        for raw in output.split(whereSeparator: \.isNewline) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line.hasPrefix("[") { continue } // [Empty] / [Fail]…
            let tokens = line.split(whereSeparator: { $0 == "\t" || $0 == " " }).map(String.init)
            guard tokens.count >= 3 else { continue }
            let connection = tokens[1].uppercased()
            result.append(Device(serial: tokens[0], state: normalizedState(tokens[2]),
                                 hasUsbField: connection == "USB", platform: .harmony))
        }
        return result
    }

    /// hdc 状态 → adb 状态串。
    public static func normalizedState(_ state: String) -> String {
        switch state.lowercased() {
        case "connected": return "device"
        case "offline": return "offline"
        case "unauthorized": return "unauthorized"
        case "ready": return "authorizing" // 刚插上、握手还没完成
        default: return state.lowercased()
        }
    }
}
