import Foundation

/// Spots a quick three-finger tap: exactly three fingers land, barely move and
/// all lift within a moment. Swipes, drags and four-finger gestures don't count.
final class ThreeFingerTap {
    var onTap: (() -> Void)?

    static let maxDuration: TimeInterval = 0.3
    static let maxTravel = 0.03

    private var start: TimeInterval?
    private var origins: [Int32: (Double, Double)] = [:]
    private var most = 0
    private var moved = false

    func process(_ frame: TouchFrame) {
        let contacts = frame.contacts

        guard let start else {
            if !contacts.isEmpty {
                self.start = frame.timestamp
                most = contacts.count
                moved = false
                origins = Dictionary(contacts.map { ($0.id, ($0.x, $0.y)) }, uniquingKeysWith: { a, _ in a })
            }
            return
        }

        if contacts.isEmpty {
            let quick = frame.timestamp - start <= Self.maxDuration
            if quick && most == 3 && !moved { onTap?() }
            self.start = nil
            origins = [:]
            return
        }

        most = max(most, contacts.count)
        for contact in contacts {
            if let origin = origins[contact.id] {
                if hypot(contact.x - origin.0, contact.y - origin.1) > Self.maxTravel { moved = true }
            } else {
                origins[contact.id] = (contact.x, contact.y)
            }
        }
    }
}
