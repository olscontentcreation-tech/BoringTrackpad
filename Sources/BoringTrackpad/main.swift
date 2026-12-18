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

// `--dump-knocks` prints motion-sensor jolts and detected knocks for 30 seconds.
if CommandLine.arguments.contains("--dump-knocks") {
    setvbuf(stdout, nil, _IOLBF, 0)
    let sensor = MotionSensor()
    let detector = KnockDetector()
    detector.threshold = Settings.shared.knockThreshold
    detector.isBusy = { RecentInput.secondsSinceActivity() < 0.35 }
    detector.onKnocks = { print("→ \($0 == 2 ? "double" : "triple") knock") }
    sensor.onSample = { x, y, z, time in detector.feed(x: x, y: y, z: z, at: time) }
    guard sensor.start() else {
        print("No motion sensor found.")
        exit(1)
    }
    print(String(format: "Knock on the laptop… (threshold %.3f g)", detector.threshold))
    Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { _ in
        let jolt = detector.takeStrongestJolt()
        if jolt > detector.threshold * 0.3 { print(String(format: "jolt %.3f g", jolt)) }
    }
    RunLoop.current.run(until: Date().addingTimeInterval(30))
    sensor.stop()
    exit(0)
}

let app = NSApplication.shared
let controller = AppController()
app.delegate = controller
app.setActivationPolicy(Settings.shared.showInDock ? .regular : .accessory)
app.run()
