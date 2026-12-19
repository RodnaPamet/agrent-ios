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
        /// Of a 50 m strip, the grassed part (5 m); РД 09-792/2025. Absent from
        /// a server before it.
        let grassedMetres: Double?
        let assumedInZone: Bool
        /// `water` | `slope`, kept raw.
        let pending: [String]
        let lowConfidenceSlope: Bool
        /// The wider strip owed with the liquid fraction of manure (flat
        /// ground only); nil when it would be no wider, or from an older server.
        let liquidFraction: LiquidFraction?
    }

    struct LiquidFraction: Decodable, Equatable, Sendable {
        let metres: Double
        let areaHa: Double?
    }

    /// `MM-DD`, inclusive; the span crosses the new year.
    struct DayMonthSpan: Decodable, Equatable, Sendable {
        let from: String
        let to: String
    }

    /// The programme's winter ban on nitrogen (I.1), inside a zone only.
    struct WinterBan: Decodable, Equatable, Sendable {
        struct Exception: Decodable, Equatable, Sendable {
            /// `autumn-crops` | `bare-for-sowing` | `new-orchards`, kept raw.
            let id: String
            let from: String
            let to: String
        }
        let applies: Applies
        /// `south` | `north`; nil when the half is not known — give both dates.
        let half: String?
        let south: DayMonthSpan
        let north: DayMonthSpan
        let exceptions: [Exception]
    }

    struct SlopeTillage: Decodable, Equatable, Sendable {
        let applies: Applies
    }

    struct NitrogenSlope: Decodable, Equatable, Sendable {
        let applies: Applies
        let rule: NitrogenRule?
    }

    /// ЗИУ 2.12 (РД 09-792/2025): over 10% in a zone, mineral nitrogen above
    /// `maxKgPerDecare` in two parts.
    struct NitrogenSplit: Decodable, Equatable, Sendable {
        let applies: Applies
        let maxKgPerDecare: Double
        let preSowingShare: Double
    }

    struct NitrogenCeiling: Decodable, Equatable, Sendable {
        let applies: Applies
        let kgPerDecare: Double
    }

    struct Inputs: Decodable, Equatable, Sendable {
        struct Slope: Decodable, Equatable, Sendable {
            /// `elevation-pending` fills in by itself once the daily tile job
            /// has run; kept raw.
            let unknownReason: String?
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
    /// Absent from a server before РД 09-792/2025 was read.
    let nitrogenSplit: NitrogenSplit?
    /// Optional: a server before agri-saas #3547 does not send it.
    let nitrogenWinterBan: WinterBan?
    let rulesAsOf: String
    let inputs: Inputs
    let attribution: Attribution
}
