import Foundation
import Observation

/// A parcel's slope (agri-saas #3539), cache first like its archive.
@MainActor
@Observable
final class ParcelSlopeStore {
    private(set) var state: LoadState<ParcelSlope> = .loading
    private let parcelID: String

    init(parcelID: String) { self.parcelID = parcelID }

    func load() async {
        if state.value == nil { state = .loading }
        await CachedResource.loadShowingCacheFirst(ParcelSlopeAPI.path(parcelID)) { data in
            try await ParcelSlopeAPI.decode(from: data)
        } publish: { [weak self] in self?.state = $0 }
    }
}
