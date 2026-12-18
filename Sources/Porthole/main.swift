import AppKit
import Darwin

setbuf(stdout, nil)
signal(SIGPIPE, SIG_IGN)

let terminationSignals = TerminationSignals()
terminationSignals.install()

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.regular)
app.run()
