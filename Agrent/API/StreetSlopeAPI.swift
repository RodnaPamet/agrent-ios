import Foundation

/// «Наклон на улица» (agri-saas #3597; owner 2026-12-18): a street anywhere in
/// the world, found through OpenStreetMap, and how steep it is ALONG its
/// length, in % and degrees, from the Copernicus elevation model.
///
/// The search is sent when the user presses «Търси», never per keystroke:
/// OpenStreetMap's search does not allow search-as-you-type, and the whole
/// server shares one search a second (a busy moment answers GEOCODER_BUSY).
enum StreetSlopeAPI {
    static func searchPath(_ query: String) -> String {
        "\(FarmPath.root)/terrain/streets?q=\(URLEscape.queryValue(query))&lang=bg"
    }

    static func slopePath(_ osmID: String) -> String {
        "\(FarmPath.root)/terrain/streets/\(URLEscape.segment(osmID))/slope?lang=bg"
    }

    static func search(_ query: String) async throws -> StreetSearch {
        try await APIClient.shared.get(searchPath(query), as: StreetSearch.self)
    }

    static func slope(_ osmID: String) async throws -> StreetSlope {
        try await APIClient.shared.get(slopePath(osmID), as: StreetSlope.self)
    }

    static func decode<T: Decodable & Sendable>(_ data: Data, as type: T.Type) async throws -> T {
        try await APIClient.shared.decode(data, as: type)
    }

    /// The server's code for "the shared street search is busy — try again".
    static let busyCode = "GEOCODER_BUSY"
}

struct StreetSearch: Decodable, Equatable, Sendable {
    struct Street: Decodable, Equatable, Identifiable, Sendable {
        let osmId: String
        let name: String
        let place: String
        var id: String { osmId }
    }
    let streets: [StreetSearch.Street]
    let attribution: String
}

struct StreetSlope: Decodable, Equatable, Sendable {
    struct Grade: Decodable, Equatable, Sendable {
        let percent: Double
        let degrees: Double
    }
    struct Steepest: Decodable, Equatable, Sendable {
        let percent: Double
        let degrees: Double
        let fromM: Int
        let toM: Int
        /// `[lon, lat]` pairs.
        let line: [[Double]]
    }

    let osmId: String
    let name: String
    let place: String
    /// Every part of the street, `[lon, lat]` pairs.
    let lines: [[[Double]]]
    let stretchM: Int
    /// False when there is no elevation data here; only the street is known.
    let available: Bool
    let lengthM: Int?
    let startElevationM: Int?
    let endElevationM: Int?
    let climbM: Int?
    let descentM: Int?
    let overall: Grade?
    let steepest: Steepest?

    /// The OSM page for the street, to check it on the ground's own map.
    var osmURL: URL? {
        let kind = osmId.hasPrefix("R") ? "relation" : "way"
        return URL(string: "https://www.openstreetmap.org/\(kind)/\(osmId.dropFirst())")
    }
}
