import Foundation
import Observation

@Observable
@MainActor
final class LocationsStore {
    private(set) var state: LoadState<[Location]> = .loading

    func load() async { await load(showCachedFirst: true) }

    /// Pull-to-refresh. The screen already has content, so the cached copy
    /// is NOT re-published under the reader's finger — that re-renders the
    /// list mid-gesture and reads as the refresh glitching. They asked for
    /// fresh; give them fresh, or the error.
    func refresh() async { await load(showCachedFirst: false) }

    private func load(showCachedFirst: Bool) async {
        if state.value == nil { state = .loading }
        await CachedResource.loadShowingCacheFirst(
            LocationsAPI.listPath, showCachedFirst: showCachedFirst
        ) { data in
            try await LocationsAPI.decodeList(from: data)
        } publish: { [weak self] in self?.state = $0 }
    }
}

@Observable
@MainActor
final class ParcelsStore {
    private(set) var state: LoadState<ParcelsResponse> = .loading
    private let locationID: String
    @ObservationIgnored private let read: TaskBlocksStore.LoadParcels
    @ObservationIgnored private let retryPause: Duration
    /// The first read timed out and its failure was held back (#747).
    @ObservationIgnored private var heldTimeout = false

    init(locationID: String,
         read: @escaping TaskBlocksStore.LoadParcels = { id, publish in
             await CachedResource.loadShowingCacheFirst(LocationsAPI.parcelsPath(id)) { data in
                 try await LocationsAPI.decodeParcels(from: data)
             } publish: { publish($0) }
         },
         retryPause: Duration = .seconds(3)) {
        self.locationID = locationID
        self.read = read
        self.retryPause = retryPause
    }

    /// The block's parcels, cache first.
    ///
    /// ONE QUIET RETRY ON A TIMEOUT (owner, 2026-12-08, #747). A block's
    /// parcels once failed with «Сървърът не отговори навреме» and loaded a
    /// moment later — most likely a deploy restart (09:58 and 10:39 that
    /// day). So a timeout with nothing cached to show is held back, and the
    /// read tried once more after a short pause; only a second failure is
    /// said. A cached list is never replaced by an error either way
    /// (`CachedResource`). Any other failure is said at once: a retry would
    /// only delay it.
    func load() async {
        if state.value == nil { state = .loading }
        heldTimeout = false
        await read(locationID) { [weak self] in self?.adopt($0, holdingTimeout: true) }
        guard heldTimeout, !Task.isCancelled else { return }
        do { try await Task.sleep(for: retryPause) } catch { return }
        await read(locationID) { [weak self] in self?.adopt($0, holdingTimeout: false) }
    }

    private func adopt(_ next: LoadState<ParcelsResponse>, holdingTimeout: Bool) {
        if holdingTimeout, case .failed(let message) = next, message == Self.timedOut {
            heldTimeout = true
            return
        }
        state = next
    }

    /// What a timeout says, as every read words it (`UserMessage`).
    static var timedOut: String { UserMessage.text(for: URLError(.timedOut)) }

    /// A rename shows at once (#667); the next read confirms it.
    func applyNickname(_ displayName: String?, to parcelID: String) {
        guard case .loaded(var response, let freshness) = state,
              let index = response.parcels.firstIndex(where: { $0.id == parcelID }) else { return }
        response.parcels[index].displayName = displayName
        state = .loaded(response, freshness)
    }
}
