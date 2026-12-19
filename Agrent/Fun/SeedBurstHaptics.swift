import UIKit

/// The seed burst's haptics — the one place outside `WriteFeedback`'s
/// two-word vocabulary that plays any, and `HapticSiteTests` allows this file
/// by name. The owner asked for them (2026-12-19: «Haptic thump on the
/// burst»), and they stay inside the vocabulary's spirit: they answer only
/// the person's own presses, never the app's work, and only while the
/// «Функции» switch has the burst on.
///
/// A soft tap as it is blown, a firmer one with each counted press, a heavy
/// thump at the burst; nothing for a slow press or a shrink.
enum SeedBurstHaptics {
    @MainActor
    static func play(_ event: SeedBurstGame.Event) {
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
