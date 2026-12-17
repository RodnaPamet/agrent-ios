import Foundation
import Observation

/// The parcel's nitrate-zone answer (agri-saas #3525), cache first like its
/// archive, and the farmer's statement where the map cannot answer.
@MainActor
@Observable
final class NitrateZoneStore {
    private(set) var state: LoadState<NitrateZoneCoverage> = .loading
    private(set) var saving = false
    private(set) var saveFailure: String?
    private let parcelID: String

    init(parcelID: String) { self.parcelID = parcelID }

    func load() async {
        if state.value == nil { state = .loading }
        await CachedResource.loadShowingCacheFirst(NitrateZoneAPI.path(parcelID)) { data in
            try await NitrateZoneAPI.decode(from: data)
        } publish: { [weak self] in self?.state = $0 }
    }

    func declare(_ inZone: Bool?) async {
        guard !saving else { return }
        saving = true
        saveFailure = nil
        defer { saving = false }
        do {
            let next = try await NitrateZoneAPI.declare(parcelID: parcelID, inZone: inZone)
            state = .loaded(next, .fresh)
        } catch {
            // The previous answer stays: nothing changed before the server said so.
            saveFailure = UserMessage.text(for: error)
        }
    }
}
