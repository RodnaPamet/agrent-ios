import Foundation

/// Whether a parcel is in a nitrate vulnerable zone (agri-saas #3525),
/// computed on the SERVER from the parcel's outline against МОСВ's official
/// boundary. The phone only words the answer, so it cannot disagree with the
/// web about one field.
enum NitrateZoneAPI {
    /// The parcel's id in the path, as its other routes take it, and no query.
    static func path(_ parcelID: String) -> String {
        "\(FarmPath.root)/agro/parcels/\(URLEscape.segment(parcelID))/nitrate-zone"
    }

    static func decode(from data: Data) async throws -> NitrateZoneCoverage {
        try await APIClient.shared.decode(data, as: NitrateZoneCoverage.self)
    }

    /// The farmer's own statement: in a zone, not, or `nil` to withdraw it.
    /// Answers with the coverage as it now reads.
    static func declare(parcelID: String, inZone: Bool?) async throws -> NitrateZoneCoverage {
        let data = try await APIClient.shared.putReturningData(path(parcelID), body: DeclareBody(inZone: inZone))
        return try await decode(from: data)
    }

    /// `inZone` is REQUIRED by the server, `null` included: a missing key is
    /// refused rather than read as "withdraw". The synthesised encoder would
    /// drop a nil, so this writes it.
    struct DeclareBody: Encodable {
        let inZone: Bool?
        private enum CodingKeys: String, CodingKey { case inZone }
        func encode(to encoder: Encoder) throws {
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode(inZone, forKey: .inZone)
        }
    }
}

struct NitrateZoneCoverage: Decodable, Equatable, Sendable {
    enum Status: String, LenientDecodable, Sendable {
        case inside, outside, partial, unknown
        static var unknownCase: Self { .unknown }
    }

    enum UnknownReason: String, LenientDecodable, Sendable {
        case noOutline = "no-outline"
        case invalidOutline = "invalid-outline"
        case noZoneData = "no-zone-data"
        case other
        static var unknownCase: Self { .other }
    }

    struct Designation: Decodable, Equatable, Sendable {
        let orderRef: String
        let validUntil: Date?
        let expired: Bool
    }

    struct Declaration: Decodable, Equatable, Sendable {
        let inZone: Bool
        let declaredAt: Date?
    }

    let status: Status
    let unknownReason: UnknownReason?
    let nearBoundary: Bool
    let outlineRepaired: Bool
    let insideAreaHa: Double?
    let insideShare: Double?
    let zoneNames: [String]
    let designation: Designation?
    let declaration: Declaration?
    /// The part of the parcel inside the zone, for a partial or near-boundary
    /// answer (agri-saas #3529); nil otherwise.
    let insideGeometry: ParcelGeometry?

    /// What the map draws: the part in a zone, for EVERY parcel that has one —
    /// wholly inside, split, or a sliver at the line (owner, 2026-12-18).
    /// Drawing only split parcels made a 99%-inside field orange and its
    /// 100%-inside neighbour plain. A server before agri-saas #3571 sends no
    /// shape for `inside`, which draws nothing, as before.
    var overlay: ParcelGeometry? {
        status == .inside || status == .partial || nearBoundary ? insideGeometry : nil
    }

    private enum CodingKeys: String, CodingKey {
        case status, unknownReason, nearBoundary, outlineRepaired, insideAreaHa, insideShare,
             zoneNames, designation, declaration, insideGeometry
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        status = try c.decode(Status.self, forKey: .status)
        unknownReason = try c.decodeIfPresent(UnknownReason.self, forKey: .unknownReason)
        nearBoundary = try c.decode(Bool.self, forKey: .nearBoundary)
        outlineRepaired = try c.decode(Bool.self, forKey: .outlineRepaired)
        insideAreaHa = try c.decodeIfPresent(Double.self, forKey: .insideAreaHa)
        insideShare = try c.decodeIfPresent(Double.self, forKey: .insideShare)
        zoneNames = try c.decode([String].self, forKey: .zoneNames)
        designation = try c.decodeIfPresent(Designation.self, forKey: .designation)
        declaration = try c.decodeIfPresent(Declaration.self, forKey: .declaration)
        // Never fails the answer: a shape this build cannot read only means
        // nothing is drawn, and the words still say what is known.
        insideGeometry = (try? c.decodeIfPresent(ZoneArea.self, forKey: .insideGeometry))??.geometry
    }

    /// The server sends a `Polygon` or a `MultiPolygon`; the map's
    /// `ParcelGeometry` is MultiPolygon-shaped (four deep), so a Polygon is
    /// wrapped as a MultiPolygon of one.
    private struct ZoneArea: Decodable {
        let geometry: ParcelGeometry

        private enum Keys: String, CodingKey { case type, coordinates }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: Keys.self)
            let type = try c.decode(String.self, forKey: .type)
            switch type {
            case "Polygon":
                let rings = try c.decode([[[Double]]].self, forKey: .coordinates)
                geometry = ParcelGeometry(type: "MultiPolygon", coordinates: [rings])
            case "MultiPolygon":
                geometry = ParcelGeometry(type: type, coordinates: try c.decode([[[[Double]]]].self, forKey: .coordinates))
            default:
                throw DecodingError.dataCorruptedError(forKey: .type, in: c, debugDescription: "not an area: \(type)")
            }
        }
    }
}
