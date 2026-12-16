import Foundation

/// 把 scrcpy 手机端服务（`scrcpy-server.jar`）的 stdout/stderr 翻译成给用户看的原因，
/// 并认出需要客户端改变行为的那几类错误。
///
/// 日志格式见 scrcpy `Ln.java`：消息行是 `[server] ERROR: <msg>`，紧跟其后的 Java 栈
/// 由 `printStackTrace` 直接输出，不带 `[server] ` 前缀。
public enum ServerErrorClassifier {
    public enum Kind: Equatable {
        /// 手机上打不开 `/dev/uhid`，注册 UHID 键盘会让整个会话退出，必须改用 SDK 键盘。
        case uhidUnavailable
        /// 其它错误，只需要把原因显示给用户。
        case other
    }

    public struct Diagnosis: Equatable {
        public let kind: Kind
        /// 给用户看的中文原因。
        public let message: String

        public init(kind: Kind, message: String) {
            self.kind = kind
            self.message = message
        }
    }

    /// 探测 `/dev/uhid` 时让手机打印的标记，见 `uhidProbeSucceeded`。
    public static let uhidProbeToken = "PORTHOLE_UHID_OK"

    /// `adb shell` 探测 `/dev/uhid` 的输出是否表示可用。
    public static func uhidProbeSucceeded(_ output: String) -> Bool {
        output.split(whereSeparator: \.isNewline)
            .contains { $0.trimmingCharacters(in: .whitespaces) == uhidProbeToken }
    }

    /// 诊断一段服务端日志；日志里没有错误时返回 nil。日志可能是截断的（管道分段读），
    /// 所以判断只依赖出现过的片段，不要求拿到完整的栈。
    public static func diagnose(_ log: String) -> Diagnosis? {
        let lines = log.split(whereSeparator: \.isNewline).map {
            $0.trimmingCharacters(in: .whitespaces)
        }

        if isUhidFailure(log) {
            return Diagnosis(kind: .uhidUnavailable,
                             message: "这台手机不支持模拟物理键盘，已自动换成普通键盘模式（打字时手机会弹出软键盘）")
        }

        if let detail = firstErrorMessage(in: lines) {
            return Diagnosis(kind: .other, message: "手机端报错：" + truncate(detail))
        }
        return nil
    }

    /// 打不开 `/dev/uhid`：`UhidManager.open` 抛 `IOException(ErrnoException)`，
    /// 冒泡出 `Controller.control` 后整个 server 以 fatalError 退出。
    private static func isUhidFailure(_ log: String) -> Bool {
        if log.contains("UhidManager") || log.contains("/dev/uhid") { return true }
        // 栈被截掉只剩首行时的兜底：控制线程挂掉 + 文件不存在，手机端唯一会打开的文件就是 /dev/uhid。
        return log.contains("Controller error") && log.contains("ENOENT")
    }

    /// 取第一条有意义的错误行。
    ///
    /// 这里必须取「第一条」：Java 栈里最后一条含 Exception 的行是最里层的 `Caused by:`，
    /// 对用户来说就是一句看不懂的 `ENOENT`。
    private static func firstErrorMessage(in lines: [String]) -> String? {
        for line in lines {
            guard let range = line.range(of: "ERROR: ") else { continue }
            let detail = String(line[range.upperBound...]).trimmingCharacters(in: .whitespaces)
            if !detail.isEmpty { return detail }
        }
        // 没有 ERROR 行时退而取顶层异常行，跳过栈帧和 `Caused by:`。
        return lines.first { line in
            !line.hasPrefix("at ") && !line.hasPrefix("Caused by:")
                && (line.contains("Exception") || line.contains("Error"))
        }
    }

    private static func truncate(_ s: String, limit: Int = 200) -> String {
        s.count <= limit ? s : String(s.prefix(limit)) + "…"
    }
}
