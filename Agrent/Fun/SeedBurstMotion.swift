import CoreGraphics
import Foundation

/// The burst's timing and movement, as plain functions of time — so a
/// frame is drawn from the clock alone and the physics is tested without a
/// screen. Points are relative to the origin, y down.
enum SeedBurstMotion {
    /// The bubbling swells for this long, then it bursts.
    static let burstAt: TimeInterval = 1.15
    /// The seeds are gone by then.
    static let end: TimeInterval = 3.3
    /// The light taps while it bubbles, (seconds, strength): closer and
    /// stronger as it swells.
    static let bubbleTicks: [(TimeInterval, CGFloat)] = [
        (0.15, 0.3), (0.4, 0.4), (0.6, 0.5), (0.75, 0.6), (0.87, 0.7), (0.97, 0.8), (1.06, 0.9),
    ]
    static let seedCount = 34
    static let bubbleCount = 14
    static let gravity: CGFloat = 1100

    /// A small deterministic random in 0..<1 for (index, salt): the same
    /// frame always draws the same seeds, so nothing shimmers.
    static func noise(_ i: Int, _ salt: Int) -> CGFloat {
        let x = sin(Double(i) * 12.9898 + Double(salt) * 78.233) * 43758.5453
        return CGFloat(x - x.rounded(.down))
    }

    // MARK: Bubbling

    struct Bubble { let center: CGPoint; let radius: CGFloat; let opacity: CGFloat }

    /// How far the swell has come, 0…1, eased in.
    static func swell(at t: TimeInterval) -> CGFloat {
        let p = min(max(t / burstAt, 0), 1)
        return CGFloat(p * p)
    }

    /// The bubbles at `t` (none after the burst): each appears in turn, rises
    /// and wobbles, bigger as the swell grows.
    static func bubbles(at t: TimeInterval) -> [Bubble] {
        guard t < burstAt else { return [] }
        let s = swell(at: t)
        return (0..<bubbleCount).compactMap { i in
            let born = burstAt * 0.8 * Double(i) / Double(bubbleCount)
            guard t >= born else { return nil }
            let age = CGFloat(t - born)
            let wobble = sin(age * 9 + noise(i, 1) * 6) * (6 + 10 * s)
            let x = (noise(i, 2) - 0.5) * (40 + 60 * s) + wobble
            let y = -(age * (60 + 40 * noise(i, 3))) - 18 * s
            let r = (3 + 5 * noise(i, 4)) * (0.6 + 0.8 * s)
            return Bubble(center: CGPoint(x: x, y: y), radius: r, opacity: 0.35 + 0.45 * s)
        }
    }

    /// The swelling ball under the bubbles, and its pop just after the burst.
    static func core(at t: TimeInterval) -> (radius: CGFloat, opacity: CGFloat)? {
        if t < burstAt {
            let s = swell(at: t)
            let pulse = 1 + 0.08 * sin(CGFloat(t) * 30 * (0.4 + s))
            return ((10 + 26 * s) * pulse, 0.25 + 0.5 * s)
        }
        let after = CGFloat(t - burstAt)
        guard after < 0.18 else { return nil }
        return (36 + after * 400, 0.75 * (1 - after / 0.18))
    }

    // MARK: Seeds

    struct Seed { let position: CGPoint; let angle: CGFloat; let opacity: CGFloat; let scale: CGFloat }

    /// Seed `i` at `t`: flung out from the burst — mostly upward — then
    /// falling with gravity, turning, and fading over its last second.
    static func seed(_ i: Int, at t: TimeInterval) -> Seed? {
        let after = CGFloat(t - burstAt)
        guard after >= 0, t <= end else { return nil }
        // Upward fan, -165° to -15°, a few sideways.
        let heading = (-165 + 150 * noise(i, 5)) * .pi / 180
        let speed = 320 + 380 * noise(i, 6)
        let vx = cos(heading) * speed, vy = sin(heading) * speed
        let x = vx * after
        let y = vy * after + 0.5 * gravity * after * after
        let spin = (noise(i, 7) - 0.5) * 14
        let life = CGFloat(end - burstAt)
        let fadeFrom = life - 1
        let opacity = after < fadeFrom ? 1 : max(0, 1 - (after - fadeFrom))
        return Seed(position: CGPoint(x: x, y: y), angle: noise(i, 8) * .pi * 2 + spin * after,
                    opacity: opacity, scale: 0.8 + 0.5 * noise(i, 9))
    }

    /// With Reduce Motion: no flight, no bubbling — the seeds appear around
    /// the button and fade where they are.
    static func stillSeed(_ i: Int, at t: TimeInterval) -> Seed? {
        guard t <= 1.6, i < 12 else { return nil }
        let a = CGFloat(i) / 12 * .pi * 2
        let r: CGFloat = 40 + 30 * noise(i, 10)
        let opacity = t < 0.3 ? CGFloat(t / 0.3) : max(0, 1 - CGFloat(t - 0.6))
        return Seed(position: CGPoint(x: cos(a) * r, y: sin(a) * r - 50), angle: a, opacity: opacity, scale: 1)
    }
}
