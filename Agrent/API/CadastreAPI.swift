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
    /// The most a partial search sends (agri-saas `PARTIAL_SEARCH_MAX`);
    /// `truncated` says when there were more.
    static let partialMax = 50

    /// `GET …/cadastre/parcels/lookup?ids=a,b,c`: each number escaped as a
    /// query value, the commas between them left as the server splits them.
    static func lookupPath(ids: [String]) -> String {
        "\(FarmPath.root)/cadastre/parcels/lookup?ids=\(ids.map(URLEscape.queryValue).joined(separator: ","))"
    }

    static func lookup(_ ids: [String]) async throws -> CadastreLookup {
        try await APIClient.shared.get(lookupPath(ids: ids), as: CadastreLookup.self)
    }

    /// `GET …/cadastre/parcels/search?q=`: every parcel whose number STARTS
    /// WITH `q`, the first fifty (agri-saas #3424; owner, 2026-12-07).
    static func searchPath(_ prefix: String) -> String {
        "\(FarmPath.root)/cadastre/parcels/search?q=\(URLEscape.queryValue(prefix))"
    }

    static func search(_ prefix: String) async throws -> CadastrePrefixAnswer {
        try await APIClient.shared.get(searchPath(prefix), as: CadastrePrefixAnswer.self)
    }

    /// The most settlements one местност search reads (agri-saas
    /// `LOCALITY_MAX_SETTLEMENTS`).
    static let localityMaxSettlements = 10

    /// `GET …/cadastre/parcels/by-locality?q=&ekatte=a,b`: the имоти of every
    /// местност whose name CONTAINS `q`, in the named settlements — the
    /// phone sends its fields' (agri-saas #3666; owner, 2026-12-21).
    static func localityPath(_ phrase: String, ekattes: [String]) -> String {
        "\(FarmPath.root)/cadastre/parcels/by-locality?q=\(URLEscape.queryValue(phrase))&ekatte=\(ekattes.joined(separator: ","))"
    }

    static func byLocality(_ phrase: String, ekattes: [String]) async throws -> CadastreLocalityAnswer {
        try await APIClient.shared.get(localityPath(phrase, ekattes: ekattes), as: CadastreLocalityAnswer.self)
    }

    /// `GET …/locations/{id}/parcels/{parcelId}/cadastre`: the имоти inside
    /// one of the farm's fields (agri-saas #3424).
    static func fieldPath(locationID: String, parcelID: String) -> String {
        "\(LocationsAPI.parcelPath(locationID: locationID, parcelID: parcelID))/cadastre"
    }

    /// `POST …/cadastre/parcels/within`: the имоти inside a physical block
    /// (ФБ) on the orthophoto map, the farm's or anyone's (agri-saas #3459).
    static var withinPath: String { "\(FarmPath.root)/cadastre/parcels/within" }

    static func within(_ block: OrthoBlock) async throws -> CadastrePrefixAnswer {
        try await APIClient.shared.post(withinPath, body: WithinBody(block: block), as: CadastrePrefixAnswer.self)
    }

    /// The имоти in a piece of the map (#806, «Имоти тук»): the same route,
    /// with an outline the phone drew and no ФБ to hint at the settlement.
    static func within(area: CadastreArea) async throws -> CadastrePrefixAnswer {
        try await APIClient.shared.post(withinPath, body: WithinBody(area: area), as: CadastrePrefixAnswer.self)
    }

    /// The outline, and the ФБ's number when it is a ФБ's — that names the
    /// settlement the server tries first. Without one the key is left out.
    struct WithinBody: Encodable {
        struct Shape: Encodable {
            let type = "MultiPolygon"
            let coordinates: [[[[Double]]]]
        }
        let geometry: Shape
        let block: String?

        init(block: OrthoBlock) {
            geometry = Shape(coordinates: block.polygons)
            self.block = block.id
        }

        init(area: CadastreArea) {
            geometry = Shape(coordinates: area.polygons)
            block = nil
        }
    }

    static func field(locationID: String, parcelID: String) async throws -> CadastrePrefixAnswer {
        try await APIClient.shared.get(fieldPath(locationID: locationID, parcelID: parcelID),
                                       as: CadastrePrefixAnswer.self)
    }
}

/// A square of the map to ask the cadastre about (#806; owner 2026-12-21):
/// the part on screen, centred where the map is centred and no wider than
/// the server reads (`maxHalfSpan`, under agri-saas `WITHIN_MAX_SPAN_DEG`
/// 0.05°). Drawn from the MAP, never from the phone's position: the owner's
/// choice, so the position still never leaves the phone — a farmer who wants
/// the имоти around them centres the map on themselves first.
struct CadastreArea: Equatable, Sendable {
    let latitude: Double
    let longitude: Double
    let halfLatitude: Double
    let halfLongitude: Double

    /// Half the widest side, in degrees: 0.044° across, against the server's
    /// 0.05°, so rounding never makes it «too large».
    static let maxHalfSpan = 0.022

    init(centre latitude: Double, _ longitude: Double, latitudeSpan: Double, longitudeSpan: Double) {
        self.latitude = latitude
        self.longitude = longitude
        halfLatitude = min(abs(latitudeSpan) / 2, Self.maxHalfSpan)
        halfLongitude = min(abs(longitudeSpan) / 2, Self.maxHalfSpan)
    }

    /// The visible area was wider than one search reads: only its middle
    /// was searched, and the screen says so.
    static func isCut(latitudeSpan: Double, longitudeSpan: Double) -> Bool {
        abs(latitudeSpan) / 2 > maxHalfSpan || abs(longitudeSpan) / 2 > maxHalfSpan
    }

    /// One closed ring, `[lon, lat]`, as GeoJSON orders a point.
    var polygons: [[[[Double]]]] {
        let s = latitude - halfLatitude, n = latitude + halfLatitude
        let w = longitude - halfLongitude, e = longitude + halfLongitude
        return [[[[w, s], [e, s], [e, n], [w, n], [w, s]]]]
    }
}

/// What the server said for a partial number, or for a field's имоти: ONE
/// settlement's answer (agri-saas #3424).
///
/// Read leniently, as the lookup is: an odd feature costs that feature, and
/// a state this app does not know reads as «did not answer» — never as
/// «nothing there», which a farmer would believe.
struct CadastrePrefixAnswer: Decodable, Equatable, Sendable {
    enum State: String, Equatable, Sendable {
        /// Read: `parcels` is the whole answer, empty or not.
        case ok
        /// The settlement is being downloaded: ask again.
        case pending
        /// It could not be read this time.
        case unavailable
        /// КАИС has no such settlement, or the field names none.
        case noSettlement
    }

    let configured: Bool
    let state: State
    /// In the numbers' order, pieces of one parcel joined.
    let parcels: [CadastreParcel]
    /// The server sent the first fifty, and there were more.
    let truncated: Bool
    /// The server did not take `q` as the start of a number.
    let invalid: Bool
    let retryAfterSeconds: Int?

    private enum CodingKeys: String, CodingKey {
        case configured, state, features, truncated, invalid, retryAfterSeconds
    }

    init(configured: Bool = true, state: State = .ok, parcels: [CadastreParcel] = [],
         truncated: Bool = false, invalid: Bool = false, retryAfterSeconds: Int? = nil) {
        self.configured = configured
        self.state = state
        self.parcels = parcels
        self.truncated = truncated
        self.invalid = invalid
        self.retryAfterSeconds = retryAfterSeconds
    }

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        configured = (try? c.decodeIfPresent(Bool.self, forKey: .configured)) ?? true
        state = (try? c.decodeIfPresent(String.self, forKey: .state)).flatMap { $0.flatMap(State.init) } ?? .unavailable
        let features = (try? c.decodeIfPresent([LenientParcel].self, forKey: .features)) ?? []
        parcels = CadastreParcel.joined(features.compactMap(\.parcel))
        truncated = (try? c.decodeIfPresent(Bool.self, forKey: .truncated)) ?? false
        invalid = (try? c.decodeIfPresent(Bool.self, forKey: .invalid)) ?? false
        retryAfterSeconds = (try? c.decodeIfPresent(Int.self, forKey: .retryAfterSeconds)) ?? nil
    }
}

/// A местност search's answer: the settlements' answer as for a partial
/// number, and the местности that matched, as КАИС publishes them.
struct CadastreLocalityAnswer: Decodable, Equatable, Sendable {
    let answer: CadastrePrefixAnswer
    let localities: [String]

    private enum CodingKeys: String, CodingKey { case localities }

    init(answer: CadastrePrefixAnswer, localities: [String] = []) {
        self.answer = answer
        self.localities = localities
    }

    init(from decoder: any Decoder) throws {
        answer = try CadastrePrefixAnswer(from: decoder)
        let c = try decoder.container(keyedBy: CodingKeys.self)
        localities = (try? c.decodeIfPresent([String].self, forKey: .localities)) ?? []
    }
}

/// One feature, or nothing when it does not read.
private struct LenientParcel: Decodable {
    let parcel: CadastreParcel?
    init(from decoder: any Decoder) throws { parcel = try? CadastreParcel(from: decoder) }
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

    /// Each parcel once, in first-appearance order: the pieces of a parcel
    /// stored as several rows joined into one MultiPolygon, as
    /// `NationalAnswer` joins the lookup's.
    static func joined(_ pieces: [CadastreParcel]) -> [CadastreParcel] {
        var out: [CadastreParcel] = []
        for piece in pieces {
            guard let at = out.firstIndex(where: { $0.upi == piece.upi }) else {
                out.append(piece)
                continue
            }
            let whole = out[at]
            out[at] = CadastreParcel(
                upi: whole.upi, ekatte: whole.ekatte ?? piece.ekatte, usage: whole.usage ?? piece.usage,
                geometry: ParcelGeometry(type: "MultiPolygon",
                                         coordinates: whole.geometry.coordinates + piece.geometry.coordinates))
        }
        return out
    }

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
