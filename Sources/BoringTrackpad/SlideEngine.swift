import Foundation

enum MediaCommand {
    case playPause, next, previous, mute
}

/// Everything the engine reads from the outside world when a gesture starts.
struct EngineConfig {
    var leftAction: EdgeAction = .brightness
    var rightAction: EdgeAction = .volume
    var edgeWidth = 0.15
    var bottomQuarterOnly = false
    var sensitivity = 1.0
    var fine = false
    var modifierOK = true
    /// Corners with an action; the others behave like the edges around them.
    var corners: Set<Corner> = [.topRight]
    var mediaStrip = true
    var mediaReverse = false
    var tapToPlay = true
    var requirePress = true
    var pressThreshold = 0.9
    var requireHold = false
    var holdTime = 0.3
}

/// What the engine is doing right now, for the live view in Settings.
enum EnginePhase: Equatable {
    case idle
    /// A finger is on an edge but hasn't pressed firmly / held still yet.
    case waiting
    /// Press or hold satisfied: sliding now changes the level.
    case armed
    case sliding(EdgeAction)
}

/// Turns raw touch frames into edge slides, corner taps and media swipes.
///
/// A slide must be *armed* first (a firm press and/or holding still, per the
/// settings) before any movement counts. A finger that moves before it is
/// armed is a brush from a typing hand and the touch is ignored until lifted.
final class SlideEngine {
    var config: () -> EngineConfig = { EngineConfig() }
    var currentLevel: (EdgeAction) -> Double = { _ in 0.5 }

    /// Fired once when a press/hold arms a gesture (for a haptic "ready" tick).
    var onArm: (() -> Void)?
    var onSlideBegin: ((EdgeAction) -> Void)?
    var onSlide: ((EdgeAction, Double) -> Void)?
    /// Fired each time the level crosses a step boundary (for haptics).
    var onTick: ((EdgeAction) -> Void)?
    var onSlideEnd: ((EdgeAction) -> Void)?
    var onCommand: ((MediaCommand) -> Void)?
    var onCorner: ((Corner) -> Void)?
    /// Size of a corner, as a fraction of the pad.
    static let cornerSize = 0.15

    /// How long a fresh touch is ignored while the finger settles.
    private static let settleTime: TimeInterval = 0.06
    /// Movement allowed before arming; more means a brush, not a press.
    private static let armSlop = 0.025
    /// Vertical travel (fraction of pad height, ~2 mm) after arming before a slide starts.
    private static let activationDistance = 0.03

    private enum Kind {
        case slider(EdgeAction, startLevel: Double, span: Double)
        case media
        case corner(Corner)
        case ignored
    }

    private struct Gesture {
        var kind: Kind
        var rules: EngineConfig
        var startX, startY: Double
        var lastX, lastY: Double
        var startTime, lastSeen: TimeInterval
        var pressure: Double
        var steps: Double
        var armed = false
        var moved = false
        var consumed = false
        var lastStep = 0
        var lostFrames = 0
    }

    private var gesture: Gesture?
    private var lastCornerTap: (corner: Corner, time: TimeInterval)?
    private var lastMediaTap: TimeInterval = -10

    /// True while a slider gesture is actually moving (drives cursor freeze).
    var isSliding: Bool {
        guard let gesture, case .slider = gesture.kind else { return false }
        return gesture.moved
    }

    var phase: EnginePhase {
        guard let g = gesture else { return .idle }
        switch g.kind {
        case let .slider(action, _, _):
            if g.moved { return .sliding(action) }
            return g.armed ? .armed : .waiting
        case .media:
            return g.armed ? .armed : .waiting
        case .corner:
            return .waiting
        case .ignored:
            return .idle
        }
    }

    func reset() {
        if let gesture { cancel(gesture) }
        gesture = nil
    }

    func process(_ frame: TouchFrame) {
        let contacts = frame.contacts

        guard var current = gesture else {
            if contacts.count == 1 {
                gesture = begin(contacts[0], at: frame.timestamp, config: config())
            }
            return
        }

        if contacts.isEmpty {
            // A slide survives a few dropped frames so it doesn't stop halfway.
            current.lostFrames += 1
            if !current.moved || current.lostFrames > 5 || frame.timestamp - current.lastSeen > 0.12 {
                finish(current, at: frame.timestamp)
                gesture = nil
            } else {
                gesture = current
            }
            return
        }

        guard contacts.count == 1 else {
            // A second finger means a system gesture: step aside.
            cancel(current)
            current.kind = .ignored
            current.moved = false
            gesture = current
            return
        }

        let touch = contacts[0]
        current.lostFrames = 0
        current.lastX = touch.x
        current.lastY = touch.y
        current.pressure = touch.pressure
        current.lastSeen = frame.timestamp
        update(&current)
        gesture = current
    }

    // MARK: - Lifecycle

    private func begin(_ touch: TouchContact, at time: TimeInterval, config: EngineConfig) -> Gesture {
        var g = Gesture(kind: .ignored, rules: config, startX: touch.x, startY: touch.y,
                        lastX: touch.x, lastY: touch.y, startTime: time, lastSeen: time,
                        pressure: touch.pressure, steps: config.fine ? 64 : 16)
        guard config.modifierOK else { return g }

        let w = config.edgeWidth
        let x = touch.x, y = touch.y

        let c = Self.cornerSize
        if x <= c || x >= 1 - c, y <= c || y >= 1 - c {
            let corner: Corner = y >= 1 - c ? (x <= c ? .topLeft : .topRight) : (x <= c ? .bottomLeft : .bottomRight)
            if config.corners.contains(corner) {
                g.kind = .corner(corner)
                return g
            }
        }

        // Closest edge wins in the corners.
        var candidates: [(kind: Int, distance: Double)] = []
        if x <= w { candidates.append((0, x)) }
        if x >= 1 - w { candidates.append((1, 1 - x)) }
        if y <= w { candidates.append((2, y)) }
        guard let edge = candidates.min(by: { $0.distance < $1.distance })?.kind else { return g }

        if edge == 2 {
            if config.mediaStrip { g.kind = .media }
            return g
        }
        if config.bottomQuarterOnly && y > 0.25 { return g }

        g.kind = sliderKind(edge == 0 ? config.leftAction : config.rightAction, rules: config)
        return g
    }

    private func sliderKind(_ action: EdgeAction, rules: EngineConfig) -> Kind {
        // Sliding three quarters of the usable height covers the full range.
        let span = 0.75 * (rules.bottomQuarterOnly ? 0.25 : 1.0) / max(rules.sensitivity, 0.1)
        return .slider(action, startLevel: currentLevel(action), span: span)
    }

    /// Waits for the finger to settle, then for a firm press and/or a still hold.
    /// Returns true once the gesture is armed; re-anchors the start point there.
    private func arm(_ g: inout Gesture) -> Bool {
        if g.armed { return true }

        let elapsed = g.lastSeen - g.startTime
        if elapsed < Self.settleTime {
            g.startX = g.lastX
            g.startY = g.lastY
            return false
        }

        let rules = g.rules
        let gated = rules.requirePress || rules.requireHold
        if gated && hypot(g.lastX - g.startX, g.lastY - g.startY) > Self.armSlop {
            g.kind = .ignored
            return false
        }

        let pressed = !rules.requirePress || g.pressure >= rules.pressThreshold
        let held = !rules.requireHold || elapsed >= rules.holdTime
        guard pressed && held else { return false }

        g.armed = true
        g.startX = g.lastX
        g.startY = g.lastY
        if gated { onArm?() }
        return true
    }

    private func update(_ g: inout Gesture) {
        switch g.kind {
        case let .corner(corner):
            // Touching a corner then sliding is a slide on the edge it belongs to.
            let dx = g.lastX - g.startX, dy = g.lastY - g.startY
            if !corner.isTop, g.rules.mediaStrip, abs(dx) > 0.012, abs(dx) > abs(dy) {
                g.kind = .media
            } else if abs(dy) > 0.012 {
                g.kind = sliderKind(corner.isLeft ? g.rules.leftAction : g.rules.rightAction, rules: g.rules)
            } else {
                return
            }
            g.startX = g.lastX
            g.startY = g.lastY
            update(&g)

        case let .slider(action, startLevel, span):
            guard arm(&g) else { return }
            let dx = g.lastX - g.startX
            let dy = g.lastY - g.startY

            if !g.moved {
                // Mostly sideways means the user is moving the cursor, not sliding.
                if abs(dx) > Self.activationDistance && abs(dx) > abs(dy) {
                    g.kind = .ignored
                    return
                }
                guard abs(dy) > Self.activationDistance, abs(dy) > abs(dx) * 1.5 else { return }
                // Measure from here so the level doesn't jump by the dead zone.
                g.moved = true
                g.startY = g.lastY
                g.lastStep = Int((startLevel * g.steps).rounded())
                onSlideBegin?(action)
                return
            }

            let raw = min(max(startLevel + dy / span, 0), 1)
            let step = Int((raw * g.steps).rounded())
            if step != g.lastStep {
                g.lastStep = step
                onSlide?(action, Double(step) / g.steps)
                onTick?(action)
            }

        case .media:
            guard arm(&g) else { return }
            let dx = g.lastX - g.startX
            if abs(dx) > 0.02 { g.moved = true }
            guard abs(dx) > 0.12, !g.consumed else { return }
            g.consumed = true
            var forward = dx > 0
            if g.rules.mediaReverse { forward.toggle() }
            onCommand?(forward ? .next : .previous)

        case .ignored:
            break
        }
    }

    private func finish(_ g: Gesture, at time: TimeInterval) {
        let isTap = !g.moved && time - g.startTime < 0.4

        switch g.kind {
        case let .slider(action, _, _):
            if g.moved { onSlideEnd?(action) }
        case .media:
            guard isTap, g.rules.tapToPlay else { return }
            if time - lastMediaTap < 0.45 {
                lastMediaTap = -10
                onCommand?(.playPause)
            } else {
                lastMediaTap = time
            }
        case let .corner(corner):
            guard isTap else { return }
            if let last = lastCornerTap, last.corner == corner, time - last.time < 0.45 {
                lastCornerTap = nil
                onCorner?(corner)
            } else {
                lastCornerTap = (corner, time)
            }
        case .ignored:
            break
        }
    }

    private func cancel(_ g: Gesture) {
        if case let .slider(action, _, _) = g.kind, g.moved { onSlideEnd?(action) }
    }
}
