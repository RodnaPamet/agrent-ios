import CoreGraphics
import Foundation
import Observation
import UIKit

/// The seed burst (owner, 2026-12-19): five quick presses on a bottom-bar
/// button blow a bubble over it; three to five more, each quicker than the
/// last, swell it until it bursts into one crop's seeds — barley, corn or
/// sunflower, at random, never the same twice running — which fall, turn and
/// fade, with a thump. Let go and it shrinks away quietly. For everyone or
/// no one, from the platform farm's «Функции» (`fun.seed-burst`, off until
/// the owner turns it on). The rules are `SeedBurstGame`.
@MainActor
@Observable
final class SeedBurst {
    static let shared = SeedBurst()
    /// The server switch (agri-saas `CLIENT_ONLY_FLAG_KEYS`).
    static let flag = "fun.seed-burst"

    enum Crop: CaseIterable, Equatable, Sendable { case barley, corn, sunflower }

    /// What the overlay draws, over the button at `originX` (0…1 along the bar).
    enum Scene: Equatable {
        case bubble(originX: CGFloat, swell: Double, blownAt: Date, pulseAt: Date)
        case deflating(originX: CGFloat, swell: Double, at: Date)
        case burst(originX: CGFloat, crop: Crop, at: Date)
    }

    private(set) var scene: Scene?
    @ObservationIgnored private var game: SeedBurstGame
    @ObservationIgnored private var lastCrop: Crop?
    @ObservationIgnored private var letGoCheck: Task<Void, Never>?
    @ObservationIgnored private let isOn: @MainActor () -> Bool
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private let feel: @MainActor (SeedBurstGame.Event) -> Void
    @ObservationIgnored private let scheduleLetGo: Bool

    init(isOn: @escaping @MainActor () -> Bool = { FeatureFlags.shared.isOn(SeedBurst.flag) },
         now: @escaping () -> Date = Date.init,
         game: SeedBurstGame = SeedBurstGame(),
         feel: @escaping @MainActor (SeedBurstGame.Event) -> Void = SeedBurst.haptic,
         scheduleLetGo: Bool = true) {
        self.isOn = isOn
        self.now = now
        self.game = game
        self.feel = feel
        self.scheduleLetGo = scheduleLetGo
    }

    /// A press on the bar's `surface`, one of `bar`.
    func press(_ surface: AppSurface, on bar: [AppSurface]) {
        guard isOn(), let index = bar.firstIndex(of: surface) else { return }
        if case .burst = scene { return }
        let x = (CGFloat(index) + 0.5) / CGFloat(max(bar.count, 1))
        let at = now()
        let event = game.press(surface, at: at)
        apply(event, x: x, at: at)
        if scheduleLetGo, game.bubble != nil { checkLetGo() }
    }

    /// The clock, for a bubble nobody pressed for a while.
    func tick() {
        apply(game.tick(at: now()), x: nil, at: now())
    }

    /// The overlay is done with a burst or a shrink.
    func finish(_ done: Scene) {
        if scene == done { scene = nil }
    }

    private func apply(_ event: SeedBurstGame.Event, x: CGFloat?, at: Date) {
        let origin = x ?? scene?.originX ?? 0.5
        switch event {
        case .nothing, .tooSlow:
            break
        case .blown:
            scene = .bubble(originX: origin, swell: 0, blownAt: at, pulseAt: at)
        case .swelled(let swell):
            if case .bubble(_, _, let blown, _) = scene {
                scene = .bubble(originX: origin, swell: swell, blownAt: blown, pulseAt: at)
            }
        case .burst:
            let crop = Self.nextCrop(after: lastCrop)
            lastCrop = crop
            scene = .burst(originX: origin, crop: crop, at: at)
        case .deflated:
            if case .bubble(let x0, let swell, _, _) = scene {
                scene = .deflating(originX: x0, swell: swell, at: at)
            }
        }
        if event != .nothing { feel(event) }
    }

    private func checkLetGo() {
        letGoCheck?.cancel()
        letGoCheck = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(SeedBurstGame.letGo + 0.05))
            guard !Task.isCancelled else { return }
            self?.tick()
        }
    }

    /// At random, never the crop the last burst had.
    nonisolated static func nextCrop(after last: Crop?, pick: ([Crop]) -> Crop? = { $0.randomElement() }) -> Crop {
        let choices = Crop.allCases.filter { $0 != last }
        return pick(choices) ?? .barley
    }

    /// A soft tap as it is blown, a firmer one with each swell, a heavy thump
    /// at the burst; nothing for a slow press or a shrink.
    static func haptic(_ event: SeedBurstGame.Event) {
        switch event {
        case .blown:
            UIImpactFeedbackGenerator(style: .soft).impactOccurred(intensity: 0.6)
        case .swelled(let swell):
            UIImpactFeedbackGenerator(style: .rigid).impactOccurred(intensity: 0.4 + 0.6 * swell)
        case .burst:
            UIImpactFeedbackGenerator(style: .heavy).impactOccurred(intensity: 1)
        case .nothing, .tooSlow, .deflated:
            break
        }
    }
}

extension SeedBurst.Scene {
    var originX: CGFloat {
        switch self {
        case .bubble(let x, _, _, _), .deflating(let x, _, _), .burst(let x, _, _): x
        }
    }
}
