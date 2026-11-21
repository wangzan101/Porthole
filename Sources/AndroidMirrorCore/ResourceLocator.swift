import Foundation

/// 资源定位：返回候选路径列表中第一个存在的路径，否则回退到 fallback。
/// 供 App 端在「bundle 内资源（打包态）」与「Homebrew 路径（开发态）」之间做选择。
public enum ResourceLocator {
    public static func firstExisting(_ candidates: [String], fallback: String) -> String {
        for c in candidates {
            if FileManager.default.fileExists(atPath: c) {
                return c
            }
        }
        return fallback
    }
}
