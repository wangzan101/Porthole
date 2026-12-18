import Foundation

/// hdc 命令输出的判断。
public enum HdcOutput {
    /// hdc 找不到这台设备（拔线、无线闪断、手机上的 hdcd 正在重启）：`[Fail][E001005] Device not found or connected`。
    public static func isDeviceGone(_ output: String) -> Bool {
        output.contains("E001005") || output.localizedCaseInsensitiveContains("device not found or connected")
    }
}
