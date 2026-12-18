import Foundation

enum EdgeAction: String {
    case brightness
    case volume
}

enum ModifierRequirement: String, CaseIterable, Identifiable {
    case none, fn, option, control

    var id: String { rawValue }

    var title: String {
        switch self {
        case .none: return "None"
        case .fn: return "fn"
        case .option: return "⌥ Option"
        case .control: return "⌃ Control"
        }
    }

    func isSatisfied(by state: ModifierState) -> Bool {
        switch self {
        case .none: return true
        case .fn: return state.contains(.fn)
        case .option: return state.contains(.option)
        case .control: return state.contains(.control)
        }
    }
}

/// The four corners of the trackpad. Each can run an action on a double-tap.
enum Corner: Int, CaseIterable, Identifiable {
    case topLeft, topRight, bottomLeft, bottomRight

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .topLeft: return "Top left"
        case .topRight: return "Top right"
        case .bottomLeft: return "Bottom left"
        case .bottomRight: return "Bottom right"
        }
    }

    var isTop: Bool { self == .topLeft || self == .topRight }
    var isLeft: Bool { self == .topLeft || self == .bottomLeft }
}

/// User preferences, persisted to UserDefaults on every change.
final class Settings: ObservableObject {
    static let shared = Settings()

    private static let defaults = UserDefaults.standard

    private static func stored<T>(_ key: String, _ fallback: T) -> T {
        defaults.object(forKey: key) as? T ?? fallback
    }

    private func save(_ value: Any, _ key: String) {
        Settings.defaults.set(value, forKey: key)
    }

    @Published var enabled = Settings.stored("enabled", true) { didSet { save(enabled, "enabled") } }
    @Published var swapSides = Settings.stored("swapSides", false) { didSet { save(swapSides, "swapSides") } }
    @Published var edgeWidth = Settings.stored("edgeWidth", 0.15) { didSet { save(edgeWidth, "edgeWidth") } }
    @Published var sensitivity = Settings.stored("sensitivity", 1.0) { didSet { save(sensitivity, "sensitivity") } }
    @Published var bottomQuarterOnly = Settings.stored("bottomQuarterOnly", false) { didSet { save(bottomQuarterOnly, "bottomQuarterOnly") } }
    @Published var preciseSliding = Settings.stored("preciseSliding", false) { didSet { save(preciseSliding, "preciseSliding") } }
    @Published var fineWithModifiers = Settings.stored("fineWithModifiers", true) { didSet { save(fineWithModifiers, "fineWithModifiers") } }
    @Published var requireModifier = ModifierRequirement(rawValue: Settings.stored("requireModifier", "none")) ?? .none {
        didSet { save(requireModifier.rawValue, "requireModifier") }
    }
    @Published var mediaStrip = Settings.stored("mediaStrip", true) { didSet { save(mediaStrip, "mediaStrip") } }
    @Published var mediaReverse = Settings.stored("mediaReverse", false) { didSet { save(mediaReverse, "mediaReverse") } }
    @Published var tapToPlay = Settings.stored("tapToPlay", true) { didSet { save(tapToPlay, "tapToPlay") } }
    @Published var haptics = Settings.stored("haptics", true) { didSet { save(haptics, "haptics") } }
    @Published var freezeCursor = Settings.stored("freezeCursor", true) { didSet { save(freezeCursor, "freezeCursor") } }
    @Published var showHUD = Settings.stored("showHUD", true) { didSet { save(showHUD, "showHUD") } }
    @Published var requirePress = Settings.stored("requirePress", true) { didSet { save(requirePress, "requirePress") } }
    @Published var pressThreshold = Settings.stored("pressThreshold", 0.9) { didSet { save(pressThreshold, "pressThreshold") } }
    @Published var pressCalibrated = Settings.stored("pressCalibrated", false) { didSet { save(pressCalibrated, "pressCalibrated") } }
    @Published var requireHold = Settings.stored("requireHold", false) { didSet { save(requireHold, "requireHold") } }
    @Published var holdTime = Settings.stored("holdTime", 0.3) { didSet { save(holdTime, "holdTime") } }
    @Published var showInDock = Settings.stored("showInDock", false) { didSet { save(showInDock, "showInDock") } }
    @Published var showMenuBarIcon = Settings.stored("showMenuBarIcon", true) { didSet { save(showMenuBarIcon, "showMenuBarIcon") } }
    @Published var flipVertical = Settings.stored("flipVertical", false) { didSet { save(flipVertical, "flipVertical") } }

    /// What a double-tap on each corner does, indexed by `Corner.rawValue`.
    /// The old "Quick Mute" switch becomes the top-right corner's action.
    @Published var cornerActions: [GestureAction] = Corner.allCases.map { corner in
        GestureAction.decode(Settings.stored("corner.\(corner.rawValue)", "")) ??
            (corner == .topRight && Settings.stored("quickMute", true) ? GestureAction(kind: .mute) : .none)
    } {
        didSet {
            for (index, action) in cornerActions.enumerated() { save(action.encoded, "corner.\(index)") }
        }
    }

    @Published var knocksEnabled = Settings.stored("knocksEnabled", false) { didSet { save(knocksEnabled, "knocksEnabled") } }
    /// Jolt in g a knock has to reach. Lower is more sensitive.
    @Published var knockThreshold = Settings.stored("knockThreshold", 0.05) { didSet { save(knockThreshold, "knockThreshold") } }
    @Published var doubleKnock = GestureAction.decode(Settings.stored("doubleKnock", "")) ?? GestureAction(kind: .playPause) {
        didSet { save(doubleKnock.encoded, "doubleKnock") }
    }
    @Published var tripleKnock = GestureAction.decode(Settings.stored("tripleKnock", "")) ?? GestureAction(kind: .missionControl) {
        didSet { save(tripleKnock.encoded, "tripleKnock") }
    }
    @Published var middleClick = Settings.stored("middleClick", false) { didSet { save(middleClick, "middleClick") } }
    @Published var cleanSeconds = Settings.stored("cleanSeconds", 30) { didSet { save(cleanSeconds, "cleanSeconds") } }

    func action(for corner: Corner) -> GestureAction { cornerActions[corner.rawValue] }

    var leftAction: EdgeAction { swapSides ? .volume : .brightness }
    var rightAction: EdgeAction { swapSides ? .brightness : .volume }
}
