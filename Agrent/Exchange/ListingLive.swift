import Foundation
import Observation

/// An open listing kept current (#900): read again after a live signal, which
/// says only that something in Борса changed. `LiveRefresh` keeps the reads
/// apart, and asks nothing while the listing is being edited or moved.
@MainActor
@Observable
final class ListingLive {
    /// As last read; nil until a signal brought something.
    private(set) var latest: ExchangeListing?
    /// The server no longer shows it: withdrawn from view, or its farm left
    /// Борса. What was read stays on screen, and says so.
    private(set) var isGone = false

    @ObservationIgnored let live: LiveRefresh
    @ObservationIgnored private let read: @MainActor (String) async throws -> ExchangeListing

    init(live: LiveRefresh? = nil,
         read: @escaping @MainActor (String) async throws -> ExchangeListing = {
             try await APIClient.shared.get(ExchangeAPI.listingPath($0), as: ExchangeListing.self)
         }) {
        self.live = live ?? LiveRefresh()
        self.read = read
    }

    /// Reads it again under `shown`. False when the answer could not be had, or
    /// came while the person had begun something: it stays owed.
    func reread(_ shown: ExchangeListing) async -> Bool {
        do {
            var fresh = try await read(shown.id)
            guard live.ready else { return false }
            // This read has no stored values. The ones held may be old by now;
            // the server refuses a save over somebody else's (`LISTING_MODIFIED`).
            fresh.edit = fresh.edit ?? shown.edit
            latest = fresh
            isGone = false
            return true
        } catch {
            guard case APIClient.APIError.http(404, _, _, _, _) = error, live.ready else { return false }
            isGone = true
            return true
        }
    }

    /// The person's own edit was saved: it is the newest there is.
    func adopt(_ saved: ExchangeListing) {
        latest = saved
        isGone = false
    }
}
