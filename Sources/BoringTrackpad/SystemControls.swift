import AppKit
import ApplicationServices
import CoreAudio
import CoreGraphics
import Darwin
import ServiceManagement

// MARK: - Volume

/// System output volume through CoreAudio. Devices differ, so every read and
/// write tries the virtual main volume first, then the per-channel scalars.
enum Audio {
    /// `kAudioHardwareServiceDeviceProperty_VirtualMainVolume` ('vmvc').
    private static let virtualMainVolume: AudioObjectPropertySelector = 0x766D_7663

    private static var device: AudioDeviceID {
        var id = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &id)
        return id
    }

    private static func address(_ selector: AudioObjectPropertySelector, _ element: UInt32 = kAudioObjectPropertyElementMain) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeOutput, mElement: element)
    }

    private static func read<T>(_ device: AudioDeviceID, _ addr: AudioObjectPropertyAddress, _ initial: T) -> T? {
        var addr = addr
        guard AudioObjectHasProperty(device, &addr) else { return nil }
        var value = initial
        var size = UInt32(MemoryLayout<T>.size)
        return AudioObjectGetPropertyData(device, &addr, 0, nil, &size, &value) == noErr ? value : nil
    }

    @discardableResult
    private static func write<T>(_ device: AudioDeviceID, _ addr: AudioObjectPropertyAddress, _ value: T) -> Bool {
        var addr = addr
        var settable: DarwinBoolean = false
        guard AudioObjectHasProperty(device, &addr),
              AudioObjectIsPropertySettable(device, &addr, &settable) == noErr, settable.boolValue
        else { return false }
        var value = value
        return AudioObjectSetPropertyData(device, &addr, 0, nil, UInt32(MemoryLayout<T>.size), &value) == noErr
    }

    static var level: Double {
        let dev = device
        if let value = read(dev, address(virtualMainVolume), Float32(0)) { return Double(value) }
        if let value = read(dev, address(kAudioDevicePropertyVolumeScalar), Float32(0)) { return Double(value) }
        let channels = [1, 2].compactMap { read(dev, address(kAudioDevicePropertyVolumeScalar, $0), Float32(0)) }
        return channels.isEmpty ? 0.5 : Double(channels.reduce(0, +)) / Double(channels.count)
    }

    static func setLevel(_ level: Double) {
        let dev = device
        let value = Float32(min(max(level, 0), 1))
        if !write(dev, address(virtualMainVolume), value),
           !write(dev, address(kAudioDevicePropertyVolumeScalar), value) {
            for channel: UInt32 in [1, 2] {
                write(dev, address(kAudioDevicePropertyVolumeScalar, channel), value)
            }
        }
        // Turning the volume up from silence should be audible.
        if value > 0, isMuted { isMuted = false }
    }

    static var isMuted: Bool {
        get { (read(device, address(kAudioDevicePropertyMute), UInt32(0)) ?? 0) != 0 }
        set {
            if !write(device, address(kAudioDevicePropertyMute), UInt32(newValue ? 1 : 0)) {
                MediaKeys.send(.mute)
            }
        }
    }
}

// MARK: - Brightness

/// Built-in display brightness via the private DisplayServices framework,
/// falling back to brightness key presses where it is unavailable.
final class Brightness {
    static let shared = Brightness()

    private typealias GetFn = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32
    private typealias SetFn = @convention(c) (CGDirectDisplayID, Float) -> Int32
    private var getter: GetFn?
    private var setter: SetFn?
    private var lastKnown = 0.5

    private init() {
        if let handle = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_NOW) {
            getter = dlsym(handle, "DisplayServicesGetBrightness").map { unsafeBitCast($0, to: GetFn.self) }
            setter = dlsym(handle, "DisplayServicesSetBrightness").map { unsafeBitCast($0, to: SetFn.self) }
        }
    }

    private var display: CGDirectDisplayID {
        var count = UInt32(0)
        CGGetActiveDisplayList(0, nil, &count)
        var displays = [CGDirectDisplayID](repeating: 0, count: Int(count))
        CGGetActiveDisplayList(count, &displays, &count)
        return displays.first { CGDisplayIsBuiltin($0) != 0 } ?? CGMainDisplayID()
    }

    var level: Double {
        var value = Float(0)
        if let getter, getter(display, &value) == 0 {
            lastKnown = Double(min(max(value, 0), 1))
        }
        return lastKnown
    }

    func setLevel(_ level: Double) {
        let target = min(max(level, 0), 1)
        if let setter, setter(display, Float(target)) == 0 {
            lastKnown = target
            return
        }
        let steps = Int((abs(target - lastKnown) * 16).rounded())
        for _ in 0..<min(steps, 16) {
            MediaKeys.send(target > lastKnown ? .brightnessUp : .brightnessDown)
        }
        if steps > 0 { lastKnown = target }
    }
}

// MARK: - Media keys

/// Posts the same system-defined events the keyboard's media keys send.
enum MediaKeys {
    // NX_KEYTYPE_* from IOKit/hidsystem/ev_keymap.h.
    enum Key: Int {
        case soundUp = 0, soundDown = 1, brightnessUp = 2, brightnessDown = 3
        case mute = 7, play = 16, next = 17, previous = 18
    }

    static func send(_ key: Key) {
        post(key, down: true)
        post(key, down: false)
    }

    private static func post(_ key: Key, down: Bool) {
        let data1 = (key.rawValue << 16) | ((down ? 0xA : 0xB) << 8)
        let event = NSEvent.otherEvent(
            with: .systemDefined, location: .zero,
            modifierFlags: NSEvent.ModifierFlags(rawValue: down ? 0xA00 : 0xB00),
            timestamp: 0, windowNumber: 0, context: nil,
            subtype: 8, data1: data1, data2: -1
        )
        event?.cgEvent?.post(tap: .cghidEventTap)
    }
}

// MARK: - Haptics

enum Haptics {
    static func tick() {
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
    }

    static func thump() {
        NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now)
    }
}

// MARK: - Cursor freeze

/// Keeps the pointer still and hidden while a finger slides along an edge.
/// Warping (not disassociating) means a crash can never leave the mouse stuck.
final class CursorFreezer {
    private var anchor: CGPoint?

    func hold() {
        if anchor == nil {
            anchor = CGEvent(source: nil)?.location
            CGDisplayHideCursor(CGMainDisplayID())
        }
        if let anchor { CGWarpMouseCursorPosition(anchor) }
    }

    func release() {
        guard anchor != nil else { return }
        anchor = nil
        CGDisplayShowCursor(CGMainDisplayID())
    }
}

// MARK: - Permissions & login

enum Accessibility {
    static var isTrusted: Bool { AXIsProcessTrusted() }

    static func prompt() {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
    }
}

enum LoginItem {
    static var isEnabled: Bool { SMAppService.mainApp.status == .enabled }

    static func set(_ enabled: Bool) {
        do {
            if enabled { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            NSLog("BoringTrackpad: login item change failed: \(error)")
        }
    }
}
