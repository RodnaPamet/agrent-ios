import CoreGraphics
import Foundation
import Observation
import UIKit

/// The seed burst (owner, 2026-12-19): five quick presses on a bottom-bar
/// button, and over it a swelling of bubbles that bursts into one crop's
/// seeds — barley, corn or sunflower, at random, never the same crop twice in
/// a row — which fall, turn and fade. A thump at the burst. For everyone or
/// no one, from the platform farm's «Функции» (`fun.seed-burst`, off until
/// the owner turns it on).
@MainActor
@Observable
final class SeedBurst {
    static let shared = SeedBurst()
    /// The server switch (agri-saas `CLIENT_ONLY_FLAG_KEYS`).
    static let flag = "fun.seed-burst"

    enum Crop: CaseIterable, Equatable, Sendable { case barley, corn, sunflower }

    struct Burst: Equatable, Identifiable {
        let id = UUID()
        let crop: Crop
        /// Where along the bar, 0…1 — the pressed button's centre.
        let originX: CGFloat
        let started: Date
    }

    private(set) var burst: Burst?
    @ObservationIgnored private var trigger = SeedBurstTrigger()
    @ObservationIgnored private var lastCrop: Crop?
    @ObservationIgnored private let isOn: @MainActor () -> Bool
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private let haptics: @MainActor (_ reduceMotion: Bool) -> Void

    init(isOn: @escaping @MainActor () -> Bool = { FeatureFlags.shared.isOn(SeedBurst.flag) },
         now: @escaping () -> Date = Date.init,
         haptics: @escaping @MainActor (_ reduceMotion: Bool) -> Void = SeedBurst.playHaptics) {
        self.isOn = isOn
        self.now = now
        self.haptics = haptics
    }

    /// A press on the bar's `surface`, one of `bar`.
    func press(_ surface: AppSurface, on bar: [AppSurface], reduceMotion: Bool = UIAccessibility.isReduceMotionEnabled) {
        guard isOn(), burst == nil, let index = bar.firstIndex(of: surface) else { return }
        guard trigger.press(surface, at: now()) else { return }
        let crop = Self.nextCrop(after: lastCrop)
        lastCrop = crop
        burst = Burst(crop: crop, originX: (CGFloat(index) + 0.5) / CGFloat(max(bar.count, 1)), started: now())
        haptics(reduceMotion)
    }

    /// The overlay is done with it.
    func finish(_ done: Burst) {
        if burst?.id == done.id { burst = nil }
    }

    /// At random, never the crop the last burst had.
    nonisolated static func nextCrop(after last: Crop?, pick: ([Crop]) -> Crop? = { $0.randomElement() }) -> Crop {
        let choices = Crop.allCases.filter { $0 != last }
        return pick(choices) ?? .barley
    }

    /// A swell of light taps while it bubbles, one heavy thump at the burst.
    /// With Reduce Motion, the thump only.
    static func playHaptics(reduceMotion: Bool) {
        let heavy = UIImpactFeedbackGenerator(style: .heavy)
        heavy.prepare()
        if reduceMotion {
            heavy.impactOccurred()
            return
        }
        let light = UIImpactFeedbackGenerator(style: .light)
        light.prepare()
        Task { @MainActor in
            var last = 0.0
            for (at, strength) in SeedBurstMotion.bubbleTicks {
                try? await Task.sleep(for: .seconds(at - last))
                last = at
                light.impactOccurred(intensity: strength)
            }
            try? await Task.sleep(for: .seconds(SeedBurstMotion.burstAt - last))
            heavy.impactOccurred(intensity: 1)
        }
    }
}
