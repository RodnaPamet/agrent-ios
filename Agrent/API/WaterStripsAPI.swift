import Foundation

/// The surface water near a parcel and the no-fertiliser strips along it
/// (agri-saas roadmap step 2, #3521): the cadastre's water parcels first, then
/// OpenStreetMap, measured on the SERVER. The phone only words the answer.
enum WaterStripsAPI {
    /// The parcel's id in the path, as its other routes take it, and no query.
    static func path(_ parcelID: String) -> String {
        "\(FarmPath.root)/agro/parcels/\(URLEscape.segment(parcelID))/water-strips"
    }

    static func decode(from data: Data) async throws -> WaterStrips {
        try await APIClient.shared.decode(data, as: WaterStrips.self)
    }
}

struct WaterStrips: Decodable, Equatable, Sendable {
    enum Status: String, LenientDecodable, Sendable {
        case measured, unknown
        static var unknownCase: Self { .unknown }
    }

    enum UnknownReason: String, LenientDecodable, Sendable {
        case noOutline = "no-outline"
        case invalidOutline = "invalid-outline"
        case other
        static var unknownCase: Self { .other }
    }

    /// One vocabulary for the cadastre and OSM, so a kind is worded once.
    enum Kind: String, LenientDecodable, Sendable {
        case river, stream, lake, reservoir, pond, fishpond, canal
        case irrigationCanal = "irrigation-canal"
        case drainageCanal = "drainage-canal"
        case drain, swamp, wetland, spring, facility, ravine, other
        static var unknownCase: Self { .other }
    }

    enum Source: String, LenientDecodable, Sendable {
        case kkkr, osm, other
        static var unknownCase: Self { .other }
    }

    struct Nearby: Decodable, Equatable, Sendable {
        let source: Source
        let kind: Kind
        let name: String?
        let distanceM: Double
    }

    struct Strip: Decodable, Equatable, Sendable {
        let metres: Int
        let areaHa: Double
    }

    struct Sources: Decodable, Equatable, Sendable {
        /// `checked` | `not-indexed` | `no-settlement`, kept raw: only `checked` is read.
        let cadastre: String
        /// `checked` | `not-loaded`.
        let osm: String
    }

    let status: Status
    let unknownReason: UnknownReason?
    let nearest: [Nearby]
    let strips: [Strip]
    let sources: Sources
    let osmAttribution: Bool
}
