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
}
