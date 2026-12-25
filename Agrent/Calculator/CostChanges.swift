import Observation

/// The calculator's cue to read again (#907), as `StockChanges` is the
/// warehouse's: an expense changed in the conversation left the old amount
/// standing on the page behind it.
///
/// Holds a counter and no user data, so sign-out leaves it alone
/// (`SignOutHygieneTests.notReset`).
@MainActor
@Observable
final class CostChanges {
    static let shared = CostChanges()

    private(set) var revision = 0

    func changed() { revision &+= 1 }
}
