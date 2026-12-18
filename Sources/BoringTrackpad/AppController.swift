import AppKit
import Combine

/// Wires the trackpad, gesture engine, system controls and UI together.
final class AppController: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let settings = Settings.shared
    private let monitor = TrackpadMonitor()
    private let engine = SlideEngine()
    private let hud = HUDController()
    private let cursor = CursorFreezer()
    private let settingsWindow = SettingsWindowController()
    private var statusItem: NSStatusItem!
    private var cancellables: Set<AnyCancellable> = []
    private var windowOpen = false

    private let live = LiveModel.shared

    func applicationDidFinishLaunching(_ notification: Notification) {
        setUpMainMenu()
        setUpStatusItem()
        setUpEngine()
        settingsWindow.onVisibilityChange = { [weak self] open in
            guard let self else { return }
            self.windowOpen = open
            self.applyPresence(dock: self.settings.showInDock, menuBar: self.settings.showMenuBarIcon)
        }

        monitor.flipVertical = settings.flipVertical
        monitor.onFrame = { [weak self] frame in
            DispatchQueue.main.async { self?.handle(frame) }
        }
        if !monitor.start() {
            NSLog("BoringTrackpad: no built-in multitouch trackpad found")
        }

        settings.$flipVertical.sink { [weak self] in self?.monitor.flipVertical = $0 }.store(in: &cancellables)
        settings.$showInDock.combineLatest(settings.$showMenuBarIcon)
            .sink { [weak self] dock, menuBar in self?.applyPresence(dock: dock, menuBar: menuBar) }
            .store(in: &cancellables)
        settings.$enabled.sink { [weak self] enabled in
            if !enabled { self?.engine.reset(); self?.cursor.release() }
            self?.updateIcon(enabled: enabled)
        }.store(in: &cancellables)

        // The device stream dies across sleep; reconnect on wake.
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { self?.monitor.start() }
        }

        if !launchedAsLoginItem { settingsWindow.show() }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        settingsWindow.show()
        return true
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    /// Login launches stay quiet; any other launch opens the window.
    private var launchedAsLoginItem: Bool {
        guard let event = NSAppleEventManager.shared().currentAppleEvent else { return false }
        return event.eventID == kAEOpenApplication
            && event.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue == keyAELaunchedAsLogInItem
    }

    /// Without "Show in Dock" the app runs in the background, borrowing a Dock
    /// icon only while its window is open (for ⌘-Tab and the app menu).
    private func applyPresence(dock: Bool, menuBar: Bool) {
        NSApp.setActivationPolicy(dock || windowOpen ? .regular : .accessory)
        // Never leave the app with no way back in.
        statusItem.isVisible = menuBar || !dock
    }

    func applicationWillTerminate(_ notification: Notification) {
        cursor.release()
        monitor.stop()
    }

    // MARK: - Gestures

    private func handle(_ frame: TouchFrame) {
        defer { live.update(frame, phase: engine.phase) }
        guard settings.enabled, !live.calibration.isRunning else {
            engine.reset()
            cursor.release()
            return
        }
        engine.process(frame)
        if engine.isSliding && settings.freezeCursor {
            cursor.hold()
        } else {
            cursor.release()
        }
    }

    private func setUpEngine() {
        engine.config = { [settings] in
            let modifiers = ModifierState.current
            var config = EngineConfig()
            config.leftAction = settings.leftAction
            config.rightAction = settings.rightAction
            config.edgeWidth = settings.edgeWidth
            config.bottomQuarterOnly = settings.bottomQuarterOnly
            config.sensitivity = settings.sensitivity
            config.fine = settings.preciseSliding
                || (settings.fineWithModifiers && modifiers.contains([.shift, .option]))
            config.modifierOK = settings.requireModifier.isSatisfied(by: modifiers)
            config.quickMute = settings.quickMute
            config.mediaStrip = settings.mediaStrip
            config.mediaReverse = settings.mediaReverse
            config.tapToPlay = settings.tapToPlay
            config.requirePress = settings.requirePress
            config.pressThreshold = settings.pressThreshold
            config.requireHold = settings.requireHold
            config.holdTime = settings.holdTime
            return config
        }
        engine.currentLevel = { action in
            action == .volume ? Audio.level : Brightness.shared.level
        }
        engine.onSlide = { [weak self] action, level in
            if action == .volume { Audio.setLevel(level) } else { Brightness.shared.setLevel(level) }
            if self?.settings.showHUD == true { self?.hud.show(action, level: level) }
        }
        engine.onArm = { [weak self] in
            if self?.settings.haptics == true { Haptics.thump() }
        }
        engine.onTick = { [weak self] _ in
            if self?.settings.haptics == true { Haptics.tick() }
        }
        engine.onCommand = { [weak self] command in
            self?.perform(command)
        }
    }

    private func perform(_ command: MediaCommand) {
        // Only media keys need Accessibility, so ask when one is actually used.
        if command != .mute && !Accessibility.isTrusted {
            Accessibility.prompt()
            return
        }
        if settings.haptics { Haptics.thump() }
        switch command {
        case .mute:
            Audio.isMuted.toggle()
            let muted = Audio.isMuted
            if settings.showHUD { hud.show(.volume, level: Audio.level, muted: muted) }
        case .playPause:
            MediaKeys.send(.play)
            if settings.showHUD { hud.show(symbol: "playpause.fill", caption: "Play / Pause") }
        case .next:
            MediaKeys.send(.next)
            if settings.showHUD { hud.show(symbol: "forward.fill", caption: "Next track") }
        case .previous:
            MediaKeys.send(.previous)
            if settings.showHUD { hud.show(symbol: "backward.fill", caption: "Previous track") }
        }
    }

    // MARK: - Menus

    private func setUpMainMenu() {
        let main = NSMenu()

        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "About BoringTrackpad",
                        action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Settings…", action: #selector(openSettings), keyEquivalent: ",").target = self
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Hide BoringTrackpad", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        appMenu.addItem(withTitle: "Quit BoringTrackpad", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        let appItem = NSMenuItem(title: "BoringTrackpad", action: nil, keyEquivalent: "")
        appItem.submenu = appMenu
        main.addItem(appItem)

        let windowMenu = NSMenu(title: "Window")
        windowMenu.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        windowMenu.addItem(withTitle: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        let windowItem = NSMenuItem(title: "Window", action: nil, keyEquivalent: "")
        windowItem.submenu = windowMenu
        main.addItem(windowItem)

        NSApp.mainMenu = main
        NSApp.windowsMenu = windowMenu
    }

    private func setUpStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu
        updateIcon(enabled: settings.enabled)
    }

    private func updateIcon(enabled: Bool) {
        let name = enabled ? "slider.vertical.3" : "slider.horizontal.below.rectangle"
        let image = NSImage(systemSymbolName: name, accessibilityDescription: "BoringTrackpad")
        image?.isTemplate = true
        statusItem?.button?.image = image
        statusItem?.button?.appearsDisabled = !enabled
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()

        let toggle = NSMenuItem(title: "Enabled", action: #selector(toggleEnabled), keyEquivalent: "")
        toggle.state = settings.enabled ? .on : .off
        menu.addItem(toggle)

        if !TrackpadMonitor.isAvailable {
            let item = NSMenuItem(title: "No multitouch trackpad found", action: nil, keyEquivalent: "")
            item.isEnabled = false
            menu.addItem(item)
        }
        if !Accessibility.isTrusted {
            menu.addItem(NSMenuItem(title: "Grant Accessibility…", action: #selector(grantAccess), keyEquivalent: ""))
        }

        menu.addItem(.separator())
        let login = NSMenuItem(title: "Open at Login", action: #selector(toggleLogin), keyEquivalent: "")
        login.state = LoginItem.isEnabled ? .on : .off
        menu.addItem(login)
        menu.addItem(NSMenuItem(title: "Settings…", action: #selector(openSettings), keyEquivalent: ","))
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Quit BoringTrackpad", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))

        for item in menu.items where item.action != #selector(NSApplication.terminate(_:)) {
            item.target = self
        }
    }

    @objc private func toggleEnabled() { settings.enabled.toggle() }
    @objc private func grantAccess() { Accessibility.prompt() }
    @objc private func toggleLogin() { LoginItem.set(!LoginItem.isEnabled) }
    @objc private func openSettings() { settingsWindow.show() }
}
