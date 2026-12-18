import AppKit

// `--dump-touches` prints raw trackpad contacts for 30 seconds, for debugging.
if CommandLine.arguments.contains("--dump-touches") {
    setvbuf(stdout, nil, _IOLBF, 0)
    let monitor = TrackpadMonitor()
    monitor.onFrame = { frame in
        let fingers = frame.contacts.map { String(format: "#%d (%.3f, %.3f) p=%.3f", $0.id, $0.x, $0.y, $0.pressure) }
        print(String(format: "t=%.3f ", frame.timestamp) + fingers.joined(separator: "  "))
    }
    guard monitor.start() else {
        print("No multitouch trackpad found.")
        exit(1)
    }
    print("Touch the trackpad…")
    RunLoop.current.run(until: Date().addingTimeInterval(30))
    exit(0)
}

let app = NSApplication.shared
let controller = AppController()
app.delegate = controller
app.setActivationPolicy(Settings.shared.showInDock ? .regular : .accessory)
app.run()
