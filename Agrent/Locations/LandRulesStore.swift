import Foundation
import Observation

/// A parcel's «Какво важи» (agri-saas #3521), cache first like its archive.
@MainActor
@Observable
final class LandRulesStore {
    private(set) var state: LoadState<LandRules> = .loading
    private let parcelID: String

    init(parcelID: String) { self.parcelID = parcelID }

    func load() async {
        if state.value == nil { state = .loading }
        await CachedResource.loadShowingCacheFirst(LandRulesAPI.path(parcelID)) { data in
            try await LandRulesAPI.decode(from: data)
        } publish: { [weak self] in self?.state = $0 }
    }
}
