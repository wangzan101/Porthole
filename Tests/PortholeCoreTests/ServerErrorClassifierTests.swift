import Testing
@testable import PortholeCore

@Suite struct ServerErrorClassifierTests {
    /// 真实日志：三星等没有 /dev/uhid 的机型，注册 UHID 键盘时手机端服务整个退出。
    /// 格式取自 scrcpy `Ln.e`（`[server] ERROR: <msg>` + 不带前缀的 Java 栈）。
    static let uhidLog = """
        [server] INFO: Device: [samsung] samsung SM-G991B (Android 13)
        [server] ERROR: Controller error
        java.io.IOException: android.system.ErrnoException: open failed: ENOENT (No such file or directory)
        \tat com.genymobile.scrcpy.control.UhidManager.open(UhidManager.java:84)
        \tat com.genymobile.scrcpy.control.Controller.handleEvent(Controller.java:399)
        \tat com.genymobile.scrcpy.control.Controller.control(Controller.java:246)
        \tat java.lang.Thread.run(Thread.java:1012)
        Caused by: android.system.ErrnoException: open failed: ENOENT (No such file or directory)
        \tat libcore.io.Linux.open(Native Method)
        \tat libcore.io.ForwardingOs.open(ForwardingOs.java:563)
        """

    @Test func detectsUhidFailure() {
        let d = ServerErrorClassifier.diagnose(Self.uhidLog)
        #expect(d?.kind == .uhidUnavailable)
    }

    /// 栈被截断、只剩最里层时也要认出来——管道是分段读的，不保证拿到整段栈。
    @Test func detectsUhidFailureFromTruncatedLog() {
        let truncated = """
            [server] ERROR: Controller error
            java.io.IOException: android.system.ErrnoException: open failed: ENOENT (No such file or directory)
            \tat com.genymobile.scrcpy.control.UhidManager.open(UhidManager.java:84)
            """
        #expect(ServerErrorClassifier.diagnose(truncated)?.kind == .uhidUnavailable)
    }

    @Test func uhidMessageIsReadableChineseNotAJavaStackLine() {
        let msg = ServerErrorClassifier.diagnose(Self.uhidLog)?.message ?? ""
        #expect(!msg.contains("ErrnoException"))
        #expect(!msg.contains("ENOENT"))
        #expect(msg.contains("键盘"))
    }

    /// 回归：以前取的是最后一条含 Exception 的行，也就是最里层的 `Caused by:`，
    /// 用户看到的就是一句看不懂的 ENOENT。
    @Test func otherErrorShowsFirstErrorLineNotDeepestCausedBy() {
        let log = """
            [server] ERROR: Could not create video encoder 'c2.android.avc.encoder'
            java.lang.IllegalStateException: configure failed
            \tat android.media.MediaCodec.native_configure(Native Method)
            Caused by: android.system.ErrnoException: boom (Some other thing)
            """
        let d = ServerErrorClassifier.diagnose(log)
        #expect(d?.kind == .other)
        #expect(d?.message == "手机端报错：Could not create video encoder 'c2.android.avc.encoder'")
    }

    /// 没有 `[server] ERROR:` 行时退而取顶层异常行，但不要栈帧、不要 `Caused by:`。
    @Test func fallsBackToTopLevelExceptionLine() {
        let log = """
            java.lang.NullPointerException: something was null
            \tat com.genymobile.scrcpy.Server.main(Server.java:1)
            Caused by: java.lang.IllegalStateException: inner
            """
        #expect(ServerErrorClassifier.diagnose(log)?.message == "手机端报错：java.lang.NullPointerException: something was null")
    }

    @Test func cleanLogHasNoDiagnosis() {
        let log = """
            [server] INFO: Device: [Google] Google Pixel 7 (Android 14)
            [server] DEBUG: Using encoder 'c2.android.avc.encoder'
            """
        #expect(ServerErrorClassifier.diagnose(log) == nil)
    }

    @Test func emptyLogHasNoDiagnosis() {
        #expect(ServerErrorClassifier.diagnose("") == nil)
    }

    @Test func longMessageIsTruncated() {
        let log = "[server] ERROR: " + String(repeating: "长", count: 500)
        let msg = ServerErrorClassifier.diagnose(log)?.message ?? ""
        #expect(msg.count <= 220)
    }

    // MARK: - /dev/uhid 探测输出

    @Test func probeOutputAccepted() {
        #expect(ServerErrorClassifier.uhidProbeSucceeded("PORTHOLE_UHID_OK\n"))
        #expect(ServerErrorClassifier.uhidProbeSucceeded("PORTHOLE_UHID_OK\r\n"))
    }

    @Test func probeOutputRejected() {
        #expect(!ServerErrorClassifier.uhidProbeSucceeded(""))
        #expect(!ServerErrorClassifier.uhidProbeSucceeded("/dev/uhid: No such file or directory\n"))
        #expect(!ServerErrorClassifier.uhidProbeSucceeded("error: device offline\n"))
    }
}
