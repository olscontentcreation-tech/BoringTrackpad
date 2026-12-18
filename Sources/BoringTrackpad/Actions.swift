import AppKit
import CoreGraphics

/// Something a corner tap or a chassis knock can do.
enum ActionKind: String, CaseIterable, Identifiable, Codable {
    case none
    case mute, playPause, nextTrack, previousTrack
    case missionControl, appWindows, showDesktop, spotlight, screenshot, lockScreen
    case cleanMode
    case keyboardShortcut, runShortcut

    var id: String { rawValue }

    var title: String {
        switch self {
        case .none: return "Nothing"
        case .mute: return "Mute / unmute"
        case .playPause: return "Play / pause"
        case .nextTrack: return "Next track"
        case .previousTrack: return "Previous track"
        case .missionControl: return "Mission Control"
        case .appWindows: return "App windows"
        case .showDesktop: return "Show desktop"
        case .spotlight: return "Spotlight"
        case .screenshot: return "Screenshot tools"
        case .lockScreen: return "Lock screen"
        case .cleanMode: return "Clean keyboard & trackpad"
        case .keyboardShortcut: return "Keyboard shortcut…"
        case .runShortcut: return "Run a Shortcut…"
        }
    }

    var symbol: String {
        switch self {
        case .none: return "circle.dashed"
        case .mute: return "speaker.slash.fill"
        case .playPause: return "playpause.fill"
        case .nextTrack: return "forward.fill"
        case .previousTrack: return "backward.fill"
        case .missionControl: return "rectangle.3.group.fill"
        case .appWindows: return "macwindow.on.rectangle"
        case .showDesktop: return "menubar.dock.rectangle"
        case .spotlight: return "magnifyingglass"
        case .screenshot: return "camera.viewfinder"
        case .lockScreen: return "lock.fill"
        case .cleanMode: return "sparkles"
        case .keyboardShortcut: return "command"
        case .runShortcut: return "square.stack.3d.up.fill"
        }
    }

    /// Posting keys or mouse events needs Accessibility.
    var needsAccessibility: Bool {
        switch self {
        case .none, .mute, .missionControl, .appWindows, .showDesktop, .runShortcut: return false
        default: return true
        }
    }
}

/// A recorded key press, e.g. ⌃⌥⌘T.
struct KeyCombo: Codable, Equatable {
    var keyCode: UInt16
    var flags: UInt64
    var label: String

    static let modifierMask: NSEvent.ModifierFlags = [.command, .option, .control, .shift, .function]

    init(keyCode: UInt16, flags: UInt64, label: String) {
        self.keyCode = keyCode
        self.flags = flags
        self.label = label
    }

    init(event: NSEvent) {
        let modifiers = event.modifierFlags.intersection(Self.modifierMask)
        var flags: CGEventFlags = []
        var prefix = ""
        if modifiers.contains(.control) { flags.insert(.maskControl); prefix += "⌃" }
        if modifiers.contains(.option) { flags.insert(.maskAlternate); prefix += "⌥" }
        if modifiers.contains(.shift) { flags.insert(.maskShift); prefix += "⇧" }
        if modifiers.contains(.command) { flags.insert(.maskCommand); prefix += "⌘" }
        if modifiers.contains(.function) { flags.insert(.maskSecondaryFn) }
        self.init(keyCode: event.keyCode, flags: flags.rawValue,
                  label: prefix + Self.keyName(event.keyCode, event.charactersIgnoringModifiers))
    }

    private static func keyName(_ code: UInt16, _ characters: String?) -> String {
        let named: [UInt16: String] = [
            36: "↩", 48: "⇥", 49: "Space", 51: "⌫", 53: "⎋", 117: "⌦",
            123: "←", 124: "→", 125: "↓", 126: "↑", 115: "↖", 119: "↘", 116: "⇞", 121: "⇟",
            122: "F1", 120: "F2", 99: "F3", 118: "F4", 96: "F5", 97: "F6",
            98: "F7", 100: "F8", 101: "F9", 109: "F10", 103: "F11", 111: "F12",
        ]
        if let name = named[code] { return name }
        let text = (characters ?? "").uppercased().trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? "Key \(code)" : text
    }
}

/// What a trigger is set to do, persisted as JSON.
struct GestureAction: Codable, Equatable {
    var kind: ActionKind = .none
    var combo: KeyCombo?
    var shortcutName = ""

    static let none = GestureAction()

    init(kind: ActionKind = .none, combo: KeyCombo? = nil, shortcutName: String = "") {
        self.kind = kind
        self.combo = combo
        self.shortcutName = shortcutName
    }

    /// False when nothing is set, or a shortcut/Shortcut hasn't been filled in yet.
    var isActive: Bool {
        switch kind {
        case .none: return false
        case .keyboardShortcut: return combo != nil
        case .runShortcut: return !shortcutName.trimmingCharacters(in: .whitespaces).isEmpty
        default: return true
        }
    }

    var caption: String {
        switch kind {
        case .keyboardShortcut: return combo?.label ?? "Keyboard shortcut"
        case .runShortcut: return shortcutName.isEmpty ? "Shortcut" : shortcutName
        default: return kind.title
        }
    }

    static func decode(_ string: String?) -> GestureAction? {
        guard let data = string?.data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode(GestureAction.self, from: data)
    }

    var encoded: String {
        (try? JSONEncoder().encode(self)).flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
    }
}

// MARK: - Running actions

/// Synthesises key presses and mouse clicks.
enum Synthetic {
    static func key(_ code: UInt16, flags: CGEventFlags) {
        let source = CGEventSource(stateID: .hidSystemState)
        for down in [true, false] {
            let event = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: down)
            event?.flags = flags
            event?.post(tap: .cghidEventTap)
        }
    }

    static func middleClick() {
        let location = CGEvent(source: nil)?.location ?? .zero
        for type in [CGEventType.otherMouseDown, .otherMouseUp] {
            let event = CGEvent(mouseEventSource: nil, mouseType: type,
                                mouseCursorPosition: location, mouseButton: .center)
            event?.post(tap: .cghidEventTap)
        }
    }
}

enum SystemActions {
    /// Mission Control's own binary: no argument opens it, 1 shows the desktop, 2 shows app windows.
    static func missionControl(_ argument: String? = nil) {
        launch("/System/Applications/Mission Control.app/Contents/MacOS/Mission Control",
               argument.map { [$0] } ?? [])
    }

    /// Runs a Shortcuts automation by name, so any macro Shortcuts can do is a knock away.
    static func runShortcut(named name: String) {
        launch("/usr/bin/shortcuts", ["run", name])
    }

    private static func launch(_ path: String, _ arguments: [String]) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        do {
            try process.run()
        } catch {
            NSLog("BoringTrackpad: couldn't run \(path): \(error)")
        }
    }
}
