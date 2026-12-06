import AppKit

/// 监听 Mac 剪贴板（NSPasteboard）变化，用于「Mac → 手机」方向的剪贴板同步。
/// NSPasteboard 无变化通知，用 Timer 轮询 `changeCount`。
@MainActor
final class ClipboardMonitor {
    /// Mac 剪贴板出现新内容（用户复制）时回调，需发 SET_CLIPBOARD 到设备。
    var onChange: ((String) -> Void)?

    private var lastChangeCount: Int
    private var timer: Timer?

    init() {
        lastChangeCount = NSPasteboard.general.changeCount
    }

    func start() {
        guard timer == nil else { return }
        let t = Timer(timeInterval: 0.3, repeats: true) { [weak self] _ in
            // Timer 挂在主 RunLoop，block 一定在主线程执行，assumeIsolated 消除 actor 隔离误报。
            MainActor.assumeIsolated {
                self?.poll()
            }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    /// 设备 → Mac：写入剪贴板并同步 `lastChangeCount`，避免被 poll 当成新变化回传（死循环）。
    func setFromDevice(_ text: String) {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(text, forType: .string)
        lastChangeCount = pb.changeCount
    }

    private func poll() {
        let pb = NSPasteboard.general
        let count = pb.changeCount
        guard count != lastChangeCount else { return }
        lastChangeCount = count
        if let text = pb.string(forType: .string) {
            onChange?(text)
        }
    }
}
