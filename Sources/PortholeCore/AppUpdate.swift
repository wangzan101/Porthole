import Foundation

// 应用内自动更新的纯逻辑：版本比较、GitHub Release 解析、何时提醒、能否原地替换。
// 设计见 docs/superpowers/specs/2026-12-08-in-app-update-design.md。

/// 「主.次.修订」版本号。开头的 v 可有可无，缺的段按 0 算（1.1 == 1.1.0）。
/// 带预发布后缀（1.0.0-beta）或非数字的一律不认，免得误报新版。
public struct AppVersion: Comparable, Sendable, CustomStringConvertible {
    public let components: [Int]

    public init?(_ string: String) {
        var s = Substring(string.trimmingCharacters(in: .whitespaces))
        if s.first == "v" || s.first == "V" { s = s.dropFirst() }
        let parts = s.split(separator: ".", omittingEmptySubsequences: false)
        guard !parts.isEmpty else { return nil }
        var nums: [Int] = []
        for p in parts {
            guard !p.isEmpty, p.allSatisfy(\.isASCII), p.allSatisfy(\.isNumber), let n = Int(p) else { return nil }
            nums.append(n)
        }
        while nums.count < 3 { nums.append(0) }
        components = nums
    }

    public var description: String { components.map(String.init).joined(separator: ".") }

    private static func padded(_ a: [Int], _ count: Int) -> [Int] { a + Array(repeating: 0, count: count - a.count) }

    public static func == (l: AppVersion, r: AppVersion) -> Bool {
        let n = max(l.components.count, r.components.count)
        return padded(l.components, n) == padded(r.components, n)
    }

    public static func < (l: AppVersion, r: AppVersion) -> Bool {
        let n = max(l.components.count, r.components.count)
        return padded(l.components, n).lexicographicallyPrecedes(padded(r.components, n))
    }
}

/// GitHub「最新 Release」里更新要用到的部分。
public struct ReleaseInfo: Equatable, Sendable {
    /// 更新包附件的固定文件名。
    public static let assetName = "Porthole.dmg"

    public let version: AppVersion
    public let dmgURL: URL
    /// Release 说明，原样显示在更新弹窗里。
    public let notes: String
    /// Release 网页，下载不了或不能原地替换时给用户打开。
    public let pageURL: URL

    public init(version: AppVersion, dmgURL: URL, notes: String, pageURL: URL) {
        self.version = version
        self.dmgURL = dmgURL
        self.notes = notes
        self.pageURL = pageURL
    }

    /// 解析 `GET /repos/{owner}/{repo}/releases/latest` 的返回。
    /// 草稿、预发布、tag 不是版本号、没有 Porthole.dmg 附件的都返回 nil。
    public static func parse(_ data: Data) -> ReleaseInfo? {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              obj["draft"] as? Bool != true, obj["prerelease"] as? Bool != true,
              let tag = obj["tag_name"] as? String, let version = AppVersion(tag),
              let page = (obj["html_url"] as? String).flatMap(URL.init(string:)),
              let assets = obj["assets"] as? [[String: Any]],
              let dmg = assets.first(where: { $0["name"] as? String == assetName }),
              let dmgURL = (dmg["browser_download_url"] as? String).flatMap(URL.init(string:))
        else { return nil }
        return ReleaseInfo(version: version, dmgURL: dmgURL, notes: obj["body"] as? String ?? "", pageURL: page)
    }
}

/// 什么时候查、查到了要不要提醒。
public enum UpdatePolicy {
    public static let checkInterval: TimeInterval = 24 * 3600

    /// 距上次检查满 24 小时就该查了；上次时间在未来（系统时钟被调过）也重新查。
    public static func isCheckDue(lastCheck: Date?, now: Date) -> Bool {
        guard let lastCheck else { return true }
        let elapsed = now.timeIntervalSince(lastCheck)
        return elapsed < 0 || elapsed >= checkInterval
    }

    /// 自动检查要满足：开关开着、到时间了、而且没有手机在镜像。
    /// 镜像时弹窗会抢走键盘焦点（给手机打字时一按回车就点了「立即更新」），所以等镜像结束再查。
    public static func shouldAutoCheck(enabled: Bool, mirroring: Bool, lastCheck: Date?, now: Date) -> Bool {
        enabled && !mirroring && isCheckDue(lastCheck: lastCheck, now: now)
    }

    /// 比当前高才提醒；用户跳过的那个版本只在自动检查时不提醒，手动点「检查更新」照样提示。
    public static func shouldNotify(latest: AppVersion, current: AppVersion, skipped: String?, manual: Bool) -> Bool {
        guard latest > current else { return false }
        if !manual, let skipped, let s = AppVersion(skipped), s == latest { return false }
        return true
    }
}

/// 当前 App 所在位置能不能原地替换。
public enum InstallLocation: Equatable, Sendable {
    case replaceable
    /// 直接在 DMG 里运行（/Volumes 下且只读），或被系统「隔离运行」（App Translocation，路径是随机只读的）。
    /// 装在可写外接盘（同样在 /Volumes 下）上的不算，照常原地替换。
    case runningFromDiskImage
    /// 所在文件夹没有写权限。
    case notWritable

    public static func evaluate(appPath: String, parentWritable: Bool) -> InstallLocation {
        if appPath.contains("/AppTranslocation/") { return .runningFromDiskImage }
        if appPath.hasPrefix("/Volumes/") && !parentWritable { return .runningFromDiskImage }
        return parentWritable ? .replaceable : .notWritable
    }
}

/// 更新过程中放在 App 旁边的隐藏临时 App：准备中途退出或崩溃时可能留下，下次启动时清掉。
public enum UpdateLeftovers {
    public static func isLeftover(_ name: String) -> Bool {
        guard name.hasSuffix(".app"), !name.contains("/") else { return false }
        return name.hasPrefix(".Porthole-update-") || name.hasPrefix(".Porthole-old-")
    }
}

/// 替换脚本写下的结果，下次启动时读出来告诉用户。
public enum UpdateOutcome: String, Sendable {
    case ok
    /// 等了很久 Porthole 还没退出，放弃替换。
    case timeout
    /// 改名失败（比如没有「App 管理」权限），旧版已放回原处。
    case moveFailed = "move-failed"
    /// 旧版放不回原处，只剩隐藏的备份名。
    case restoreFailed = "restore-failed"
}

/// App 退出后替换自己的小脚本。
/// 参数：pid 旧App 新App 临时目录 结果文件 [最长等待秒数=600] [打开命令=open]
/// 规则：旧版先改名备份，新版放到原位置；任何一步失败都把旧版放回去并重新打开，用户手里始终有能用的 Porthole。
public enum UpdateSwap {
    public static let script = """
    #!/bin/bash
    pid="$1"; old="$2"; new="$3"; work="$4"; result="$5"; wait_s="${6:-600}"; opener="${7:-open}"
    report() { mkdir -p "$(dirname "$result")" && printf '%s\\n' "$1" > "$result"; }
    i=0
    while kill -0 "$pid" 2>/dev/null; do
      if [ "$i" -ge $((wait_s * 10)) ]; then
        echo "Porthole 进程 $pid 一直没退出，放弃替换" >&2
        rm -rf "$new" "$work"; report timeout; exit 1
      fi
      sleep 0.1; i=$((i + 1))
    done
    if [ ! -d "$new" ] || [ -L "$new" ]; then
      echo "新版本不存在或是符号链接：$new" >&2
      rm -rf "$new" "$work"; report move-failed; "$opener" "$old"; exit 1
    fi
    bak="$(dirname "$old")/.Porthole-old-$$.app"
    if ! mv "$old" "$bak"; then
      rm -rf "$new" "$work"; report move-failed; "$opener" "$old"; exit 1
    fi
    if mv "$new" "$old"; then
      rm -rf "$bak"; rm -rf "$work"; report ok; "$opener" "$old"; exit 0
    elif mv "$bak" "$old"; then
      rm -rf "$new" "$work"; report move-failed; "$opener" "$old"; exit 1
    else
      rm -rf "$new" "$work"; report restore-failed; "$opener" "$bak"; exit 1
    fi
    """
}
