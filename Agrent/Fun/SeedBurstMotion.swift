import CoreGraphics
import Foundation

/// The seed burst's movement, as plain functions of time — so a frame is
/// drawn from the clock alone and the physics is tested without a screen.
/// Points are relative to the bubble's foot over the button, y down.
enum SeedBurstMotion {
    static let shrinkFor: TimeInterval = 0.35
    /// A burst's seeds are gone by then.
    static let burstEnd: TimeInterval = 2.2
    static let seedCount = 34
    static let gravity: CGFloat = 1100

    /// A small deterministic random in 0..<1 for (index, salt): the same
    /// frame always draws the same, so nothing shimmers.
    static func noise(_ i: Int, _ salt: Int) -> CGFloat {
        let x = sin(Double(i) * 12.9898 + Double(salt) * 78.233) * 43758.5453
        return CGFloat(x - x.rounded(.down))
    }

    // MARK: The bubble

    /// Its radius: grows with each counted press, springs at each, breathes
    /// while it waits, and pops up from nothing when blown.
    static func bubbleRadius(swell: Double, sinceBlown: TimeInterval, sincePulse: TimeInterval, still: Bool) -> CGFloat {
        let base = 16 + 30 * CGFloat(swell)
        let appear = min(1, CGFloat(sinceBlown) / 0.25)
        let eased = 1 - (1 - appear) * (1 - appear)
        guard !still else { return base * eased }
        let p = CGFloat(sincePulse)
        let spring = 7 * exp(-p * 7) * cos(p * 22)
        let breath = 1.5 * sin(CGFloat(sinceBlown) * 6)
        return max(0, base * eased + spring + breath)
    }

    /// The bubble shrinking away when let go: radius from where it was to 0.
    static func shrinkingRadius(swell: Double, since: TimeInterval) -> CGFloat? {
        guard since < shrinkFor else { return nil }
        let p = CGFloat(since / shrinkFor)
        return (16 + 30 * CGFloat(swell)) * (1 - p * p)
    }

    struct Foam { let center: CGPoint; let radius: CGFloat; let opacity: CGFloat }

    /// Little bubbles rising off it, more as it swells.
    static func foam(swell: Double, at t: TimeInterval, bubbleRadius r: CGFloat) -> [Foam] {
        let count = 4 + Int(10 * swell)
        return (0..<count).map { i in
            let period = 0.9 + 0.6 * Double(noise(i, 1))
            let phase = (t + Double(noise(i, 2)) * period).truncatingRemainder(dividingBy: period) / period
            let x = (noise(i, 3) - 0.5) * r * 1.6 + sin(CGFloat(t) * 5 + CGFloat(i)) * 4
            let y = -r - CGFloat(phase) * (30 + 30 * CGFloat(swell))
            return Foam(center: CGPoint(x: x, y: y), radius: 2 + 3 * noise(i, 4),
                        opacity: 0.7 * (1 - CGFloat(phase)))
        }
    }

    /// The spring each counted press gives, and the breath while it waits,
    /// as a scale around 1.
    static func liveliness(sinceBlown: TimeInterval, sincePulse: TimeInterval, still: Bool) -> CGFloat {
        let appear = min(1, CGFloat(sinceBlown) / 0.25)
        let eased = 1 - (1 - appear) * (1 - appear)
        guard !still else { return eased }
        let p = CGFloat(sincePulse)
        return eased * (1 + 0.18 * exp(-p * 7) * cos(p * 22) + 0.03 * sin(CGFloat(sinceBlown) * 6))
    }

    /// Letting go: the whole thing shrinks to nothing, 1 → 0.
    static func shrinkScale(since: TimeInterval) -> CGFloat? {
        guard since < shrinkFor else { return nil }
        let p = CGFloat(since / shrinkFor)
        return 1 - p * p
    }

    // MARK: Rain

    struct Drop { let top: CGPoint; let length: CGFloat; let opacity: CGFloat }

    /// The cloud's half-width: wider with each press.
    static func cloudRadius(swell: Double) -> CGFloat { 18 + 22 * CGFloat(swell) }

    /// Raindrops from the cloud down to the bar: more and faster as it swells.
    static func drops(swell: Double, at t: TimeInterval) -> [Drop] {
        let r = cloudRadius(swell: swell)
        let count = 3 + Int(14 * swell)
        let fall: CGFloat = 1.9 * r
        return (0..<count).map { i in
            let period = 0.65 - 0.3 * swell + 0.2 * Double(noise(i, 11))
            let phase = CGFloat((t + Double(noise(i, 12)) * period).truncatingRemainder(dividingBy: period) / period)
            let x = (noise(i, 13) - 0.5) * r * 1.6
            return Drop(top: CGPoint(x: x, y: -fall + phase * fall), length: 5 + 4 * CGFloat(swell), opacity: 0.9 * (1 - phase * 0.6))
        }
    }

    // MARK: Sun

    /// The disc's radius, the rays' length, and how far they have turned.
    static func sun(swell: Double, at t: TimeInterval) -> (radius: CGFloat, ray: CGFloat, turn: CGFloat) {
        let s = CGFloat(swell)
        return (12 + 12 * s, 6 + 16 * s, CGFloat(t) * (0.5 + 3.5 * s))
    }

    // MARK: Sprout

    /// How tall the stem stands, and how many leaf pairs have unfolded (0…3).
    static func sprout(swell: Double) -> (stem: CGFloat, leafPairs: Int) {
        (8 + 46 * CGFloat(swell), min(3, Int(swell * 3.2)))
    }

    // MARK: The burst

    /// The pop right at the burst: a ring flung out and fading.
    static func pop(since: TimeInterval) -> (radius: CGFloat, opacity: CGFloat)? {
        let p = CGFloat(since)
        guard p < 0.18 else { return nil }
        return (46 + p * 400, 0.75 * (1 - p / 0.18))
    }

    struct Seed { let position: CGPoint; let angle: CGFloat; let opacity: CGFloat; let scale: CGFloat }

    /// Seed `i`, `since` the burst: flung out — mostly upward — then falling
    /// with gravity, turning, and fading over its last second.
    static func seed(_ i: Int, since: TimeInterval) -> Seed? {
        let after = CGFloat(since)
        guard after >= 0, since <= burstEnd else { return nil }
        let heading = (-165 + 150 * noise(i, 5)) * .pi / 180
        let speed = 320 + 380 * noise(i, 6)
        let x = cos(heading) * speed * after
        let y = sin(heading) * speed * after + 0.5 * gravity * after * after
        let spin = (noise(i, 7) - 0.5) * 14
        let fadeFrom = CGFloat(burstEnd) - 1
        let opacity = after < fadeFrom ? 1 : max(0, 1 - (after - fadeFrom))
        return Seed(position: CGPoint(x: x, y: y), angle: noise(i, 8) * .pi * 2 + spin * after,
                    opacity: opacity, scale: 0.8 + 0.5 * noise(i, 9))
    }

    /// With Reduce Motion: no flight — the seeds appear around the bubble and
    /// fade where they are.
    static func stillSeed(_ i: Int, since: TimeInterval) -> Seed? {
        guard since <= 1.6, i < 12 else { return nil }
        let a = CGFloat(i) / 12 * .pi * 2
        let r: CGFloat = 40 + 30 * noise(i, 10)
        let opacity = since < 0.3 ? CGFloat(since / 0.3) : max(0, 1 - CGFloat(since - 0.6))
        return Seed(position: CGPoint(x: cos(a) * r, y: sin(a) * r - 40), angle: a, opacity: opacity, scale: 1)
    }
}
