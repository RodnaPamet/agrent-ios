import Observation

/// The crop «Тенденции» should show next: set by a price tile on «Начало»
/// (owner, 2026-12-03: everything on «Начало» opens something, the prices
/// too), taken by `TrendsView` when it appears or, when it is already up,
/// as soon as it is set. One value, taken once, so the screen's own picker
/// stays the person's after that.
@Observable
@MainActor
final class TrendsFocus {
    static let shared = TrendsFocus()

    private(set) var pending: ChartableCommodity?

    func request(_ commodity: ChartableCommodity) {
        pending = commodity
    }

    /// The requested crop, once.
    func take() -> ChartableCommodity? {
        defer { pending = nil }
        return pending
    }

    /// A crop asked for by one person is not shown to the next.
    func reset() {
        pending = nil
    }
}
