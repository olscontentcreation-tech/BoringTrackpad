import CoreFoundation
import CoreGraphics
import Darwin
import Foundation

/// One finger on the trackpad. Coordinates are normalised to 0…1,
/// `x` grows to the right and `y` grows towards the screen.
struct TouchContact {
    var id: Int32
    var x: Double
    var y: Double
    /// Contact strength. Grows as the fingertip flattens under a firmer press.
    var pressure: Double
}

struct TouchFrame {
    var timestamp: TimeInterval
    var contacts: [TouchContact]
}

// MARK: - Private MultitouchSupport.framework

/// Memory layout of the framework's touch record (96 bytes on 64-bit).
private struct MTTouch {
    var frame: Int32
    var timestamp: Double
    var identifier: Int32
    var state: Int32
    var fingerID: Int32
    var handID: Int32
    var normalized: MTVector
    var size: Float
    var unknown3: Int32
    var angle: Float
    var majorAxis: Float
    var minorAxis: Float
    var absolute: MTVector
    var unknown5a: Int32
    var unknown5b: Int32
    var density: Float

    /// States 3 and 4 mean "finger is on the glass".
    var isTouching: Bool { state == 3 || state == 4 }
}

private struct MTPoint { var x: Float; var y: Float }
private struct MTVector { var position: MTPoint; var velocity: MTPoint }

private typealias MTDeviceRef = UnsafeMutableRawPointer
private typealias MTFrameCallback = @convention(c) (MTDeviceRef?, UnsafeMutableRawPointer?, Int32, Double, Int32) -> Int32

private final class MultitouchLibrary {
    static let shared = MultitouchLibrary()

    typealias CreateListFn = @convention(c) () -> Unmanaged<CFArray>?
    typealias CreateDefaultFn = @convention(c) () -> MTDeviceRef?
    typealias RegisterFn = @convention(c) (MTDeviceRef, MTFrameCallback) -> Void
    typealias StartFn = @convention(c) (MTDeviceRef, Int32) -> Void
    typealias StopFn = @convention(c) (MTDeviceRef) -> Void
    typealias BuiltInFn = @convention(c) (MTDeviceRef) -> Bool

    let createList: CreateListFn?
    let createDefault: CreateDefaultFn?
    let register: RegisterFn
    let unregister: RegisterFn?
    let start: StartFn
    let stop: StopFn?
    let isBuiltIn: BuiltInFn?

    private init?() {
        let path = "/System/Library/PrivateFrameworks/MultitouchSupport.framework/MultitouchSupport"
        guard
            let handle = dlopen(path, RTLD_NOW),
            let register = dlsym(handle, "MTRegisterContactFrameCallback"),
            let start = dlsym(handle, "MTDeviceStart")
        else { return nil }

        func load<T>(_ name: String, as type: T.Type) -> T? {
            dlsym(handle, name).map { unsafeBitCast($0, to: type) }
        }

        self.register = unsafeBitCast(register, to: RegisterFn.self)
        self.start = unsafeBitCast(start, to: StartFn.self)
        createList = load("MTDeviceCreateList", as: CreateListFn.self)
        createDefault = load("MTDeviceCreateDefault", as: CreateDefaultFn.self)
        unregister = load("MTUnregisterContactFrameCallback", as: RegisterFn.self)
        stop = load("MTDeviceStop", as: StopFn.self)
        isBuiltIn = load("MTDeviceIsBuiltIn", as: BuiltInFn.self)

        if createList == nil && createDefault == nil { return nil }
    }
}

/// The C callback carries no user data, so one global handler receives frames.
private var frameHandler: ((UnsafeMutablePointer<MTTouch>, Int, Double) -> Void)?

private let frameCallback: MTFrameCallback = { _, touches, count, timestamp, _ in
    guard let touches, count > 0, let handler = frameHandler else { return 0 }
    handler(touches.assumingMemoryBound(to: MTTouch.self), Int(count), timestamp)
    return 0
}

// MARK: - Monitor

/// Streams finger positions off the built-in trackpad.
final class TrackpadMonitor {
    /// Delivered on the framework's touch thread.
    var onFrame: ((TouchFrame) -> Void)?
    var flipVertical = false

    static var isAvailable: Bool { MultitouchLibrary.shared != nil }

    private var devices: [MTDeviceRef] = []
    private var deviceList: CFArray?

    @discardableResult
    func start() -> Bool {
        guard let lib = MultitouchLibrary.shared else { return false }
        stop()

        frameHandler = { [weak self] records, count, timestamp in
            self?.handle(records, count: count, timestamp: timestamp)
        }

        // Unretained on purpose: a small leak beats an over-release crash.
        if let list = lib.createList?()?.takeUnretainedValue() {
            deviceList = list
            for index in 0..<CFArrayGetCount(list) {
                guard let raw = CFArrayGetValueAtIndex(list, index) else { continue }
                let device = UnsafeMutableRawPointer(mutating: raw)
                if let isBuiltIn = lib.isBuiltIn, !isBuiltIn(device) { continue }
                devices.append(device)
            }
        }
        if devices.isEmpty, let device = lib.createDefault?() {
            devices.append(device)
        }

        for device in devices {
            lib.register(device, frameCallback)
            lib.start(device, 0)
        }
        return !devices.isEmpty
    }

    func stop() {
        if let lib = MultitouchLibrary.shared {
            for device in devices {
                lib.unregister?(device, frameCallback)
                lib.stop?(device)
            }
        }
        devices = []
        deviceList = nil
        frameHandler = nil
    }

    private func handle(_ records: UnsafeMutablePointer<MTTouch>, count: Int, timestamp: Double) {
        var contacts: [TouchContact] = []
        for index in 0..<count where records[index].isTouching {
            let record = records[index]
            var y = Double(record.normalized.position.y)
            if flipVertical { y = 1 - y }
            contacts.append(TouchContact(
                id: record.identifier,
                x: Double(record.normalized.position.x),
                y: y,
                pressure: Double(record.size)
            ))
        }
        onFrame?(TouchFrame(timestamp: timestamp, contacts: contacts))
    }
}

/// Keyboard modifiers, read without an event tap.
struct ModifierState: OptionSet {
    let rawValue: UInt

    static let shift = ModifierState(rawValue: 1 << 0)
    static let control = ModifierState(rawValue: 1 << 1)
    static let option = ModifierState(rawValue: 1 << 2)
    static let fn = ModifierState(rawValue: 1 << 3)

    static var current: ModifierState {
        let flags = CGEventSource.flagsState(.combinedSessionState)
        var state: ModifierState = []
        if flags.contains(.maskShift) { state.insert(.shift) }
        if flags.contains(.maskControl) { state.insert(.control) }
        if flags.contains(.maskAlternate) { state.insert(.option) }
        if flags.contains(.maskSecondaryFn) { state.insert(.fn) }
        return state
    }
}
