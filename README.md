# BoringTrackpad

A Dock and menu bar app for macOS 13+ that turns the edges of your MacBook trackpad into sliders,
modelled on [SlideSense](https://github.com/shashvat1965/slidesense).

Slides only start after a **firm press** on the edge (you feel a tick), so a hand
brushing the trackpad while you type is ignored. Calibrate it once in Settings → Firm Press.
An optional "hold still first" rule can be added on top.

| Gesture | Does |
|---|---|
| Slide up/down on the **left edge** | Brightness |
| Slide up/down on the **right edge** | Volume |
| Double-tap a **corner** | Any action you pick (top-right mutes by default) |
| Swipe sideways on the **bottom edge** | Next / previous track |
| Double-tap the **bottom edge** | Play / pause |

Beyond the trackpad:

| Gesture | Does |
|---|---|
| **Knock twice** on the laptop body | Any action you pick (play/pause by default) |
| **Knock three times** | Any action you pick (Mission Control by default) |
| Tap with **three fingers** | Middle click (off by default) |

Corners and knocks can run media controls, Mission Control, App windows, Show desktop,
Spotlight, the screenshot tools, Lock screen, any keyboard shortcut you record, or any
Shortcuts automation by name. **Clean keyboard & trackpad** locks input for 15 to 120 seconds
so you can wipe them; hold esc for two seconds to stop early.

Knocks use the motion sensor in Apple silicon MacBooks, which any app can read without a
permission prompt. Knocks while you type, click or touch the trackpad are ignored, and so is a
single knock. Tune the sensitivity on the Knocks page with its live meter, or run `make knocks`.

Also included: haptic ticks, an on-screen display, cursor freeze while sliding, precise
64-step sliding (always on, or while holding ⇧⌥), an optional "require modifier" key,
swappable sides, a bottom-quarter-only mode, and Open at Login.

## Install

1. Download `BoringTrackpad.zip` from the
   [latest release](https://github.com/olscontentcreation-tech/BoringTrackpad/releases/latest) and unzip it.
2. Move `BoringTrackpad.app` to your Applications folder and open it.
3. The app isn't notarized by Apple, so macOS blocks the first launch. Go to
   **System Settings → Privacy & Security** and click **Open Anyway**.

It runs on Apple silicon and Intel Macs with a built-in multitouch trackpad.

## Build and run

Only the Command Line Tools are needed (it compiles with `swiftc` directly, Swift 5.8+).

```bash
git clone https://github.com/olscontentcreation-tech/BoringTrackpad.git
cd BoringTrackpad
make run        # build build/BoringTrackpad.app and launch it
make install    # copy it to /Applications and launch it
make touches    # print raw trackpad contacts for 30 s (debugging)
make knocks     # print motion-sensor jolts and detected knocks for 30 s
make test       # run the gesture detector tests (no hardware needed)
```

On first launch, grant **Accessibility** when asked. It's needed for media keys.
The app is ad-hoc signed, so macOS may ask for this again after you rebuild it.
Settings live in the menu bar icon → Settings….

## How it works

- `Trackpad.swift`: reads raw finger positions from the private `MultitouchSupport` framework.
- `SlideEngine.swift`: turns touch frames into slides, corner taps and media swipes.
- `SystemControls.swift`: volume (CoreAudio), brightness (private `DisplayServices`, with a key fallback),
  media keys, haptics, cursor freeze, Accessibility and login item.
- `LiveModel.swift`: live touch state and firm-press calibration for the Settings window.
- `HUD.swift`, `SettingsView.swift`, `TrackpadView.swift`, `AppController.swift`: UI and wiring.
- `Knocks.swift`: reads the accelerometer (`AppleSPUHIDDevice`, vendor usage page 0xFF00, usage 3)
  and finds double and triple knocks in it.
- `Actions.swift`: the actions corners and knocks can run, and the recorded-shortcut format.
- `MiddleClick.swift`: three-finger tap detection. `CleanMode.swift`: the input lock for cleaning.
- `scripts/make-icon.swift`: draws the app icon (delete `Resources/AppIcon.icns` to redraw).

## Limitations

- Trackpad input and brightness control use private macOS frameworks, so a macOS update can
  break them, and the app can't be distributed on the Mac App Store.
- Only the built-in trackpad is used when macOS identifies one.
- Knocks need a MacBook with Apple silicon. Intel Macs and desktop Macs have no motion sensor
  that apps can read, so the Knocks page says so and stays off.

## Contributing

Issues and pull requests are welcome. For gesture problems, include your Mac model, your macOS
version and the relevant output of `make touches` (or `make knocks` for knock problems).

## Credits and license

BoringTrackpad is modelled on [SlideSense](https://github.com/shashvat1965/slidesense), and parts of
its code are adapted from it. See [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).

Released under the [MIT License](LICENSE).
