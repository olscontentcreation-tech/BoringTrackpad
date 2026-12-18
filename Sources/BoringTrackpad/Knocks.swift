import CoreGraphics
import Foundation
import IOKit
import IOKit.hid

// MARK: - Motion sensor

/// Streams the accelerometer built into Apple silicon MacBooks.
///
/// It shows up as an `AppleSPUHIDDevice` on vendor usage page 0xFF00, usage 3.
/// Each 22-byte report holds little-endian Int32 x, y, z at byte 6, in 1/65536 g,
/// about 800 times a second. Reading it needs no permission. The access path
/// follows olvvier/apple-silicon-accelerometer and ds-kimi/keytremor (both MIT).
final class MotionSensor {
    /// Called on the sensor's own queue with x, y, z in g and a timestamp in seconds.
    var onSample: ((Double, Double, Double, TimeInterval) -> Void)?

    private static let usagePage = 0xFF00
    private static let accelerometerUsage = 3
    private static let reportLength = 22
    private static let driverProperties: [(String, Int)] = [
        ("SensorPropertyReportingState", 1),
        ("SensorPropertyPowerState", 1),
        ("ReportInterval", 1000),
    ]

    private let queue = DispatchQueue(label: "BoringTrackpad.motion", qos: .userInteractive)
    private let buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: 4096)
    private var device: IOHIDDevice?
    private var restore: [(String, Any)] = []

    static var isAvailable: Bool {
        guard let service = findService("AppleSPUHIDDevice") else { return false }
        IOObjectRelease(service)
        return true
    }

    deinit {
        stop()
        buffer.deallocate()
    }

    @discardableResult
    func start() -> Bool {
        if device != nil { return true }
        guard let service = Self.findService("AppleSPUHIDDevice") else { return false }
        defer { IOObjectRelease(service) }
        guard let device = IOHIDDeviceCreate(kCFAllocatorDefault, service),
              IOHIDDeviceOpen(device, IOOptionBits(kIOHIDOptionsTypeNone)) == kIOReturnSuccess
        else { return false }

        wakeDriver()
        IOHIDDeviceSetDispatchQueue(device, queue)
        IOHIDDeviceSetCancelHandler(device) {
            IOHIDDeviceClose(device, IOOptionBits(kIOHIDOptionsTypeNone))
        }
        IOHIDDeviceRegisterInputReportCallback(device, buffer, 4096, { context, status, _, _, _, bytes, length in
            guard status == kIOReturnSuccess, length == MotionSensor.reportLength, let context else { return }
            let sensor = Unmanaged<MotionSensor>.fromOpaque(context).takeUnretainedValue()
            func axis(_ offset: Int) -> Double {
                Double(UnsafeRawPointer(bytes).loadUnaligned(fromByteOffset: offset, as: Int32.self)) / 65536
            }
            sensor.onSample?(axis(6), axis(10), axis(14), ProcessInfo.processInfo.systemUptime)
        }, Unmanaged.passUnretained(self).toOpaque())
        IOHIDDeviceActivate(device)
        self.device = device
        return true
    }

    func stop() {
        guard let device else { return }
        self.device = nil
        IOHIDDeviceCancel(device)
        restoreDriver()
    }

    // MARK: Driver

    /// The sensor only reports once its driver is switched on. Remember what
    /// was there so stopping puts it back the way we found it.
    private func wakeDriver() {
        guard let driver = Self.findService("AppleSPUHIDDriver") else { return }
        defer { IOObjectRelease(driver) }
        restore = []
        for (key, value) in Self.driverProperties {
            if let old = IORegistryEntryCreateCFProperty(driver, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() {
                restore.append((key, old))
            }
            IORegistryEntrySetCFProperty(driver, key as CFString, NSNumber(value: value))
        }
    }

    private func restoreDriver() {
        guard !restore.isEmpty, let driver = Self.findService("AppleSPUHIDDriver") else { return }
        defer { IOObjectRelease(driver) }
        for (key, value) in restore.reversed() {
            IORegistryEntrySetCFProperty(driver, key as CFString, value as CFTypeRef)
        }
        restore = []
    }

    private static func findService(_ className: String) -> io_service_t? {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching(className), &iterator) == KERN_SUCCESS
        else { return nil }
        defer { IOObjectRelease(iterator) }
        while case let service = IOIteratorNext(iterator), service != 0 {
            func value(_ key: String) -> Int? {
                (IORegistryEntryCreateCFProperty(service, key as CFString, kCFAllocatorDefault, 0)?
                    .takeRetainedValue() as? NSNumber)?.intValue
            }
            if value("PrimaryUsagePage") == usagePage && value("PrimaryUsage") == accelerometerUsage {
                return service
            }
            IOObjectRelease(service)
        }
        return nil
    }
}

// MARK: - Knock detection

/// Finds deliberate knocks on the laptop body in the accelerometer stream.
///
/// Gravity is removed with a slow low-pass filter, leaving the jolt. A jolt
/// above the threshold is one knock; ringing right after it is ignored. Two
/// or three knocks in a quick rhythm make a gesture. Anything that looks like
/// typing, clicking, touching the trackpad or picking the laptop up spoils the
/// sequence, and a single knock never does anything.
final class KnockDetector {
    /// Jolt (in g) a knock has to reach.
    var threshold = 0.05
    /// Returns true while the user is typing, clicking or touching the trackpad.
    var isBusy: () -> Bool = { false }
    /// Called with 2 or 3 when a double or triple knock finishes.
    var onKnocks: ((Int) -> Void)?

    /// Ringing after a knock lasts a few tens of milliseconds.
    static let refractory: TimeInterval = 0.08
    /// The longest pause between knocks that still counts as one gesture.
    static let maxGap: TimeInterval = 0.45
    /// A jolt that lasts longer than this is the laptop moving, not a knock.
    static let maxJoltLength: TimeInterval = 0.06

    private var gravity: SIMD3<Double>?
    private var count = 0
    private var lastKnock: TimeInterval = -10
    private var spoiled = false
    private var joltStart: TimeInterval?
    private let lock = NSLock()
    private var strongest = 0.0

    /// The strongest jolt since the last call, for the live meter in Settings.
    func takeStrongestJolt() -> Double {
        lock.lock()
        defer { lock.unlock() }
        let value = strongest
        strongest = 0
        return value
    }

    func reset() {
        count = 0
        spoiled = false
        joltStart = nil
        lastKnock = -10
    }

    func feed(x: Double, y: Double, z: Double, at time: TimeInterval) {
        let sample = SIMD3(x, y, z)
        guard let previous = gravity else {
            gravity = sample
            return
        }
        let gravity = previous + (sample - previous) * 0.01
        self.gravity = gravity
        let delta = sample - gravity
        let jolt = (delta * delta).sum().squareRoot()

        lock.lock()
        strongest = max(strongest, jolt)
        lock.unlock()

        // A long jolt is the laptop being moved or bumped, not a knock.
        if jolt > threshold * 0.6 {
            if joltStart == nil { joltStart = time }
            if let start = joltStart, time - start > Self.maxJoltLength { spoiled = true }
        } else {
            joltStart = nil
        }

        if jolt > threshold && time - lastKnock > Self.refractory {
            if isBusy() { spoiled = true }
            count += 1
            lastKnock = time
        }

        if count > 0 && time - lastKnock > Self.maxGap {
            let knocks = count
            let ok = !spoiled
            count = 0
            spoiled = false
            if ok && (2...3).contains(knocks) { onKnocks?(knocks) }
        }
    }
}

/// Reads recent keyboard, mouse and trackpad activity without an event tap.
enum RecentInput {
    private static let types: [CGEventType] = [.keyDown, .flagsChanged, .leftMouseDown, .rightMouseDown, .otherMouseDown, .scrollWheel]

    static func secondsSinceActivity() -> TimeInterval {
        types.map { CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: $0) }.min() ?? .infinity
    }
}
