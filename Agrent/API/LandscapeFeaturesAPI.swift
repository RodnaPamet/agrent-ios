import Foundation

/// A parcel's ДЗЕС 8б landscape features (agri-saas #3575/#3576): single
/// trees, tree rows, tree groups and hedges detected from Meta's canopy map,
/// which the farmer confirms or deletes here — and, since 2026-12-19 (owner:
/// «These also need to be somehow able to be marked on the parcel itself»,
/// agrent-ios #778, agri-saas #3619), draws, redraws and re-kinds.
enum LandscapeFeaturesAPI {
    static func path(_ parcelID: String) -> String {
        "\(FarmPath.root)/agro/parcels/\(URLEscape.segment(parcelID))/landscape-features"
    }

    static func featurePath(_ featureID: String) -> String {
        "\(FarmPath.root)/agro/landscape-features/\(URLEscape.segment(featureID))"
    }

    static func geometryPath(_ featureID: String) -> String {
        featurePath(featureID) + "/geometry"
    }

    static func decode(from data: Data) async throws -> ParcelLandscapeFeatures {
        try await APIClient.shared.decode(data, as: ParcelLandscapeFeatures.self)
    }

    static func load(parcelID: String) async throws -> ParcelLandscapeFeatures {
        try await APIClient.shared.get(path(parcelID), as: ParcelLandscapeFeatures.self)
    }

    /// `CONFIRMED` or `DELETED` — never `SUGGESTED`, which only the scan writes.
    static func decide(featureID: String, status: Decision) async throws {
        _ = try await APIClient.shared.patchReturningData(featurePath(featureID), body: DecideBody(status: status))
    }

    enum Decision: String, Encodable, Sendable { case confirmed = "CONFIRMED", deleted = "DELETED" }
    struct DecideBody: Encodable { let status: Decision }

    /// A feature the farmer drew: CONFIRMED and theirs from the start.
    static func create(parcelID: String, kind: LandscapeFeature.Kind, ring: [LonLat]) async throws {
        _ = try await APIClient.shared.postReturningData(path(parcelID), body: CreateBody(kind: kind.rawValue, geometry: .init(ring: ring)), idempotencyKey: nil)
    }

    /// A new outline for a feature; it becomes the farmer's, confirmed.
    static func reshape(featureID: String, ring: [LonLat]) async throws {
        _ = try await APIClient.shared.putReturningData(geometryPath(featureID), body: ReshapeBody(geometry: .init(ring: ring)))
    }

    /// What the feature is, changed by the farmer.
    static func setKind(featureID: String, kind: LandscapeFeature.Kind) async throws {
        _ = try await APIClient.shared.patchReturningData(featurePath(featureID), body: KindBody(kind: kind.rawValue))
    }

    /// `[longitude, latitude]`, as GeoJSON.
    typealias LonLat = [Double]

    /// One ring, closed here (the first corner again at the end), as GeoJSON wants it.
    struct Polygon: Encodable, Equatable {
        let type = "Polygon"
        let coordinates: [[LonLat]]
        init(ring: [LonLat]) {
            var closed = ring
            if let first = ring.first, ring.last != first { closed.append(first) }
            coordinates = [closed]
        }
    }
    struct CreateBody: Encodable { let kind: String; let geometry: Polygon }
    struct ReshapeBody: Encodable { let geometry: Polygon }
    struct KindBody: Encodable { let kind: String }
}

struct ParcelLandscapeFeatures: Decodable, Equatable, Sendable {
    struct Span: Decodable, Equatable, Sendable { let from: String; let to: String }
    let parcelId: String
    let scannedAt: String?
    let scanPending: Bool
    let features: [LandscapeFeature]
    let woodlandM2: Double
    let noCutting: Span
}

struct LandscapeFeature: Decodable, Equatable, Identifiable, Sendable {
    enum Kind: String, LenientDecodable, Sendable {
        case singleTree = "SINGLE_TREE", treeRow = "TREE_ROW", treeGroup = "TREE_GROUP", hedgerow = "HEDGEROW"
        /// Not a ДЗЕС 8 feature: an area that stays green while the field is
        /// bare — possible low scrub to check (agri-saas #3584).
        case lowScrub = "LOW_SCRUB"
        /// A part of the field over 1 ha green while the rest is bare —
        /// another crop, a meadow or an unused part (owner 2026-12-19).
        case greenPart = "GREEN_PART"
        case other
        static var unknownCase: Self { .other }
    }

    let id: String
    let kind: Kind
    /// `SUGGESTED` | `CONFIRMED`, kept raw.
    let status: String
    let geometry: ParcelGeometry?
    let areaM2: Double
    let lengthM: Double
    let widthM: Double
    let maxHeightM: Double
    let imageryDate: String?
    /// `meta-chm-v1`, `sentinel2-ndvi-v1`, or `farmer` once drawn or redrawn
    /// by hand; nil from a server before it was sent.
    var source: String? = nil
    /// The 12-month Sentinel-2 check (agri-saas #3583); nil until a summer
    /// of NDVI is stored, or from a server before it.
    let satelliteCheck: SatelliteCheck?

    enum SatelliteCheck: String, LenientDecodable, Sendable {
        case present = "PRESENT", clearedSuspect = "CLEARED_SUSPECT", tooSmall = "TOO_SMALL", noData = "NO_DATA", other
        static var unknownCase: Self { .other }
    }

    var isConfirmed: Bool { status == "CONFIRMED" }

    /// Drawn by hand: no measured height, so its size is said without one.
    var isDrawn: Bool { source == "farmer" && maxHeightM == 0 }

    /// The ДЗЕС 8б kinds a farmer may draw or switch to; never the sweep's.
    static let farmerKinds: [Kind] = [.singleTree, .treeRow, .treeGroup, .hedgerow]
}
