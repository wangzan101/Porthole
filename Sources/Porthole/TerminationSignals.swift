import AppKit

/// `kill`、Ctrl-C 发来的 SIGTERM / SIGINT 默认直接结束进程，`applicationWillTerminate` 不会跑，
/// 手机上会留下 hdc 转发。接住后走正常退出（关掉各会话、拆转发）；退出卡住时再来一次信号就直接结束。
/// `kill -9` 接不住，只能靠下次连接时按 HosForwardStore 补拆。
@MainActor
final class TerminationSignals {
    private var sources: [DispatchSourceSignal] = []
    private var requested = false

    func install() {
        for sig in [SIGTERM, SIGINT] {
            signal(sig, SIG_IGN) // 关掉默认处理（直接结束进程），交给下面的 dispatch source
            let source = DispatchSource.makeSignalSource(signal: sig, queue: .main)
            source.setEventHandler { [weak self] in
                MainActor.assumeIsolated { self?.handle(sig) }
            }
            source.resume()
            sources.append(source)
        }
    }

    private func handle(_ sig: Int32) {
        if requested {
            print("[app] 再次收到信号 \(sig)，直接退出")
            exit(1)
        }
        requested = true
        print("[app] 收到信号 \(sig)，正常退出（会拆掉手机上的转发）")
        NSApp.terminate(nil)
    }
}
