import Foundation
import PortholeCore

struct HosError: Error {
    let message: String
    init(_ message: String) { self.message = message }
}

/// 鸿蒙设备端组件（投屏组件、uitest agent）的来源。
/// 这些是华为签名的二进制，随 DevEco Studio 的 hosScrcpy jar 分发，没有再分发授权，所以 Porthole 不内置：
/// 优先用 `~/Library/Application Support/Porthole/hos-components/` 里用户自己放的文件，
/// 其次从本机 DevEco Studio（或 DevEco Testing 插件）的 hosScrcpy jar 里解出来。
enum HosAssets {
    static var supportDir: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Porthole", isDirectory: true)
    }
    static var overrideDir: URL { supportDir.appendingPathComponent("hos-components", isDirectory: true) }
    static var cacheDir: URL { supportDir.appendingPathComponent("hos-cache", isDirectory: true) }

    /// gRPC 的空请求体（5 个 0 字节），curl 用 `--data-binary @文件` 发。
    static var emptyBodyPath: String {
        let url = cacheDir.appendingPathComponent("empty.grpc")
        if !FileManager.default.fileExists(atPath: url.path) {
            try? FileManager.default.createDirectory(at: cacheDir, withIntermediateDirectories: true)
            try? Data(GrpcMessageBuffer.emptyRequest).write(to: url)
        }
        return url.path
    }

    static func jarURL() -> URL? {
        let fm = FileManager.default
        let home = fm.homeDirectoryForCurrentUser.path
        var dirs: [String] = []
        for apps in ["/Applications", "\(home)/Applications"] {
            dirs.append("\(apps)/DevEco-Studio.app/Contents/plugins/screen-mirroring/lib")
        }
        let jetBrains = "\(home)/Library/Application Support/JetBrains"
        for ide in (try? fm.contentsOfDirectory(atPath: jetBrains)) ?? [] {
            dirs.append("\(jetBrains)/\(ide)/plugins/DevecoTesting-Hypium/lib")
        }
        for dir in dirs {
            let jars = ((try? fm.contentsOfDirectory(atPath: dir)) ?? [])
                .filter { $0.hasPrefix("hosScrcpy") && $0.hasSuffix(".jar") }
                .sorted()
            if let newest = jars.last { return URL(fileURLWithPath: dir).appendingPathComponent(newest) }
        }
        return nil
    }

    /// 返回组件在 Mac 上的路径（必要时从 jar 里解出来）。`entry` 是 jar 内的条目名。
    static func component(_ entry: String) throws -> String {
        let fm = FileManager.default
        let name = (entry as NSString).lastPathComponent

        let manual = overrideDir.appendingPathComponent(name)
        if fm.fileExists(atPath: manual.path) { return manual.path }

        guard let jar = jarURL() else {
            throw HosError("没找到鸿蒙投屏组件。请先安装 DevEco Studio（需要它自带的 hosScrcpy 组件），或把 \(name) 放进 ~/Library/Application Support/Porthole/hos-components/")
        }
        let dir = cacheDir.appendingPathComponent(jar.deletingPathExtension().lastPathComponent, isDirectory: true)
        let target = dir.appendingPathComponent(name)
        if let size = (try? fm.attributesOfItem(atPath: target.path))?[.size] as? Int, size > 0 { return target.path }

        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        let unzip = Process()
        unzip.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
        unzip.arguments = ["-o", "-j", "-q", jar.path, entry, "-d", dir.path]
        unzip.standardOutput = FileHandle.nullDevice
        unzip.standardError = FileHandle.nullDevice
        do { try unzip.run() } catch { throw HosError("无法解压投屏组件：\(error.localizedDescription)") }
        unzip.waitUntilExit()
        guard let size = (try? fm.attributesOfItem(atPath: target.path))?[.size] as? Int, size > 0 else {
            throw HosError("在 \(jar.lastPathComponent) 里没找到 \(entry)")
        }
        return target.path
    }
}
