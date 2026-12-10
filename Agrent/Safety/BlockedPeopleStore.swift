import Observation
import SwiftUI

/// The list behind «Блокирани потребители» (agrent-ios #755).
@MainActor
@Observable
final class BlockedPeopleStore {
    private(set) var blocks: LoadState<[PersonBlock]> = .loading
    private(set) var unblocking: String?
    private(set) var failure: String?

    @ObservationIgnored private let read: @MainActor () async throws -> [PersonBlock]
    @ObservationIgnored private let lift: @MainActor (String) async throws -> Void

    init(
        read: @escaping @MainActor () async throws -> [PersonBlock] = { try await SafetyAPI.blocks() },
        lift: @escaping @MainActor (String) async throws -> Void = { try await SafetyAPI.unblock($0) }
    ) {
        self.read = read
        self.lift = lift
    }

    func load() async {
        do {
            blocks = .loaded(try await read(), .fresh)
        } catch {
            blocks = .failed(UserMessage.text(for: error))
        }
    }

    /// Removed from the list once the server agrees — not before, so a
    /// failed unblock never shows a person as unblocked.
    func unblock(_ userID: String) async {
        guard unblocking == nil else { return }
        unblocking = userID
        failure = nil
        defer { unblocking = nil }
        do {
            try await lift(userID)
            if case .loaded(let rows, let freshness) = blocks {
                blocks = .loaded(rows.filter { $0.blockedUserId != userID }, freshness)
            }
            AccessibilityNotification.Announcement(SafetyText.unblocked).post()
        } catch {
            failure = SafetyText.unblockFailed
        }
    }
}
