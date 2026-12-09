import Foundation
import Security

/// 代码签名相关：读自己的 Team ID，校验下载来的更新包是不是同一个开发者签的、有没有通过公证。
enum CodeSignature {
    /// 正在运行的 App 的 Team ID。开发版（ad-hoc 签名）没有，返回 nil。
    static func teamIDOfRunningApp() -> String? {
        var code: SecCode?
        guard SecCodeCopySelf([], &code) == errSecSuccess, let code else { return nil }
        var staticCode: SecStaticCode?
        guard SecCodeCopyStaticCode(code, [], &staticCode) == errSecSuccess, let staticCode else { return nil }
        var info: CFDictionary?
        guard SecCodeCopySigningInformation(staticCode, SecCSFlags(rawValue: kSecCSSigningInformation), &info) == errSecSuccess,
              let dict = info as? [String: Any] else { return nil }
        return dict[kSecCodeInfoTeamIdentifier as String] as? String
    }

    /// 「同一开发者的 Developer ID 正式签名、并且已经过 Apple 公证」。
    /// 公证要求写在 requirement 里（`notarized`），不依赖 Gatekeeper 总开关——用户关掉 Gatekeeper 也照样拦。
    /// 两个证书字段把范围限定在 Developer ID（排除同团队的开发证书）。
    private static func requirement(teamID: String, bundleID: String?) -> SecRequirement? {
        // Team ID 和 Bundle ID 只能是字母数字、点和连字符，拼进 requirement 前先确认，免得被奇怪的值改写语义。
        let safe = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: ".-"))
        guard !teamID.isEmpty, teamID.unicodeScalars.allSatisfy(safe.contains),
              bundleID.map({ !$0.isEmpty && $0.unicodeScalars.allSatisfy(safe.contains) }) ?? true else { return nil }
        var text = "anchor apple generic"
            + " and certificate 1[field.1.2.840.113635.100.6.2.6] exists"
            + " and certificate leaf[field.1.2.840.113635.100.6.1.13] exists"
            + " and certificate leaf[subject.OU] = \"\(teamID)\" and notarized"
        if let bundleID { text += " and identifier \"\(bundleID)\"" }
        var requirement: SecRequirement?
        guard SecRequirementCreateWithString(text as CFString, [], &requirement) == errSecSuccess else { return nil }
        return requirement
    }

    /// App：签名完整（含所有架构和内嵌的 adb），满足上面的 requirement，Bundle ID 对得上。
    static func verify(appAt url: URL, teamID: String, bundleID: String) -> Bool {
        var staticCode: SecStaticCode?
        guard SecStaticCodeCreateWithPath(url as CFURL, [], &staticCode) == errSecSuccess, let staticCode,
              let req = requirement(teamID: teamID, bundleID: bundleID) else { return false }
        let flags = SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSStrictValidate | kSecCSCheckNestedCode)
        return SecStaticCodeCheckValidity(staticCode, flags, req) == errSecSuccess
    }

    /// 更新用的 DMG 本身也由 release.sh 签名公证过：挂载前先验，来路不明的盘根本不去挂。
    static func verify(diskImageAt url: URL, teamID: String) -> Bool {
        var staticCode: SecStaticCode?
        guard SecStaticCodeCreateWithPath(url as CFURL, [], &staticCode) == errSecSuccess, let staticCode,
              let req = requirement(teamID: teamID, bundleID: nil) else { return false }
        return SecStaticCodeCheckValidity(staticCode, [], req) == errSecSuccess
    }

    /// 通过 Gatekeeper 检查，和用户双击打开时系统做的检查一致。是 `verify` 之外的第二道检查。
    static func isNotarized(appAt url: URL) -> Bool {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/sbin/spctl")
        p.arguments = ["--assess", "--type", "execute", url.path]
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return false }
        p.waitUntilExit()
        return p.terminationStatus == 0
    }
}
