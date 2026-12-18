// Gesture detector tests, run with `make test`. They feed synthetic sensor
// and touch data, so they need no hardware and run in CI.
import Foundation
var failures = 0
func check(_ name: String, _ ok: Bool) { print(ok ? "PASS" : "FAIL", name); if !ok { failures += 1 } }

// Synthetic accelerometer: gravity on z plus noise, with decaying knock impulses.
func run(knocksAt: [Double], amp: Double = 0.2, busy: Bool = false, sustained: (Double, Double)? = nil, duration: Double = 2.0) -> [Int] {
    let d = KnockDetector(); d.threshold = 0.05; d.isBusy = { busy }
    var out: [Int] = []; d.onKnocks = { out.append($0) }
    let rate = 800.0
    var rng = SystemRandomNumberGenerator()
    for i in 0..<Int(duration * rate) {
        let t = Double(i) / rate
        var z = -0.985 + Double.random(in: -0.0005...0.0005, using: &rng)
        for k in knocksAt where t >= k && t < k + 0.04 {
            let dt = t - k; z += amp * exp(-dt / 0.006) * sin(2 * .pi * 300 * dt)
        }
        if let (s, e) = sustained, t >= s && t < e { z += 0.15 }
        d.feed(x: 0.01, y: 0.005, z: z, at: t)
    }
    return out
}
check("double knock fires 2", run(knocksAt: [0.5, 0.7]) == [2])
check("triple knock fires 3", run(knocksAt: [0.5, 0.7, 0.9]) == [3])
check("single knock ignored", run(knocksAt: [0.5]) == [])
check("four knocks ignored", run(knocksAt: [0.3, 0.5, 0.7, 0.9]) == [])
check("slow knocks ignored", run(knocksAt: [0.3, 1.0]) == [])
check("knocks while typing ignored", run(knocksAt: [0.5, 0.7], busy: true) == [])
check("weak jolts ignored", run(knocksAt: [0.5, 0.7], amp: 0.02) == [])
check("lifting the laptop ignored", run(knocksAt: [], sustained: (0.5, 0.8)) == [])
check("two doubles fire twice", run(knocksAt: [0.3, 0.5, 1.5, 1.7], duration: 2.6) == [2, 2])

// Three-finger tap.
func frames(_ seq: [(Double, [(Int32, Double, Double)])]) -> Int {
    let t = ThreeFingerTap(); var n = 0; t.onTap = { n += 1 }
    for (time, cs) in seq { t.process(TouchFrame(timestamp: time, contacts: cs.map { TouchContact(id: $0.0, x: $0.1, y: $0.2, pressure: 0.5) })) }
    return n
}
let three = [(Int32(1), 0.4, 0.5), (2, 0.5, 0.5), (3, 0.6, 0.5)]
check("3-finger tap clicks", frames([(0, three), (0.1, three), (0.15, [])]) == 1)
check("3-finger swipe no click", frames([(0, three), (0.1, three.map { ($0.0, $0.1 + 0.1, $0.2) }), (0.15, [])]) == 0)
check("3-finger hold no click", frames([(0, three), (0.5, three), (0.6, [])]) == 0)
check("4-finger tap no click", frames([(0, three + [(4, 0.7, 0.5)]), (0.1, [])]) == 0)
check("2-finger tap no click", frames([(0, Array(three.prefix(2))), (0.1, [])]) == 0)

print(failures == 0 ? "All tests passed." : "\(failures) test(s) failed.")
exit(failures == 0 ? 0 : 1)
