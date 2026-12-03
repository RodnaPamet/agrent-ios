import Foundation

/// Any parcel in Bulgaria by its cadastral number (#711, owner 2026-12-03):
/// the national cadastre (АГКК) through agri-saas (#3307), for the numbers
/// the farm does not have.
///
/// ── A read, online only, never kept ──
///
/// A search, not a record: nothing is cached, so an answer can never be
/// replayed as if it were current, and with no signal the screen says the
/// cadastre was not asked rather than that a number does not exist. A
/// MECHANISATOR is never sent here: the server refuses the route to that
/// role, so the map searches only their farm.
///
/// ── «Still loading» is an answer too (agri-saas #3310) ──
///
/// The server looks a number up in the official КАИС open data, one
/// settlement's archive at a time. The first number of a settlement it has
/// not read yet comes back in `pending`, with `retryAfterSeconds`, while that
/// archive downloads in the background; the store asks again for those
/// numbers only (`CadastreSearchStore.checkCadastre`). A pending number is
/// still being checked: never «не е намерен».
///
/// ── «Not found» only when the cadastre said so ──
///
/// The server answers 200 whether or not the cadastre answered it, and says
/// which: `configured` is false where no cadastre is set up, `unavailable`
/// is true when it did not answer. Neither may read as «не е намерен» — a
/// farmer would then believe a real parcel does not exist. So a number is
/// called not found only when `notFound` names it and the cadastre was
/// there to say so (`CadastreOutcome`).
enum CadastreAPI {
    /// The most numbers one call takes (agri-saas #3307, 400
    /// `CADASTRE_TOO_MANY_IDS` past it). More are asked in turns.
    static let maxNumbers = 20

    /// `GET …/cadastre/parcels/lookup?ids=a,b,c`: each number escaped as a
    /// query value, the commas between them left as the server splits them.
    static func lookupPath(ids: [String]) -> String {
        "\(FarmPath.root)/cadastre/parcels/lookup?ids=\(ids.map(URLEscape.queryValue).joined(separator: ","))"
    }

    static func lookup(_ ids: [String]) async throws -> CadastreLookup {
        try await APIClient.shared.get(lookupPath(ids: ids), as: CadastreLookup.self)
    }
}

/// `GET …/cadastre/parcels/lookup`: the parcels found, the numbers the
/// cadastre does not have, the numbers it would not take, and whether it
/// could answer at all.
///
/// Read leniently: one odd feature costs that feature, and a flag that does
/// not read is taken as the plain case — configured, answering. A number the
/// answer then names nowhere is still never called not found: it is one the
/// cadastre was not heard on (`CadastreOutcome`).
struct CadastreLookup: Decodable, Equatable, Sendable {
    /// False: the server has no cadastre to ask.
    let configured: Bool
    /// True: the cadastre did not answer this time.
    let unavailable: Bool
    let parcels: [CadastreParcel]
    /// Numbers the cadastre answered for and does not have.
    let notFound: [String]
    /// Numbers the server would not take as cadastral numbers.
    let invalid: [String]
    /// Numbers whose settlement is still being read: ask again for them.
    let pending: [String]
    /// When to ask again for `pending`, in seconds; nil when nothing waits.
    let retryAfterSeconds: Int?

    private enum CodingKeys: String, CodingKey {
        case configured, unavailable, features, notFound, invalid, pending, retryAfterSeconds
    }

    init(configured: Bool = true, unavailable: Bool = false, parcels: [CadastreParcel] = [],
         notFound: [String] = [], invalid: [String] = [], pending: [String] = [], retryAfterSeconds: Int? = nil) {
        self.configured = configured
        self.unavailable = unavailable
        self.parcels = parcels
        self.notFound = notFound
        self.invalid = invalid
        self.pending = pending
        self.retryAfterSeconds = retryAfterSeconds
    }

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        configured = (try? c.decodeIfPresent(Bool.self, forKey: .configured)) ?? true
        unavailable = (try? c.decodeIfPresent(Bool.self, forKey: .unavailable)) ?? false
        let features = (try? c.decodeIfPresent([Lenient].self, forKey: .features)) ?? []
        parcels = features.compactMap(\.parcel)
        notFound = (try? c.decodeIfPresent([String].self, forKey: .notFound)) ?? []
        invalid = (try? c.decodeIfPresent([String].self, forKey: .invalid)) ?? []
        pending = (try? c.decodeIfPresent([String].self, forKey: .pending)) ?? []
        retryAfterSeconds = (try? c.decodeIfPresent(Int.self, forKey: .retryAfterSeconds)) ?? nil
    }

    /// Whether the cadastre was there to answer: only then is a number it
    /// did not return one it does not have.
    var answered: Bool { configured && !unavailable }

    private struct Lenient: Decodable {
        let parcel: CadastreParcel?
        init(from decoder: any Decoder) throws { parcel = try? CadastreParcel(from: decoder) }
    }
}

/// One parcel from the national cadastre: its number, its settlement, and
/// its outline in WGS84.
struct CadastreParcel: Decodable, Equatable, Sendable {
    /// The cadastral number, «ЕКАТТЕ.масив.имот», as the cadastre writes it.
    let upi: String
    let ekatte: String?
    /// The cadastre's use of the land (`nusetype`), as sent. Kept, not shown:
    /// what its values look like has not been measured.
    let usage: String?
    /// A MultiPolygon, with a Polygon read as one, so the map draws it with
    /// the parcels' own code.
    let geometry: ParcelGeometry

    private enum Keys: String, CodingKey { case properties, geometry }
    private enum PropertyKeys: String, CodingKey { case upi, ekatte, nusetype }
    private enum GeometryKeys: String, CodingKey { case type, coordinates }

    init(upi: String, ekatte: String? = nil, usage: String? = nil, geometry: ParcelGeometry) {
        self.upi = upi
        self.ekatte = ekatte
        self.usage = usage
        self.geometry = geometry
    }

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: Keys.self)
        let properties = try c.nestedContainer(keyedBy: PropertyKeys.self, forKey: .properties)
        guard let upi = try properties.decode(String.self, forKey: .upi).recorded else {
            throw DecodingError.dataCorruptedError(forKey: .upi, in: properties, debugDescription: "no number")
        }
        self.upi = CadastreQuery.compact(upi)
        ekatte = (try? properties.decodeIfPresent(String.self, forKey: .ekatte))?.recorded
        usage = (try? properties.decodeIfPresent(String.self, forKey: .nusetype))?.recorded
        let shape = try c.nestedContainer(keyedBy: GeometryKeys.self, forKey: .geometry)
        switch try shape.decode(String.self, forKey: .type) {
        case "MultiPolygon":
            geometry = ParcelGeometry(type: "MultiPolygon",
                                      coordinates: try shape.decode([[[[Double]]]].self, forKey: .coordinates))
        case "Polygon":
            geometry = ParcelGeometry(type: "MultiPolygon",
                                      coordinates: [try shape.decode([[[Double]]].self, forKey: .coordinates)])
        default:
            throw DecodingError.dataCorruptedError(forKey: .type, in: shape, debugDescription: "not a polygon")
        }
    }
}
