import Foundation

/// When five quick presses on one bottom-bar button set the seed burst off
/// (owner, 2026-12-19: «After pressing a menu button 5 times in a quick
/// succession…»; «It works only on the bottom 5 buttons»). Values only, so
/// the rule is tested without a screen.
struct SeedBurstTrigger {
    /// Presses on the SAME button that set it off.
    static let presses = 5
    /// All of them within this long — quicker than anyone switches tabs.
    static let window: TimeInterval = 1.6

    private var surface: AppSurface?
    private var times: [Date] = []

    /// One press of the bar; true on the press that sets the burst off, which
    /// also starts the count again.
    mutating func press(_ pressed: AppSurface, at now: Date) -> Bool {
        if pressed != surface {
            surface = pressed
            times = []
        }
        times.append(now)
        times = times.filter { now.timeIntervalSince($0) <= Self.window }
        guard times.count >= Self.presses else { return false }
        times = []
        surface = nil
        return true
    }
}
