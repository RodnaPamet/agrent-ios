import Foundation

/// How steep a parcel is (agri-saas #3539), from the Copernicus elevation
/// model held on the server. Shown as a label INSIDE the field on the parcel's
/// map, with the rest behind its «i» (owner, 2026-12-18).
enum ParcelSlopeAPI {
    /// The parcel's id in the path, as its other routes take it, and no query.
    static func path(_ parcelID: String) -> String {
        "\(FarmPath.root)/agro/parcels/\(URLEscape.segment(parcelID))/slope"
    }

    static func decode(from data: Data) async throws -> ParcelSlope {
        try await APIClient.shared.decode(data, as: ParcelSlope.self)
    }
}

struct ParcelSlope: Decodable, Equatable, Sendable {
    struct Bands: Decodable, Equatable, Sendable {
        struct Degrees: Decodable, Equatable, Sendable {
            let under3: Double, from3to6: Double, from6to12: Double, over12: Double
        }
        struct Percent: Decodable, Equatable, Sendable {
            let upTo5: Double, from5to10: Double, over10: Double
        }
        let degrees: Degrees
        let percent: Percent
    }

    struct Point: Decodable, Equatable, Sendable {
        let lon: Double
        let lat: Double
    }

    /// `measured` | `unknown`, kept raw.
    let status: String
    /// `no-outline` | `elevation-pending` | `no-elevation`, kept raw.
    let unknownReason: String?
    let meanDeg: Double?
    let medianDeg: Double?
    let p90Deg: Double?
    let meanPct: Double?
    let medianPct: Double?
    let bands: Bands?
    let pixels: Int?
    let pixelM: Double?
    let lowConfidence: Bool
    let attribution: String
    /// Where the label goes: the centre of the largest circle inside the
    /// outline, so it is inside even an L-shaped field. Optional: a server
    /// before agri-saas #3539's follow-up does not send it.
    let labelPoint: Point?

    var isMeasured: Bool { status == "measured" && medianPct != nil && medianDeg != nil }
}
