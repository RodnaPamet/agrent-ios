import Foundation
import Observation

/// A parcel's water and strips (agri-saas #3521), cache first like its archive.
@MainActor
@Observable
final class WaterStripsStore {
    private(set) var state: LoadState<WaterStrips> = .loading
    private let parcelID: String

    init(parcelID: String) { self.parcelID = parcelID }

    func load() async {
        if state.value == nil { state = .loading }
        await CachedResource.loadShowingCacheFirst(WaterStripsAPI.path(parcelID)) { data in
            try await WaterStripsAPI.decode(from: data)
        } publish: { [weak self] in self?.state = $0 }
    }
}
