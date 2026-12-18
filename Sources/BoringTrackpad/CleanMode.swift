import AppKit
import CoreGraphics

/// Locks the keyboard, trackpad and media keys for a short time so they can be
/// wiped clean. It ends on its own, or early by holding Esc for two seconds.
///
/// Needs Accessibility: it swallows input with an event tap.
final class CleanMode {
    static let escapeHold: TimeInterval = 2

    /// Called every second with the seconds left; 0 means it just ended.
    var onCountdown: ((Int) -> Void)?

    private(set) var isActive = false
    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    private var timer: Timer?
    private var endsAt = Date()
    private var escapeDown: Date?

    private static let swallowed: [CGEventType] = [
        .keyDown, .keyUp, .flagsChanged,
        .leftMouseDown, .leftMouseUp, .rightMouseDown, .rightMouseUp, .otherMouseDown, .otherMouseUp,
        .leftMouseDragged, .rightMouseDragged, .otherMouseDragged, .scrollWheel,
    ]
    /// NX_SYSDEFINED: media and brightness keys.
    private static let systemDefined: UInt64 = 1 << 14

    @discardableResult
    func start(seconds: Int) -> Bool {
        guard !isActive else { return true }
        let mask = Self.swallowed.reduce(Self.systemDefined) { $0 | (1 << $1.rawValue) }
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
            eventsOfInterest: CGEventMask(mask),
            callback: { _, type, event, context in
                guard let context else { return Unmanaged.passUnretained(event) }
                let mode = Unmanaged<CleanMode>.fromOpaque(context).takeUnretainedValue()
                return mode.handle(type, event)
            },
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else { return false }

        self.tap = tap
        source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        // The pointer stays put too, so a wipe can't drag anything around.
        CGAssociateMouseAndMouseCursorPosition(0)

        isActive = true
        endsAt = Date().addingTimeInterval(TimeInterval(seconds))
        escapeDown = nil
        onCountdown?(seconds)
        timer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in self?.tick() }
        return true
    }

    func stop() {
        guard isActive else { return }
        isActive = false
        timer?.invalidate()
        timer = nil
        if let tap { CGEvent.tapEnable(tap: tap, enable: false) }
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        tap = nil
        source = nil
        CGAssociateMouseAndMouseCursorPosition(1)
        onCountdown?(0)
    }

    private var lastShown = -1

    private func tick() {
        if let escapeDown, Date().timeIntervalSince(escapeDown) >= Self.escapeHold {
            stop()
            return
        }
        let left = Int(endsAt.timeIntervalSinceNow.rounded(.up))
        if left <= 0 {
            stop()
        } else if left != lastShown {
            lastShown = left
            onCountdown?(left)
        }
    }

    private func handle(_ type: CGEventType, _ event: CGEvent) -> Unmanaged<CGEvent>? {
        switch type {
        case .tapDisabledByTimeout, .tapDisabledByUserInput:
            if let tap, isActive { CGEvent.tapEnable(tap: tap, enable: true) }
            return Unmanaged.passUnretained(event)
        case .keyDown where event.getIntegerValueField(.keyboardEventKeycode) == 53:
            if escapeDown == nil { escapeDown = Date() }
        case .keyUp where event.getIntegerValueField(.keyboardEventKeycode) == 53:
            escapeDown = nil
        default:
            break
        }
        return nil
    }
}
