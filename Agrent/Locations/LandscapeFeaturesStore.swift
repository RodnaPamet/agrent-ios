import Foundation
import Observation

/// A parcel's landscape features (agri-saas #3575): the server's answer, and
/// the features as a `ForgettableList`, so «Изтрий» hides a row at once and
/// sends it only after the five seconds of «Отмени» — the app's one shape for
/// a delete with a way back (#507).
@MainActor
@Observable
final class LandscapeFeaturesStore {
    private(set) var answer: ParcelLandscapeFeatures?
    private(set) var loadFailed = false
    private(set) var confirming: String?
    var failure: String?
    let list: ForgettableList<LandscapeFeature>
    private let parcelID: String
    private var createKey = CreateKey<LandscapeFeaturesAPI.CreateBody>()

    init(parcelID: String, window: Duration = TreatmentRemoval.window,
         api: ForgettableList<LandscapeFeature>.API? = nil) {
        self.parcelID = parcelID
        // The list reads through `fetch`, so the answer around the features
        // (scan state, woodland, the ДЗЕС 8в dates) arrives with them.
        var holder: LandscapeFeaturesStore?
        list = ForgettableList(window: window, api: api ?? .init(
            list: {
                let answer = try await LandscapeFeaturesAPI.load(parcelID: parcelID)
                holder?.answer = answer
                return answer.features
            },
            forget: { try await LandscapeFeaturesAPI.decide(featureID: $0, status: .deleted) },
            // No "delete all" for landscape features: each is a judgement.
            forgetAll: {}
        ))
        holder = self
    }

    var features: [LandscapeFeature] { list.items }

    func load() async {
        await list.load()
        loadFailed = list.state.value == nil && answer == nil
    }

    func confirm(_ feature: LandscapeFeature) async {
        confirming = feature.id
        defer { confirming = nil }
        do {
            try await LandscapeFeaturesAPI.decide(featureID: feature.id, status: .confirmed)
            await list.load()
        } catch {
            failure = UserMessage.text(for: error)
        }
    }

    /// A feature the farmer drew (#778). Throws, so the editor can say why
    /// and keep the drawing; reloads on success.
    func create(kind: LandscapeFeature.Kind, ring: [LandscapeFeaturesAPI.LonLat]) async throws {
        let body = LandscapeFeaturesAPI.CreateBody(kind: kind.rawValue, geometry: .init(ring: ring))
        do {
            try await LandscapeFeaturesAPI.create(
                parcelID: parcelID, body, idempotencyKey: createKey.key(for: body))
            createKey.succeeded()
        } catch {
            createKey.failed(error)
            throw error
        }
        await list.load()
    }

    /// A new outline for a feature (#778).
    func reshape(_ feature: LandscapeFeature, ring: [LandscapeFeaturesAPI.LonLat]) async throws {
        try await LandscapeFeaturesAPI.reshape(featureID: feature.id, ring: ring)
        await list.load()
    }

    /// What a feature is, changed by the farmer (#778).
    func setKind(_ feature: LandscapeFeature, to kind: LandscapeFeature.Kind) async {
        guard kind != feature.kind else { return }
        do {
            try await LandscapeFeaturesAPI.setKind(featureID: feature.id, kind: kind)
            await list.load()
        } catch {
            failure = UserMessage.text(for: error)
        }
    }

    /// Hidden now, deleted when the window closes.
    func delete(_ feature: LandscapeFeature, window: Duration? = nil) {
        list.forget(feature, window: window)
    }
}
