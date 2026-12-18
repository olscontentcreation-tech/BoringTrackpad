import AppKit
import SwiftUI

private enum Page: String, CaseIterable, Identifiable {
    case overview, activation, edges, gestures, knocks, feel, general

    var id: String { rawValue }

    var title: String {
        switch self {
        case .overview: return "Overview"
        case .activation: return "Firm Press"
        case .edges: return "Edges"
        case .gestures: return "Gestures"
        case .knocks: return "Knocks"
        case .feel: return "Feel"
        case .general: return "General"
        }
    }

    var symbol: String {
        switch self {
        case .overview: return "rectangle.inset.filled"
        case .activation: return "hand.point.up.left.fill"
        case .edges: return "arrow.up.and.down"
        case .gestures: return "hand.tap.fill"
        case .knocks: return "laptopcomputer"
        case .feel: return "waveform"
        case .general: return "gearshape.fill"
        }
    }

    var color: Color {
        switch self {
        case .overview: return .indigo
        case .activation: return .green
        case .edges: return .orange
        case .gestures: return .purple
        case .knocks: return .teal
        case .feel: return .pink
        case .general: return .gray
        }
    }
}

/// View-local state. Stands in for `@State`, which is a macro in the macOS 27 SDK
/// and needs a compiler plugin that the Command Line Tools don't include.
private final class Local<Value>: ObservableObject {
    @Published var value: Value
    init(_ value: Value) { self.value = value }
}

struct SettingsView: View {
    @ObservedObject var settings: Settings
    @ObservedObject var live: LiveModel
    @StateObject private var page = Local<Page?>(.overview)

    var body: some View {
        NavigationSplitView {
            List(Page.allCases, selection: $page.value) { page in
                Label {
                    Text(page.title)
                } icon: {
                    IconTile(symbol: page.symbol, color: page.color)
                }
                .tag(page)
            }
            .navigationSplitViewColumnWidth(200)
        } detail: {
            Group {
                switch page.value ?? .overview {
                case .overview: OverviewPage(settings: settings, live: live, page: $page.value)
                case .activation: ActivationPage(settings: settings, live: live, calibration: live.calibration)
                case .edges: EdgesPage(settings: settings, live: live)
                case .gestures: GesturesPage(settings: settings)
                case .knocks: KnocksPage(settings: settings, live: live)
                case .feel: FeelPage(settings: settings)
                case .general: GeneralPage(settings: settings)
                }
            }
            .navigationTitle((page.value ?? .overview).title)
        }
        .frame(minWidth: 780, minHeight: 560)
    }
}

private struct IconTile: View {
    let symbol: String
    let color: Color
    var size: CGFloat = 22

    var body: some View {
        RoundedRectangle(cornerRadius: size * 0.27, style: .continuous)
            .fill(color.gradient)
            .frame(width: size, height: size)
            .overlay(
                Image(systemName: symbol)
                    .font(.system(size: size * 0.5, weight: .semibold))
                    .foregroundColor(.white)
            )
    }
}

// MARK: - Overview

private struct OverviewPage: View {
    @ObservedObject var settings: Settings
    @ObservedObject var live: LiveModel
    @Binding var page: Page?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                HStack(alignment: .center, spacing: 14) {
                    Image(nsImage: NSApp.applicationIconImage)
                        .resizable()
                        .frame(width: 64, height: 64)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("BoringTrackpad").font(.system(size: 28, weight: .bold, design: .rounded))
                        Text(statusLine)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Toggle("Enabled", isOn: $settings.enabled)
                        .toggleStyle(.switch)
                        .controlSize(.large)
                        .labelsHidden()
                }

                if settings.requirePress && !settings.pressCalibrated {
                    Banner(symbol: "hand.point.up.left.fill", color: .green,
                           title: "Calibrate your firm press",
                           message: "Takes five seconds and makes slides ignore light brushes from your palm.",
                           button: "Calibrate") { page = .activation }
                }
                if !Accessibility.isTrusted {
                    Banner(symbol: "lock.shield.fill", color: .orange,
                           title: "Accessibility access needed",
                           message: "Media keys and the brightness fallback need it.",
                           button: "Grant…") { Accessibility.prompt() }
                }

                TrackpadView(settings: settings, live: live)
                    .frame(maxWidth: .infinity)
                    .opacity(settings.enabled ? 1 : 0.4)

                TimelineView(.periodic(from: .now, by: 0.5)) { _ in
                    HStack(spacing: 14) {
                        LevelCard(title: "Brightness", symbol: "sun.max.fill", color: .orange,
                                  level: Brightness.shared.level)
                        LevelCard(title: "Volume", symbol: Audio.isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill",
                                  color: .blue, level: Audio.isMuted ? 0 : Audio.level)
                    }
                }

                VStack(alignment: .leading, spacing: 10) {
                    HowTo(symbol: "sun.max.fill", color: .orange,
                          text: settings.swapSides ? "Right edge: brightness" : "Left edge: brightness")
                    HowTo(symbol: "speaker.wave.2.fill", color: .blue,
                          text: settings.swapSides ? "Left edge: volume" : "Right edge: volume")
                    ForEach(Corner.allCases) { corner in
                        let action = settings.action(for: corner)
                        if action.isActive {
                            HowTo(symbol: action.kind.symbol, color: .pink,
                                  text: "Double-tap the \(corner.title.lowercased()) corner: \(action.caption)")
                        }
                    }
                    if settings.knocksEnabled {
                        HowTo(symbol: "laptopcomputer", color: .teal,
                              text: "Knock twice on the laptop: \(settings.doubleKnock.caption)")
                    }
                    HowTo(symbol: "forward.fill", color: .purple, text: "Swipe along the bottom edge to skip, double-tap to play/pause")
                }
            }
            .padding(28)
        }
    }

    private var statusLine: String {
        guard settings.enabled else { return "Paused" }
        switch live.phase {
        case .idle:
            if settings.requirePress { return "Press firmly on an edge, then slide" }
            if settings.requireHold { return "Hold a finger on an edge, then slide" }
            return "Slide along an edge"
        case .waiting: return settings.requirePress ? "Press a little harder…" : "Hold still…"
        case .armed: return "Ready — slide now"
        case .sliding(let action): return action == .volume ? "Adjusting volume" : "Adjusting brightness"
        }
    }
}

private struct LevelCard: View {
    let title: String
    let symbol: String
    let color: Color
    let level: Double

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Image(systemName: symbol).foregroundColor(color)
                Text(title).font(.headline)
                Spacer()
                Text("\(Int((level * 100).rounded()))%")
                    .font(.system(size: 20, weight: .semibold, design: .rounded).monospacedDigit())
            }
            ProgressView(value: level).tint(color)
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.primary.opacity(0.05)))
    }
}

private struct HowTo: View {
    let symbol: String
    let color: Color
    let text: String

    var body: some View {
        HStack(spacing: 10) {
            IconTile(symbol: symbol, color: color, size: 24)
            Text(text)
        }
    }
}

private struct Banner: View {
    let symbol: String
    let color: Color
    let title: String
    let message: String
    let button: String
    let action: () -> Void

    var body: some View {
        HStack(spacing: 14) {
            IconTile(symbol: symbol, color: color, size: 34)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline)
                Text(message).font(.callout).foregroundStyle(.secondary)
            }
            Spacer()
            Button(button, action: action).controlSize(.large)
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(color.opacity(0.1)))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(color.opacity(0.25)))
    }
}

// MARK: - Firm press

private struct ActivationPage: View {
    @ObservedObject var settings: Settings
    @ObservedObject var live: LiveModel
    @ObservedObject var calibration: Calibration

    var body: some View {
        Form {
            Section {
                Toggle("Require a firm press to start", isOn: $settings.requirePress)
                Text("Press down on an edge until you feel a tick, then slide. A hand brushing the pad while you type is ignored.")
                    .font(.callout).foregroundStyle(.secondary)
            }

            Section("Firmness") {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("Press anywhere on the trackpad to test")
                        Spacer()
                        Text(live.pressure >= settings.pressThreshold ? "Firm ✓" : "Light")
                            .foregroundColor(live.pressure >= settings.pressThreshold ? .green : .secondary)
                            .font(.callout.weight(.semibold))
                    }
                    PressureMeter(pressure: live.pressure, threshold: settings.pressThreshold)
                }
                .padding(.vertical, 4)

                LabeledContent("Threshold") {
                    Slider(value: $settings.pressThreshold, in: 0.1...max(3, settings.pressThreshold * 1.5))
                }
                calibrationRow
            }
            .disabled(!settings.requirePress)

            Section("Hold") {
                Toggle("Also hold still before sliding", isOn: $settings.requireHold)
                LabeledContent("Hold time") {
                    HStack {
                        Slider(value: $settings.holdTime, in: 0.15...0.8)
                        Text("\(Int(settings.holdTime * 1000)) ms")
                            .monospacedDigit().foregroundStyle(.secondary).frame(width: 60, alignment: .trailing)
                    }
                }
                .disabled(!settings.requireHold)
            }
        }
        .formStyle(.grouped)
        .onDisappear { calibration.cancel() }
    }

    @ViewBuilder
    private var calibrationRow: some View {
        switch calibration.step {
        case .idle, .done, .failed:
            HStack {
                if calibration.step == .done {
                    Label("Calibrated", systemImage: "checkmark.circle.fill").foregroundColor(.green)
                } else if calibration.step == .failed {
                    Label("Couldn't tell light from firm — press harder", systemImage: "exclamationmark.triangle.fill")
                        .foregroundColor(.orange)
                } else {
                    Text(settings.pressCalibrated ? "Calibrated for your fingers" : "Not calibrated yet")
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button(settings.pressCalibrated ? "Recalibrate…" : "Calibrate…") { calibration.start() }
                    .buttonStyle(.borderedProminent)
            }
        case .light, .firm:
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(calibration.step == .light ? "Step 1 of 2" : "Step 2 of 2")
                        .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    Spacer()
                    Button("Cancel") { calibration.cancel() }
                }
                Text(calibration.step == .light
                     ? "Rest one finger lightly on the trackpad and keep it there."
                     : "Lift, then press down firmly and hold — not quite hard enough to click.")
                    .font(.headline)
                ProgressView(value: calibration.progress).tint(.green)
            }
            .padding(.vertical, 4)
        }
    }
}

// MARK: - Edges

private struct EdgesPage: View {
    @ObservedObject var settings: Settings
    @ObservedObject var live: LiveModel

    var body: some View {
        Form {
            Section {
                TrackpadView(settings: settings, live: live, showsFingers: false)
                    .frame(maxHeight: 200)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
                Toggle("Brightness on the right, volume on the left", isOn: $settings.swapSides)
                LabeledContent("Edge width") {
                    Slider(value: $settings.edgeWidth, in: 0.08...0.3)
                }
                LabeledContent("Speed") {
                    Slider(value: $settings.sensitivity, in: 0.5...2.5) {
                        EmptyView()
                    } minimumValueLabel: {
                        Image(systemName: "tortoise.fill").foregroundStyle(.secondary)
                    } maximumValueLabel: {
                        Image(systemName: "hare.fill").foregroundStyle(.secondary)
                    }
                }
                Toggle("Only use the bottom quarter of the edges", isOn: $settings.bottomQuarterOnly)
            }
            Section("Precision") {
                Toggle("Always slide in fine steps (64 instead of 16)", isOn: $settings.preciseSliding)
                Toggle("Fine steps while holding ⇧⌥", isOn: $settings.fineWithModifiers)
                    .disabled(settings.preciseSliding)
                Picker("Only work while holding", selection: $settings.requireModifier) {
                    ForEach(ModifierRequirement.allCases) { Text($0.title).tag($0) }
                }
            }
        }
        .formStyle(.grouped)
    }
}

// MARK: - Gestures

private struct GesturesPage: View {
    @ObservedObject var settings: Settings

    var body: some View {
        Form {
            Section {
                ForEach(Corner.allCases) { corner in
                    ActionPicker(title: corner.title, action: $settings.cornerActions[corner.rawValue])
                }
            } header: {
                Text("Corners")
            } footer: {
                Text("Double-tap a corner to run its action. Corners set to Nothing act like the edges around them.")
            }
            Section {
                Toggle("Tap with three fingers to middle-click", isOn: $settings.middleClick)
            } header: {
                Text("Middle click")
            } footer: {
                Text("Opens links in a new tab, closes tabs and pastes in Terminal. If macOS also looks words up on a three-finger tap, turn that off in Trackpad settings.")
            }
            Section("Media strip (bottom edge)") {
                Toggle("Swipe sideways to skip tracks", isOn: $settings.mediaStrip)
                Toggle("Reverse swipe direction", isOn: $settings.mediaReverse)
                    .disabled(!settings.mediaStrip)
                Toggle("Double-tap to play / pause", isOn: $settings.tapToPlay)
                    .disabled(!settings.mediaStrip)
            }
        }
        .formStyle(.grouped)
    }
}

// MARK: - Knocks

private struct KnocksPage: View {
    @ObservedObject var settings: Settings
    @ObservedObject var live: LiveModel
    @StateObject private var jolt = Local(0.0)

    private let available = MotionSensor.isAvailable

    var body: some View {
        Form {
            Section {
                Toggle("Knock on the laptop to run actions", isOn: $settings.knocksEnabled)
                    .disabled(!available)
                Text(available
                     ? "Knock twice or three times on the palm rest or the case, like knocking on a door. The motion sensor inside the MacBook feels it. Knocks while you type, click or touch the trackpad are ignored."
                     : "This Mac has no motion sensor. Knocks need an Apple silicon MacBook.")
                    .font(.callout).foregroundStyle(.secondary)
            }

            Section("Actions") {
                ActionPicker(title: "Double knock", action: $settings.doubleKnock)
                ActionPicker(title: "Triple knock", action: $settings.tripleKnock)
            }
            .disabled(!settings.knocksEnabled)

            Section {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("Knock to test")
                        Spacer()
                        if let last = live.lastKnock, Date().timeIntervalSince(last.at) < 3 {
                            Label(last.count == 2 ? "Double knock" : "Triple knock", systemImage: "checkmark.circle.fill")
                                .foregroundColor(.green).font(.callout.weight(.semibold))
                        }
                    }
                    TimelineView(.periodic(from: .now, by: 1.0 / 20)) { context in
                        PressureMeter(pressure: jolt.value, threshold: settings.knockThreshold)
                            .onChange(of: context.date) { _ in
                                let strongest = (NSApp.delegate as? AppController)?.takeStrongestJolt() ?? 0
                                jolt.value = max(strongest, jolt.value * 0.8)
                            }
                    }
                }
                .padding(.vertical, 4)
                LabeledContent("Sensitivity") {
                    // Higher sensitivity is a lower threshold, on a log scale.
                    Slider(value: Binding(
                        get: { -log10(settings.knockThreshold) },
                        set: { settings.knockThreshold = pow(10, -$0) }
                    ), in: 0.7...1.8) {
                        EmptyView()
                    } minimumValueLabel: {
                        Text("Firm").font(.caption).foregroundStyle(.secondary)
                    } maximumValueLabel: {
                        Text("Light").font(.caption).foregroundStyle(.secondary)
                    }
                }
                Text("The bar shows how hard the laptop is being jolted; the line is where a knock counts. If typing crosses the line, lower the sensitivity.")
                    .font(.callout).foregroundStyle(.secondary)
            } header: {
                Text("Sensitivity")
            }
            .disabled(!settings.knocksEnabled)
        }
        .formStyle(.grouped)
    }
}

// MARK: - Action picker

/// Picks what a corner or knock does, including a recorded key combination
/// or a Shortcuts automation by name.
private struct ActionPicker: View {
    let title: String
    @Binding var action: GestureAction
    @StateObject private var recorder = ShortcutRecorder()
    @StateObject private var shortcuts = ShortcutList.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Picker(title, selection: $action.kind) {
                ForEach(ActionKind.allCases) { kind in
                    Label(kind.title, systemImage: kind.symbol).tag(kind)
                }
            }
            switch action.kind {
            case .keyboardShortcut:
                HStack {
                    Text(recorder.isRecording ? "Press the keys…" : (action.combo?.label ?? "No shortcut yet"))
                        .font(.system(.body, design: .rounded).weight(.semibold))
                        .foregroundColor(recorder.isRecording ? .accentColor : .primary)
                    Spacer()
                    Button(recorder.isRecording ? "Cancel" : "Record…") {
                        if recorder.isRecording {
                            recorder.stop()
                        } else {
                            recorder.start { action.combo = $0 }
                        }
                    }
                }
            case .runShortcut:
                if shortcuts.names.isEmpty {
                    TextField("Shortcut name", text: $action.shortcutName)
                } else {
                    Picker("Shortcut", selection: $action.shortcutName) {
                        Text("Choose…").tag("")
                        ForEach(shortcuts.names, id: \.self) { Text($0).tag($0) }
                    }
                }
            default:
                EmptyView()
            }
        }
        .onAppear { if action.kind == .runShortcut { shortcuts.load() } }
        .onChange(of: action.kind) { if $0 == .runShortcut { shortcuts.load() } }
    }
}

/// Captures the next key press, with its modifiers, while this window is focused.
private final class ShortcutRecorder: ObservableObject {
    @Published private(set) var isRecording = false
    private var monitor: Any?

    func start(_ done: @escaping (KeyCombo) -> Void) {
        stop()
        isRecording = true
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            if event.keyCode == 53 && event.modifierFlags.intersection(KeyCombo.modifierMask).isEmpty {
                self?.stop()
            } else {
                done(KeyCombo(event: event))
                self?.stop()
            }
            return nil
        }
    }

    func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        isRecording = false
    }

    deinit { stop() }
}

/// Names of the user's Shortcuts, from `shortcuts list`.
private final class ShortcutList: ObservableObject {
    static let shared = ShortcutList()
    @Published private(set) var names: [String] = []
    private var loaded = false

    func load() {
        guard !loaded else { return }
        loaded = true
        DispatchQueue.global(qos: .userInitiated).async {
            let process = Process()
            let pipe = Pipe()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/shortcuts")
            process.arguments = ["list"]
            process.standardOutput = pipe
            process.standardError = FileHandle.nullDevice
            guard (try? process.run()) != nil else { return }
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            let names = String(decoding: data, as: UTF8.self)
                .split(separator: "\n").map(String.init).filter { !$0.isEmpty }.sorted()
            DispatchQueue.main.async { self.names = names }
        }
    }
}

// MARK: - Feel

private struct FeelPage: View {
    @ObservedObject var settings: Settings

    var body: some View {
        Form {
            Section {
                Toggle("Haptic ticks", isOn: $settings.haptics)
                Toggle("Freeze the cursor while sliding", isOn: $settings.freezeCursor)
                Toggle("Show on-screen display", isOn: $settings.showHUD)
            }
            Section("Trackpad") {
                Toggle("Flip vertical axis", isOn: $settings.flipVertical)
            }
        }
        .formStyle(.grouped)
    }
}

// MARK: - General

private struct GeneralPage: View {
    @ObservedObject var settings: Settings
    @StateObject private var openAtLogin = Local(LoginItem.isEnabled)
    @StateObject private var trusted = Local(Accessibility.isTrusted)

    var body: some View {
        Form {
            Section {
                Toggle("Enabled", isOn: $settings.enabled)
                Toggle("Open at login", isOn: $openAtLogin.value)
                    .onChange(of: openAtLogin.value) { LoginItem.set($0) }
            }
            Section {
                Picker("Lock for", selection: $settings.cleanSeconds) {
                    ForEach([15, 30, 60, 120], id: \.self) { Text("\($0) seconds").tag($0) }
                }
                Button("Start cleaning now") {
                    (NSApp.delegate as? AppController)?.startCleanMode()
                }
            } header: {
                Text("Clean keyboard & trackpad")
            } footer: {
                Text("Locks the keyboard, trackpad and media keys so you can wipe them. Hold esc for two seconds to stop early. Also available from the menu bar, or as a corner or knock action.")
            }
            Section("Show BoringTrackpad in") {
                // At least one of these stays on, or the app would be unreachable.
                Toggle("Dock, even when this window is closed", isOn: $settings.showInDock)
                    .disabled(!settings.showMenuBarIcon)
                Toggle("Menu bar", isOn: $settings.showMenuBarIcon)
                    .disabled(!settings.showInDock)
                Text("With Dock off, BoringTrackpad keeps running in the background. Its Dock icon only appears while this window is open.")
                    .font(.callout).foregroundStyle(.secondary)
            }
            Section("Permissions") {
                LabeledContent("Accessibility") {
                    if trusted.value {
                        Label("Granted", systemImage: "checkmark.circle.fill").foregroundColor(.green)
                    } else {
                        Button("Grant…") { Accessibility.prompt() }
                    }
                }
                LabeledContent("Trackpad") {
                    Text(TrackpadMonitor.isAvailable ? "Connected" : "Not found").foregroundStyle(.secondary)
                }
            }
            Section {
                LabeledContent("Version") { Text(appVersion).foregroundStyle(.secondary) }
                Button("Quit BoringTrackpad") { NSApp.terminate(nil) }
            }
        }
        .formStyle(.grouped)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            trusted.value = Accessibility.isTrusted
        }
    }

    private var appVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"
    }
}

// MARK: - Window

final class SettingsWindowController: NSObject, NSWindowDelegate {
    var onVisibilityChange: ((Bool) -> Void)?
    private var window: NSWindow?

    func show() {
        if window == nil {
            let host = NSHostingController(rootView: SettingsView(settings: .shared, live: .shared))
            let window = NSWindow(contentViewController: host)
            window.title = "BoringTrackpad"
            window.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
            window.titlebarAppearsTransparent = true
            window.toolbarStyle = .unified
            window.isReleasedWhenClosed = false
            window.setContentSize(NSSize(width: 860, height: 640))
            window.setFrameAutosaveName("BoringTrackpadSettings")
            window.delegate = self
            if !window.setFrameUsingName("BoringTrackpadSettings") { window.center() }
            self.window = window
        }
        LiveModel.shared.isObserved = true
        onVisibilityChange?(true)
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) {
        LiveModel.shared.isObserved = false
        LiveModel.shared.calibration.cancel()
        onVisibilityChange?(false)
    }
}
