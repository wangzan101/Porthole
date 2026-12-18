import Foundation
import PortholeCore

/// 鸿蒙一键切无线：经 USB 取 WiFi 地址 → `hdc tmode port 5555`（手机上的 hdcd 改为同时监听 TCP 端口）
/// → `hdc tconn ip:5555`。成功后可拔线；失败时 `tmode port close`，不让手机一直开着网络调试端口。
enum HosWifi {
    static let port = 5555

    static func enable(usbSerial: String) -> Result<String, WifiError> {
        // 先取地址：tmode port 会重启手机上的 hdcd，USB 连接会断一下
        let (_, ifc) = Hdc.shell(usbSerial, "ifconfig wlan0", timeout: 8)
        guard let ip = WifiIpParser.inetAddr(fromIfconfigOutput: ifc) else {
            print("[wifi] 鸿蒙读不到 wlan0 地址")
            return .failure(WifiError("读不到手机的 WiFi 地址，请确认手机已连上 WiFi"))
        }
        let (ts, tout) = Hdc.run(["-t", usbSerial, "tmode", "port", "\(port)"], timeout: 15)
        print("[wifi] tmode port \(port): \(masked(tout))")
        guard ts == 0, !tout.contains("[Fail]") else {
            return .failure(WifiError("开启无线调试失败：\(masked(HosConnectionManager.lastLine(tout)))"))
        }
        let target = "\(ip):\(port)"
        // tmode port 会重启手机上的 hdcd，实测前后断两次：太早 tconn 连上的无线会被第二次重启带掉。
        // 所以先等 USB 掉线再回来、稳 2 秒再连；连上后要连续在线 5 秒才算成功，中途掉了就再连，最多 30 秒。
        waitForUsbBounce(usbSerial)
        let deadline = Date().addingTimeInterval(30)
        var onlineSince: Date?
        var attempt = 0
        while Date() < deadline {
            if isOnline(target) {
                let since = onlineSince ?? Date()
                onlineSince = since
                if Date().timeIntervalSince(since) >= 5 {
                    print("[wifi] 无线已连续在线 5 秒（tconn \(attempt) 次）")
                    HosWifiTwins.set(target, usb: usbSerial)
                    return .success(target)
                }
            } else {
                if onlineSince != nil { print("[wifi] 无线连上后又掉了，重连") }
                onlineSince = nil
                attempt += 1
                let (_, cout) = Hdc.run(["tconn", target], timeout: 8)
                print("[wifi] tconn 第 \(attempt) 次：\(masked(cout))")
            }
            Thread.sleep(forTimeInterval: 1)
        }
        _ = Hdc.run(["-t", usbSerial, "tmode", "port", "close"], timeout: 10)
        return .failure(WifiError("连不上手机的无线调试端口。请确认手机和 Mac 在同一 WiFi，路由器没开 AP 隔离，并在「系统设置 → 隐私与安全性 → 本地网络」里允许本 App"))
    }

    /// tmode port 之后 USB 会掉线再回来：最多等 5 秒看到掉线，再最多等 15 秒等它回来，然后再等 2 秒。
    private static func waitForUsbBounce(_ usb: String) {
        let start = Date()
        var sawOffline = false
        while Date().timeIntervalSince(start) < 5 {
            if !isOnline(usb) { sawOffline = true; break }
            Thread.sleep(forTimeInterval: 0.3)
        }
        if sawOffline {
            let back = Date()
            while Date().timeIntervalSince(back) < 15, !isOnline(usb) { Thread.sleep(forTimeInterval: 0.5) }
        }
        print("[wifi] USB \(sawOffline ? "掉线后已回来" : "没观察到掉线")，用时 \(Int(Date().timeIntervalSince(start))) 秒")
        Thread.sleep(forTimeInterval: 2)
    }

    private static func isOnline(_ target: String) -> Bool {
        HdcTargetParser.parse(Hdc.run(["list", "targets", "-v"], timeout: 8).output)
            .first { $0.serial == target }?.isOnline == true
    }

    /// 日志里不留 IP。
    private static func masked(_ s: String) -> String {
        s.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: #"(\d{1,3}\.){3}\d{1,3}"#, with: "<ip>", options: .regularExpression)
    }
}
