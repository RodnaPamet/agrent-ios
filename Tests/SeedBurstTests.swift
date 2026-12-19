import XCTest
@testable import Agrent

/// The seed burst (owner, 2026-12-19): five quick presses on one bottom-bar
/// button; one crop per burst, at random, never twice in a row; bubbling,
/// a burst, seeds that fall and fade; only when «Функции» has it on.
@MainActor
final class SeedBurstTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_000_000)

    func testFiveQuickPressesOnOneButtonSetItOff() {
        var trigger = SeedBurstTrigger()
        for i in 0..<4 { XCTAssertFalse(trigger.press(.start, at: t0.addingTimeInterval(Double(i) * 0.2))) }
        XCTAssertTrue(trigger.press(.start, at: t0.addingTimeInterval(0.8)))
        // And the count starts again.
        XCTAssertFalse(trigger.press(.start, at: t0.addingTimeInterval(0.9)))
    }

    func testSlowPressesOrAnotherButtonDoNot() {
        var slow = SeedBurstTrigger()
        for i in 0..<5 { XCTAssertFalse(slow.press(.start, at: t0.addingTimeInterval(Double(i) * 0.5))) }
        var mixed = SeedBurstTrigger()
        for i in 0..<4 { _ = mixed.press(.start, at: t0.addingTimeInterval(Double(i) * 0.1)) }
        XCTAssertFalse(mixed.press(.exchange, at: t0.addingTimeInterval(0.5)), "another button starts its own count")
    }

    func testOneCropPerBurstNeverTheSameTwice() {
        for last in SeedBurst.Crop.allCases {
            for _ in 0..<20 { XCTAssertNotEqual(SeedBurst.nextCrop(after: last), last) }
        }
        XCTAssertEqual(SeedBurst.nextCrop(after: .barley, pick: { $0.last }), .sunflower)
    }

    func testOnlyWhenTheSwitchIsOnAndFromTheButtonPressed() {
        var on = false
        var thumps = 0
        let burst = SeedBurst(isOn: { on }, now: { [t0] in t0 }, haptics: { _ in thumps += 1 })
        let bar: [AppSurface] = [.start, .exchange]
        for _ in 0..<5 { burst.press(.exchange, on: bar, reduceMotion: false) }
        XCTAssertNil(burst.burst, "off: nothing")
        on = true
        for _ in 0..<5 { burst.press(.exchange, on: bar, reduceMotion: false) }
        XCTAssertEqual(burst.burst?.originX, 0.75, "the second of two buttons")
        XCTAssertEqual(thumps, 1)
        if let b = burst.burst { burst.finish(b) }
        XCTAssertNil(burst.burst)
    }

    func testItBubblesThenBurstsAndTheSeedsFallAndFade() {
        let m = SeedBurstMotion.self
        XCTAssertFalse(m.bubbles(at: 0.6).isEmpty)
        XCTAssertTrue(m.bubbles(at: m.burstAt + 0.01).isEmpty, "no bubbles after the burst")
        XCTAssertNil(m.seed(0, at: m.burstAt - 0.01), "no seeds before it")
        // Every seed is flung upward first, then falls.
        for i in 0..<m.seedCount {
            let early = m.seed(i, at: m.burstAt + 0.1)!, late = m.seed(i, at: m.end - 0.05)!
            XCTAssertLessThan(early.position.y, 0, "seed \(i) goes up first")
            XCTAssertGreaterThan(late.position.y, early.position.y, "seed \(i) falls")
            XCTAssertLessThan(late.opacity, 0.1, "seed \(i) has faded")
        }
        XCTAssertNil(m.seed(0, at: m.end + 0.01))
    }

    func testTheSameFrameAlwaysDrawsTheSame() {
        let a = SeedBurstMotion.seed(7, at: 1.5)!, b = SeedBurstMotion.seed(7, at: 1.5)!
        XCTAssertEqual(a.position, b.position)
    }
}
