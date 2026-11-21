import AppKit
import CoreVideo
import AndroidMirrorCore

/// App 组装：窗口、宽高比锁定、设备检测、串起 连接/解码/渲染/输入。
final class AppDelegate: NSObject, NSApplicationDelegate, @unchecked Sendable {
    var window: NSWindow!
    var view: MirrorView!
    let decoder = VideoDecoder()
    var renderer: MetalRenderer!
    var connection: ConnectionManager!
    var firstFrameLogged = false
    /// 已应用到窗口宽高比的视频尺寸，用于检测首帧/旋转触发的尺寸变化。
    var appliedWidth = 0
    var appliedHeight = 0

    func applicationDidFinishLaunching(_ notification: Notification) {
        let serial = detectSerial() ?? "324662532614"
        connection = ConnectionManager(serial: serial)
        print("[app] 使用设备: \(serial)")

        let initial = NSRect(x: 0, y: 0, width: 420, height: 900)
        view = MirrorView(frame: initial)
        renderer = MetalRenderer(view: view)

        decoder.onFrame = { [weak self] pb in
            guard let self else { return }
            self.renderer.setFrame(pb)
            if !self.firstFrameLogged {
                self.firstFrameLogged = true
                let w = CVPixelBufferGetWidth(pb)
                let h = CVPixelBufferGetHeight(pb)
                let fmt = CVPixelBufferGetPixelFormatType(pb)
                print("[frame] 第一帧: \(w)x\(h) format=0x\(String(format: "%08x", fmt))")
            }
            // 尺寸变化（首帧或旋转）时重设窗口宽高比，避免画面拉伸（Review Focus 2）。
            let vw = self.decoder.videoWidth
            let vh = self.decoder.videoHeight
            guard vw > 0, vh > 0, (vw != self.appliedWidth || vh != self.appliedHeight) else { return }
            self.appliedWidth = vw
            self.appliedHeight = vh
            Task { @MainActor [weak self] in
                guard let self else { return }
                let vw = CGFloat(self.decoder.videoWidth)
                let vh = CGFloat(self.decoder.videoHeight)
                guard vw > 0, vh > 0 else { return }
                self.window.contentAspectRatio = NSSize(width: vw, height: vh)
                let curW = self.view.bounds.width
                let targetH = curW * vh / vw
                var frame = self.window.frame
                let chrome = frame.height - self.view.frame.height
                frame.size.height = targetH + chrome
                self.window.setFrame(frame, display: true)
            }
        }

        view.onTouch = { [weak self] action, point in
            self?.handleTouch(action: action, point: point)
        }
        view.onScroll = { [weak self] point, v, h in
            self?.handleScroll(point: point, vscroll: v, hscroll: h)
        }

        window = NSWindow(contentRect: initial,
            styleMask: [.titled, .closable, .resizable, .miniaturizable],
            backing: .buffered, defer: false)
        window.title = "Android Mirror"
        window.contentView = view
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)

        DispatchQueue.global().async { [weak self] in
            guard let self else { return }
            self.connection.run(videoHandler: { [weak self] fd in
                self?.videoLoop(fd: fd)
            })
        }
    }

    // MARK: - 输入

    @MainActor
    func handleTouch(action: UInt8, point: CGPoint) {
        let vw = Double(decoder.videoWidth)
        let vh = Double(decoder.videoHeight)
        guard vw > 0, vh > 0, view.bounds.width > 0, view.bounds.height > 0 else { return }
        let (x, y) = CoordinateMapper.mapToDevice(px: Double(point.x), py: Double(point.y),
            viewW: Double(view.bounds.width), viewH: Double(view.bounds.height),
            videoW: vw, videoH: vh)
        let w = UInt16(vw), h = UInt16(vh)
        let actionButton: UInt32 = action == AMOTION_MOVE ? 0 : BTN_PRIMARY
        let buttons: UInt32 = action == AMOTION_UP ? 0 : BTN_PRIMARY
        let msg = ControlMessage.touch(action: action, x: x, y: y, width: w, height: h,
            actionButton: actionButton, buttons: buttons)
        connection.send(msg)
    }

    @MainActor
    func handleScroll(point: CGPoint, vscroll: Float, hscroll: Float) {
        let vw = Double(decoder.videoWidth)
        let vh = Double(decoder.videoHeight)
        guard vw > 0, vh > 0, view.bounds.width > 0, view.bounds.height > 0 else { return }
        let (x, y) = CoordinateMapper.mapToDevice(px: Double(point.x), py: Double(point.y),
            viewW: Double(view.bounds.width), viewH: Double(view.bounds.height),
            videoW: vw, videoH: vh)
        let w = UInt16(vw), h = UInt16(vh)
        let msg = ControlMessage.scroll(x: x, y: y, width: w, height: h, vscroll: vscroll, hscroll: hscroll)
        connection.send(msg)
    }

    // MARK: - 视频流

    func videoLoop(fd: Int32) {
        // 新连接开始：清空上一个流的解码状态，避免残留旧 session/format 误解码。
        decoder.reset()
        var nameBuf = [UInt8](repeating: 0, count: 64)
        guard ConnectionManager.readAll(fd, &nameBuf, 64) else { print("[video] 读设备名失败"); return }
        let name = String(bytes: nameBuf.prefix { $0 != 0 }, encoding: .utf8) ?? "?"
        print("[video] 设备名: \(name)")

        guard let codec = ConnectionManager.readU32(fd) else { print("[video] 读 codec 失败"); return }
        print("[video] codec: \(String(format: "%08x", codec))")

        var header = [UInt8](repeating: 0, count: 12)
        var frameCount = 0
        while ConnectionManager.readAll(fd, &header, 12) {
            guard let fh = VideoStreamParser.parseFrameHeader(header) else { break }
            if fh.kind == .session {
                print("[video] session \(fh.width)x\(fh.height)")
                continue
            }
            guard fh.size > 0, fh.size < 4_000_000 else { break }
            var payload = [UInt8](repeating: 0, count: fh.size)
            guard ConnectionManager.readAll(fd, &payload, fh.size) else { break }
            decoder.feed(payload, isConfig: fh.isConfig)
            frameCount += 1
            if frameCount % 60 == 0 { print("[video] 已解码 \(frameCount) 帧") }
        }
        print("[video] 流结束, 共 \(frameCount) 帧")
    }

    // MARK: - 设备检测

    func detectSerial() -> String? {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: ConnectionManager.adbPath)
        p.arguments = ["devices"]
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = pipe
        try? p.run()
        p.waitUntilExit()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        let text = String(data: data, encoding: .utf8) ?? ""
        for line in text.split(separator: "\n") {
            let parts = line.split(separator: "\t")
            if parts.count == 2, parts[1] == "device" {
                return String(parts[0])
            }
        }
        return nil
    }
}
