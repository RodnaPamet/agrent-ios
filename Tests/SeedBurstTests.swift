import XCTest
@testable import Agrent

/// The seed burst (owner, 2026-12-19): five quick presses on one bar button
/// blow a bubble; 3–5 more, each quicker than the last, swell it to a burst
/// of one crop's seeds; let go ~1.5 s and it shrinks away. Only when
/// «Функции» has it on.
@MainActor
final class SeedBurstTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_000_000)
    private func at(_ s: TimeInterval) -> Date { t0.addingTimeInterval(s) }

    /// Five presses 0.2 s apart blow it.
    private func blown(needing n: Int) -> (SeedBurstGame, TimeInterval) {
        var game = SeedBurstGame(draw: { _ in n })
        for i in 0..<4 { XCTAssertEqual(game.press(.start, at: at(Double(i) * 0.2)), .nothing) }
        XCTAssertEqual(game.press(.start, at: at(0.8)), .blown)
        return (game, 0.8)
    }

    func testFiveQuickPressesBlowABubble() {
        let (game, _) = blown(needing: 4)
        XCTAssertEqual(game.bubble?.needed, 4)
        var slow = SeedBurstGame()
        for i in 0..<5 { XCTAssertEqual(slow.press(.start, at: at(Double(i) * 0.5)), .nothing) }
    }

    func testEachQuickerPressSwellsItUntilItBursts() {
        var (game, t) = blown(needing: 3)
        t += 0.6; XCTAssertEqual(game.press(.start, at: at(t)), .swelled(1.0 / 3))
        t += 0.4; XCTAssertEqual(game.press(.start, at: at(t)), .swelled(2.0 / 3))
        t += 0.25; XCTAssertEqual(game.press(.start, at: at(t)), .burst)
        XCTAssertNil(game.bubble)
    }

    func testASlowerPressDoesNotCount() {
        var (game, t) = blown(needing: 3)
        t += 0.4; XCTAssertEqual(game.press(.start, at: at(t)), .swelled(1.0 / 3))
        t += 0.7; XCTAssertEqual(game.press(.start, at: at(t)), .tooSlow, "slower than 0.4 s")
        XCTAssertEqual(game.bubble?.counted, 1)
        t += 0.3; XCTAssertEqual(game.press(.start, at: at(t)), .swelled(2.0 / 3), "quicker than 0.4 again")
    }

    func testLetGoAndItShrinksAway() {
        var (game, t) = blown(needing: 5)
        XCTAssertEqual(game.tick(at: at(t + 1.0)), .nothing)
        XCTAssertEqual(game.tick(at: at(t + 1.5)), .deflated)
        XCTAssertNil(game.bubble)
        var (other, t2) = blown(needing: 5)
        XCTAssertEqual(other.press(.exchange, at: at(t2 + 0.2)), .deflated, "another tab lets go too")
    }

    func testThreeToFiveAreDrawn() {
        XCTAssertEqual(SeedBurstGame.toBurst, 3...5)
        var seen = Set<Int>()
        for _ in 0..<200 {
            var g = SeedBurstGame()
            for i in 0..<5 { _ = g.press(.start, at: at(Double(i) * 0.1)) }
            seen.insert(g.bubble!.needed)
        }
        XCTAssertEqual(seen, [3, 4, 5])
    }

    func testTheChargeAndTheCropAreRandomNeverTheSameTwice() {
        for last in SeedBurst.Crop.allCases {
            for _ in 0..<20 { XCTAssertNotEqual(SeedBurst.next(after: last), last) }
        }
        for last in SeedBurst.Charge.allCases {
            for _ in 0..<20 { XCTAssertNotEqual(SeedBurst.next(after: last), last) }
        }
        XCTAssertEqual(SeedBurst.Charge.allCases, [.bubble, .rain, .sun, .sprout])
    }

    func testTheSwitchTheSceneAndTheFeel() {
        let state = TestState(clock: t0)
        let burst = SeedBurst(isOn: { state.on }, now: { state.clock }, game: SeedBurstGame(draw: { _ in 3 }),
                              feel: { state.felt.append($0) }, scheduleLetGo: false)
        let bar: [AppSurface] = [.start, .exchange]
        func press(after s: TimeInterval) { state.clock = state.clock.addingTimeInterval(s); burst.press(.exchange, on: bar) }
        for _ in 0..<5 { press(after: 0.1) }
        XCTAssertNil(burst.scene, "off: nothing")
        state.on = true
        for _ in 0..<5 { press(after: 0.1) }
        guard case .bubble(let x, _, let grown, let swell, _, _) = burst.scene else { return XCTFail("no bubble") }
        XCTAssertEqual(x, 0.75); XCTAssertEqual(swell, 0)
        press(after: 0.5); press(after: 0.3); press(after: 0.2)
        // It bursts into the crop drawn when it was blown — a sprout's own.
        guard case .burst(_, let crop, _) = burst.scene else { return XCTFail("no burst: \(String(describing: burst.scene))") }
        XCTAssertEqual(crop, grown)
        XCTAssertEqual(state.felt.last, .burst)
    }

    func testTheSeedsFlyUpThenFallAndFade() {
        let m = SeedBurstMotion.self
        for i in 0..<m.seedCount {
            let early = m.seed(i, since: 0.1)!, late = m.seed(i, since: m.burstEnd - 0.05)!
            XCTAssertLessThan(early.position.y, 0)
            XCTAssertGreaterThan(late.position.y, early.position.y)
            XCTAssertLessThan(late.opacity, 0.1)
        }
        XCTAssertNil(m.seed(0, since: m.burstEnd + 0.01))
        XCTAssertNil(m.shrinkingRadius(swell: 0.5, since: m.shrinkFor + 0.01))
        XCTAssertNil(m.shrinkScale(since: m.shrinkFor + 0.01))
        // Each charge grows with the swell.
        XCTAssertGreaterThan(m.cloudRadius(swell: 1), m.cloudRadius(swell: 0))
        XCTAssertGreaterThan(m.drops(swell: 1, at: 0.3).count, m.drops(swell: 0, at: 0.3).count, "it rains harder")
        XCTAssertGreaterThan(m.sun(swell: 1, at: 0).ray, m.sun(swell: 0, at: 0).ray)
        XCTAssertEqual(m.sprout(swell: 0).leafPairs, 0)
        XCTAssertEqual(m.sprout(swell: 1).leafPairs, 3)
        XCTAssertGreaterThan(m.bubbleRadius(swell: 1, sinceBlown: 1, sincePulse: 1, still: true),
                             m.bubbleRadius(swell: 0, sinceBlown: 1, sincePulse: 1, still: true), "it swells")
    }

    /// What the closures read, in one reference: a `var` captured and then
    /// changed is a warning CI does not allow.
    private final class TestState: @unchecked Sendable {
        var on = false
        var clock: Date
        var felt: [SeedBurstGame.Event] = []
        init(clock: Date) { self.clock = clock }
    }
}
