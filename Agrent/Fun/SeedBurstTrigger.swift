import Foundation

/// The seed burst's rules (owner, 2026-12-19), values only so they are tested
/// without a screen:
/// 1. five quick presses on ONE bottom-bar button blow a bubble over it;
/// 2. each further press of it swells the bubble — but only one QUICKER than
///    the press before; a slower one does not count;
/// 3. after a random 3 to 5 counted presses it bursts;
/// 4. about 1.5 s without a press and it shrinks and goes, quietly.
struct SeedBurstGame {
    /// Presses on one button that blow the bubble…
    static let opening = 5
    /// …all within this long.
    static let openingWindow: TimeInterval = 1.6
    /// How many quickening presses it takes after that, drawn per bubble.
    static let toBurst = 3...5
    /// No press for this long and the bubble goes.
    static let letGo: TimeInterval = 1.5

    struct Bubble: Equatable {
        let surface: AppSurface
        let needed: Int
        var counted = 0
        var lastPress: Date
        /// The gap a press must beat to count: the first must come within
        /// `letGo`, each after it quicker than the gap before.
        var toBeat: TimeInterval = SeedBurstGame.letGo

        /// How far it has swollen, 0 (just blown) … 1 (about to burst).
        var swell: Double { Double(counted) / Double(needed) }
    }

    enum Event: Equatable {
        case nothing
        /// Five quick presses: a bubble.
        case blown
        /// A quicker press: it swelled to `swell`.
        case swelled(Double)
        /// A press too slow to count; the bubble stays.
        case tooSlow
        case burst
        /// Let go, or the person went to another tab.
        case deflated
    }

    private(set) var bubble: Bubble?
    private var openingSurface: AppSurface?
    private var openingTimes: [Date] = []
    private let draw: (ClosedRange<Int>) -> Int

    init(draw: @escaping (ClosedRange<Int>) -> Int = { Int.random(in: $0) }) {
        self.draw = draw
    }

    mutating func press(_ surface: AppSurface, at now: Date) -> Event {
        if var b = bubble {
            if surface != b.surface || now.timeIntervalSince(b.lastPress) > Self.letGo {
                bubble = nil
                return .deflated
            }
            let gap = now.timeIntervalSince(b.lastPress)
            b.lastPress = now
            guard gap < b.toBeat else {
                bubble = b
                return .tooSlow
            }
            b.toBeat = gap
            b.counted += 1
            if b.counted >= b.needed {
                bubble = nil
                return .burst
            }
            bubble = b
            return .swelled(b.swell)
        }
        if surface != openingSurface {
            openingSurface = surface
            openingTimes = []
        }
        openingTimes.append(now)
        openingTimes = openingTimes.filter { now.timeIntervalSince($0) <= Self.openingWindow }
        guard openingTimes.count >= Self.opening else { return .nothing }
        openingTimes = []
        openingSurface = nil
        bubble = Bubble(surface: surface, needed: draw(Self.toBurst), lastPress: now)
        return .blown
    }

    /// The clock moved on with no press: let go if it has been too long.
    mutating func tick(at now: Date) -> Event {
        guard let b = bubble, now.timeIntervalSince(b.lastPress) >= Self.letGo else { return .nothing }
        bubble = nil
        return .deflated
    }
}
