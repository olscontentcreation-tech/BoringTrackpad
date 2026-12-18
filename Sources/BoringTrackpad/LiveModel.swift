import Foundation

/// Live trackpad state for the Settings window. Only updated while it is visible.
final class LiveModel: ObservableObject {
    static let shared = LiveModel()

    struct Finger: Identifiable {
        let id: Int32
        var x, y, pressure: Double
    }

    @Published var fingers: [Finger] = []
    @Published var phase: EnginePhase = .idle
    /// Strongest pressure currently on the pad, for the firmness meter.
    @Published var pressure = 0.0

    /// The last knock gesture heard, for the Knocks page.
    @Published var lastKnock: (count: Int, at: Date)?

    func noteKnock(_ count: Int) { lastKnock = (count, Date()) }

    let calibration = Calibration()
    var isObserved = false
    private var lastPublish: TimeInterval = 0

    func update(_ frame: TouchFrame, phase: EnginePhase) {
        calibration.feed(frame)
        guard isObserved else { return }
        // ~60 fps is plenty for the UI; always publish the finger lifting off.
        guard frame.contacts.isEmpty || frame.timestamp - lastPublish > 1.0 / 60 else { return }
        lastPublish = frame.timestamp
        fingers = frame.contacts.map { Finger(id: $0.id, x: $0.x, y: $0.y, pressure: $0.pressure) }
        pressure = frame.contacts.map(\.pressure).max() ?? 0
        if self.phase != phase { self.phase = phase }
    }
}

/// Two-step calibration: rest a finger lightly, then press firmly.
/// The threshold lands a bit past halfway between the two.
final class Calibration: ObservableObject {
    enum Step: Equatable {
        case idle, light, firm, done, failed
    }

    @Published private(set) var step: Step = .idle
    @Published private(set) var progress = 0.0

    var isRunning: Bool { step == .light || step == .firm }

    private static let duration: TimeInterval = 1.5
    private var samples: [Double] = []
    private var touchStart: TimeInterval?
    private var needsLift = false
    private var lightLevel = 0.0

    func start() {
        step = .light
        restartStep()
        needsLift = false
    }

    func cancel() {
        step = .idle
    }

    func feed(_ frame: TouchFrame) {
        guard isRunning else { return }
        guard let pressure = frame.contacts.map(\.pressure).max() else {
            // Lifting mid-step starts the step over.
            needsLift = false
            restartStep()
            return
        }
        guard !needsLift else { return }

        let start = touchStart ?? frame.timestamp
        touchStart = start
        let elapsed = frame.timestamp - start
        guard elapsed > 0.15 else { return } // skip the landing
        samples.append(pressure)
        progress = min(elapsed / Self.duration, 1)
        guard elapsed >= Self.duration else { return }

        let sorted = samples.sorted()
        Haptics.thump()
        if step == .light {
            lightLevel = sorted[sorted.count / 2]
            step = .firm
            restartStep()
            needsLift = true
        } else {
            let firm = sorted[Int(Double(sorted.count - 1) * 0.9)]
            if firm > lightLevel * 1.15 {
                Settings.shared.pressThreshold = lightLevel + (firm - lightLevel) * 0.55
                Settings.shared.pressCalibrated = true
                step = .done
            } else {
                step = .failed
            }
        }
    }

    private func restartStep() {
        samples = []
        touchStart = nil
        progress = 0
    }
}
