import Foundation

/// «Какво важи» — which land rules apply to a parcel (agri-saas roadmap
/// step 4, #3521): the nitrate-zone, water and slope answers combined on the
/// SERVER. The phone only words them.
enum LandRulesAPI {
    /// The parcel's id in the path, as its other routes take it, and no query.
    static func path(_ parcelID: String) -> String {
        "\(FarmPath.root)/agro/parcels/\(URLEscape.segment(parcelID))/land-rules"
    }

    static func decode(from data: Data) async throws -> LandRules {
        try await APIClient.shared.decode(data, as: LandRules.self)
    }
}

struct LandRules: Decodable, Equatable, Sendable {
    /// `unknown` is never "does not apply": an input is missing.
    enum Applies: String, LenientDecodable, Sendable {
        case yes, no, unknown
        static var unknownCase: Self { .unknown }
    }

    enum ZoneBasis: String, LenientDecodable, Sendable {
        case map
        case mapPartial = "map-partial"
        case statement
        case unknown
        static var unknownCase: Self { .unknown }
    }

    enum NitrogenRule: String, LenientDecodable, Sendable {
        case standard
        case antiErosion = "anti-erosion"
        case antiErosionSubsurface = "anti-erosion-subsurface"
        case specialistScheme = "specialist-scheme"
        case other
        static var unknownCase: Self { .other }
    }

    struct WaterStrip: Decodable, Equatable, Sendable {
        let applies: Applies
        let metres: Double?
        let areaHa: Double?
        let noSprayMetres: Double?
        let assumedInZone: Bool
        /// `water` | `slope`, kept raw.
        let pending: [String]
        let lowConfidenceSlope: Bool
    }

    struct SlopeTillage: Decodable, Equatable, Sendable {
        let applies: Applies
    }

    struct NitrogenSlope: Decodable, Equatable, Sendable {
        let applies: Applies
        let rule: NitrogenRule?
    }

    struct NitrogenCeiling: Decodable, Equatable, Sendable {
        let applies: Applies
        let kgPerDecare: Double
    }

    struct Inputs: Decodable, Equatable, Sendable {
        struct Slope: Decodable, Equatable, Sendable {
            let medianDeg: Double?
            let medianPct: Double?
            let lowConfidence: Bool
        }
        let slope: Slope
    }

    struct Attribution: Decodable, Equatable, Sendable {
        let osm: Bool
        let copernicus: String?
    }

    let inZone: Applies
    let zoneBasis: ZoneBasis
    let waterStrip: WaterStrip
    let slopeTillage: SlopeTillage
    let nitrogenSlope: NitrogenSlope
    let nitrogenCeiling: NitrogenCeiling
    let rulesAsOf: String
    let inputs: Inputs
    let attribution: Attribution
}
