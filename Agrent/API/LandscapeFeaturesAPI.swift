import Foundation

/// A parcel's ДЗЕС 8б landscape features (agri-saas #3575/#3576): single
/// trees, tree rows, tree groups and hedges detected from Meta's canopy map,
/// which the farmer confirms or deletes here (owner 2026-12-18: redrawing is
/// web-only).
enum LandscapeFeaturesAPI {
    static func path(_ parcelID: String) -> String {
        "\(FarmPath.root)/agro/parcels/\(URLEscape.segment(parcelID))/landscape-features"
    }

    static func featurePath(_ featureID: String) -> String {
        "\(FarmPath.root)/agro/landscape-features/\(URLEscape.segment(featureID))"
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
    /// The 12-month Sentinel-2 check (agri-saas #3583); nil until a summer
    /// of NDVI is stored, or from a server before it.
    let satelliteCheck: SatelliteCheck?

    enum SatelliteCheck: String, LenientDecodable, Sendable {
        case present = "PRESENT", clearedSuspect = "CLEARED_SUSPECT", tooSmall = "TOO_SMALL", noData = "NO_DATA", other
        static var unknownCase: Self { .other }
    }

    var isConfirmed: Bool { status == "CONFIRMED" }
}
