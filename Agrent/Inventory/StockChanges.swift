import Observation

/// «Склад»'s cue to read again (#905), as `JournalChanges` is the journal's.
///
/// A delivery is saved from the shelves, from a product, and from the
/// conversation, which opens over any screen: over «Склад» the shelves
/// behind it went on showing what was there before. A write whose answer was
/// lost counts too, since it may have landed.
///
/// Holds a counter and no user data, so sign-out leaves it alone
/// (`SignOutHygieneTests.notReset`).
@MainActor
@Observable
final class StockChanges {
    static let shared = StockChanges()

    private(set) var revision = 0

    func changed() { revision &+= 1 }
}
