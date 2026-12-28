import Foundation

/// The cross-tenant grain marketplace.
///
/// Modelled from bytes captured off the live wire on 2026-09-21, scrubbed of
/// identifiers and committed as `Tests/Fixtures/exchange-*.json`. Unlike the
/// calculator, this endpoint HAS production data, so the shapes below were
/// observed rather than described.
///
/// THREE THINGS THE WIRE SAID THAT THE WRITTEN CONTRACT DID NOT:
///
/// 1. The path is `/api/t/{slug}/exchange/...`. The roadmap's
///    `/api/exchange/listings` returns 404 — measured, both tried.
///
/// 2. DECIMALS ARRIVE AS STRINGS. `quantityTonnes: "250"`,
///    `pricePerTonne: "51.13"` — Prisma `Decimal` serialises as a JSON string,
///    not a number. Typing either as `Double` fails the WHOLE payload. They
///    are kept as the strings they are, with `Decimal` parsed on demand:
///    `Decimal(string:)` is exact where `Double` would introduce binary
///    rounding into a price.
///
/// 3. THE TWO ENDPOINTS DISAGREE ON ENVELOPE. `listings` answers
///    `{ rows, nextCursor }`; `my-listings` answers a BARE ARRAY, and its rows
///    carry an extra `inquiries` field. Same domain, two shapes — the
///    journal's situation again.
///
/// TENANT SCOPING IS NOT WHAT THE URL SUGGESTS. The slug in the path is for
/// auth and context only. `ExchangeListing` is a GLOBAL table with no
/// tenantId and no RLS, by design: cross-tenant readability is the product,
/// and `description`/`sellerDisplayName` are sanitised public plaintext.
/// `isOwn` is the only thing distinguishing your rows. Inquiries are the
/// opposite — RLS-protected, private between buyer and seller — so the two
/// must not share a UI that treats them alike.
struct ExchangeListing: Decodable, Equatable, Sendable, Identifiable {
    let id: String

    let side: ExchangeSide
    let kind: ExchangeKind
    let status: ExchangeListingStatus

    let commodity: String

    /// Strings on the wire. See the type header.
    let quantityTonnes: String?
    let pricePerTonne: String?
    let priceCurrency: String?

    let regionCode: String?
    let regionName: String?
    let lat: Double?
    let lon: Double?

    /// Public plaintext by design, and null when the seller set none.
    let description: String?
    let sellerDisplayName: String?

    let createdAt: Date
    let expiresAt: Date?

    /// The only marker separating your listings from every other tenant's.
    let isOwn: Bool

    /// The seller's farm page when the listing is published as the farm and
    /// the farm's page is public (P6.7, agri-saas #1922), else nil. Then
    /// `sellerDisplayName` is that farm's VERIFIED name, not typed text.
    ///
    /// Resolved by the server on every read, never stored: a farm that
    /// renames its address or takes its page down changes this on every
    /// listing at once. nil covers "never attributed" and "withdrawn since",
    /// and both mean there's no page to open. A `var` with a default so the
    /// tests' listings, written before it, stay as they were.
    var farmHandle: String? = nil

    /// Your own listing's values as stored, from «Моите обяви» (#478): what
    /// the pencil's form starts from. nil on the board, whose read has none,
    /// and nil before agri-saas #2543, which is what keeps the pencil off
    /// until the server can take an edit.
    var edit: ExchangeListingEdit? = nil

    /// Parsed with an EXPLICIT wire locale. `Decimal(string:)` without one
    /// is a hazard: the wire uses `.` regardless of the device, and a
    /// locale that groups with `.` reads "12.5" as 125 — a factor of ten,
    /// on a tonnage someone is pricing against.
    ///
    /// These are the canonical STRING decimals of this API. The exchange
    /// routes have no DTO, so their `Decimal` columns reach
    /// `JSON.stringify` raw; `grain/costs` maps through one and sends
    /// numbers. Same database type, two wire types, per route — see
    /// `WireDecimal`.
    var quantity: Decimal? { WireDecimal.parse(quantityTonnes) }
    var price: Decimal? { WireDecimal.parse(pricePerTonne) }

    /// The region as a person reads it: Bulgarian, from the code.
    ///
    /// `regionName` is the server's ENGLISH — see `BulgarianRegion` — and
    /// the board's rows and the listing's own page printed it as sent, so
    /// the screen that searches «по култура или регион» said «Pleven» and
    /// «Ruse» (A11yShots, 2026-10-08). The map was already reading the code.
    var region: String? { BulgarianRegion.name(code: regionCode, fallback: regionName) }

    var isActive: Bool { status == .active }
}

extension ExchangeListing {
    /// A row of «Моите обяви» as the listing's own screen shows it (#478).
    /// The same fields under the same names; the inquiries stay on the row,
    /// and `farmHandle` is not in the seller's own read, so the farm's page
    /// is not offered on your own listing — you are on it already.
    init(own: OwnExchangeListing) {
        self.init(
            id: own.id, side: own.side, kind: own.kind, status: own.status,
            commodity: own.commodity, quantityTonnes: own.quantityTonnes,
            pricePerTonne: own.pricePerTonne, priceCurrency: own.priceCurrency,
            regionCode: own.regionCode, regionName: own.regionName, lat: own.lat, lon: own.lon,
            description: own.description, sellerDisplayName: own.sellerDisplayName,
            createdAt: own.createdAt, expiresAt: own.expiresAt, isOwn: own.isOwn,
            edit: own.edit
        )
    }
}

/// A listing's editable values AS STORED, which is also exactly the body
/// `PUT /exchange/listings/{id}` takes (agri-saas #2543): a FULL replacement,
/// because five fields are nullable and a patch could not tell "leave the
/// description" from "clear it".
///
/// ── Two fields that are not what their neighbours look like ──
///
/// `sellerDisplayName` is the seller's TYPED alias. The listing's own
/// `sellerDisplayName` beside it is the resolved attribution — the farm's
/// verified name while `publishAsFarm` is on — and sending that back would
/// write the farm's name into the alias as typed text.
///
/// `updatedAt` is a precondition, not a value: it goes back VERBATIM, and
/// the server refuses with `LISTING_MODIFIED` once someone else has saved
/// since. Kept as the server's string so nothing here can reformat it.
struct ExchangeListingEdit: Decodable, Equatable, Sendable {
    let side: ExchangeSide
    let kind: ExchangeKind
    let commodity: String
    let quantityTonnes: WireDecimal
    let pricePerTonne: WireDecimal?
    let regionCode: String
    let description: String?
    let sellerDisplayName: String?
    let publishAsFarm: Bool?
    /// Private: revealed only to a buyer whose inquiry the seller accepts.
    let sellerContact: String?
    /// The server's instant, kept as sent so an untouched expiry goes back
    /// unchanged rather than moved to midnight.
    let expiresAt: String?
    let updatedAt: String
}

/// `GET /api/t/{slug}/exchange/listings` — envelope, paged.
struct ExchangeListingPage: Decodable, Equatable, Sendable {
    let rows: [ExchangeListing]
    let nextCursor: String?
}

/// `GET /api/t/{slug}/exchange/my-listings` — a BARE ARRAY of these, not an
/// envelope. The extra `inquiries` field is why this is a separate type
/// rather than a reuse of `ExchangeListing`.
struct OwnExchangeListing: Decodable, Equatable, Sendable, Identifiable {
    let id: String
    let side: ExchangeSide
    let kind: ExchangeKind
    let status: ExchangeListingStatus
    let commodity: String
    let quantityTonnes: String?
    let pricePerTonne: String?
    let priceCurrency: String?
    let regionCode: String?
    let regionName: String?
    let lat: Double?
    let lon: Double?
    let description: String?
    let sellerDisplayName: String?
    let createdAt: Date
    let expiresAt: Date?
    let isOwn: Bool
    /// The pencil's starting values (#478); nil before agri-saas #2543, or
    /// when the object does not decode, which then costs the pencil and
    /// never the row.
    let edit: ExchangeListingEdit?

    /// Decoded per element: one that does not match is dropped rather than
    /// failing the seller's whole listing page. The element shape is in the
    /// spec now (`ExchangeInquiry`); the tolerance stays because of what the
    /// page is for — a seller who cannot load it cannot withdraw a listing,
    /// which is why the route is deliberately not module-gated server-side.
    let inquiries: [ExchangeInquiry]
    /// False for the copy kept on the phone, which is written without them
    /// (`ExchangeAPI.withoutInquiries`): an empty list there means «not
    /// known», not «nobody asked».
    let inquiriesKnown: Bool

    /// Parsed with an EXPLICIT wire locale. `Decimal(string:)` without one
    /// is a hazard: the wire uses `.` regardless of the device, and a
    /// locale that groups with `.` reads "12.5" as 125 — a factor of ten,
    /// on a tonnage someone is pricing against.
    ///
    /// These are the canonical STRING decimals of this API. The exchange
    /// routes have no DTO, so their `Decimal` columns reach
    /// `JSON.stringify` raw; `grain/costs` maps through one and sends
    /// numbers. Same database type, two wire types, per route — see
    /// `WireDecimal`.
    var quantity: Decimal? { WireDecimal.parse(quantityTonnes) }
    var price: Decimal? { WireDecimal.parse(pricePerTonne) }

    private enum CodingKeys: String, CodingKey {
        case id, side, kind, status, commodity, quantityTonnes, pricePerTonne
        case priceCurrency, regionCode, regionName, lat, lon, description
        case sellerDisplayName, createdAt, expiresAt, isOwn, inquiries, edit
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        side = try c.decode(ExchangeSide.self, forKey: .side)
        kind = try c.decode(ExchangeKind.self, forKey: .kind)
        status = try c.decode(ExchangeListingStatus.self, forKey: .status)
        commodity = try c.decode(String.self, forKey: .commodity)
        quantityTonnes = try c.decodeIfPresent(String.self, forKey: .quantityTonnes)
        pricePerTonne = try c.decodeIfPresent(String.self, forKey: .pricePerTonne)
        priceCurrency = try c.decodeIfPresent(String.self, forKey: .priceCurrency)
        regionCode = try c.decodeIfPresent(String.self, forKey: .regionCode)
        regionName = try c.decodeIfPresent(String.self, forKey: .regionName)
        lat = try c.decodeIfPresent(Double.self, forKey: .lat)
        lon = try c.decodeIfPresent(Double.self, forKey: .lon)
        description = try c.decodeIfPresent(String.self, forKey: .description)
        sellerDisplayName = try c.decodeIfPresent(String.self, forKey: .sellerDisplayName)
        createdAt = try c.decode(Date.self, forKey: .createdAt)
        expiresAt = try c.decodeIfPresent(Date.self, forKey: .expiresAt)
        isOwn = try c.decode(Bool.self, forKey: .isOwn)
        edit = try? c.decodeIfPresent(ExchangeListingEdit.self, forKey: .edit)

        inquiriesKnown = c.contains(.inquiries)
        if var list = try? c.nestedUnkeyedContainer(forKey: .inquiries) {
            var found: [ExchangeInquiry] = []
            while !list.isAtEnd {
                if let item = try? list.decode(ExchangeInquiry.self) {
                    found.append(item)
                } else {
                    _ = try? list.decode(AnySkipped.self)
                }
            }
            inquiries = found
        } else {
            inquiries = []
        }
    }

    private struct AnySkipped: Decodable {}
}

/// Private buyer↔seller message. RLS-protected on `inquirerTenantId`, with a
/// disjunctive policy because an inquiry has two legitimate parties: the
/// inquirer, or the seller resolved through the listing.
///
/// CONTACT DETAILS ARE WITHHELD BY THE PROJECTION, not hidden by the client.
/// `contactSharedAt` is the enforcement point: while it is null neither
/// party's contact is sent at all, so a PENDING or DECLINED inquiry leaks
/// nothing. The absence of a contact field is the product working — never
/// render a placeholder implying one exists.
///
/// ── As the spec has it now ──
///
/// This was modelled with every field optional while the shape was
/// UNOBSERVED — every `inquiries` array on the wire was empty. The spec now
/// documents `ExchangeInquiry` in full (agrent-ios#182): `id`, `message`,
/// `status` and `createdAt` required, `contactSharedAt` nullable. So those
/// four are required here; `status` stays lenient, so a new status costs a
/// label, not the row. `quantityTonnes` and `counterpartyContact` are shown on
/// the listing's own screen (#1002): how much the person wants, and, once
/// accepted, how to reach them. Neither is ever written to disk
/// (`ExchangeAPI.withoutInquiries`).
struct ExchangeInquiry: Decodable, Equatable, Sendable, Identifiable {
    let id: String
    private(set) var status: ExchangeInquiryStatus
    let message: String
    let createdAt: Date
    let contactSharedAt: Date?
    var quantityTonnes: String? = nil
    var counterpartyContact: String? = nil

    var contactShared: Bool { contactSharedAt != nil }

    /// The same interest with the answer the server has just taken, until it
    /// is read again.
    func answered(_ status: ExchangeInquiryStatus) -> ExchangeInquiry {
        var copy = self
        copy.status = status
        return copy
    }
}


// MARK: - Server vocabularies

/// From `prisma/schema/enums.prisma`. All four are lenient: an unrecognised
/// value costs a vague label, never the payload. Written out because
/// inventing a vocabulary is the `LogEntryType` mistake and observing only
/// part of one is how that happened.
///
/// Observed on the wire: SELL, CULTURE, ACTIVE, EXPIRED. The rest come from
/// the schema — including `WITHDRAWN`, which is the state the my-listings
/// custody exemption exists to let a seller reach.
enum ExchangeSide: String, CaseIterable, LenientDecodable, Sendable {
    static var unknownCase: ExchangeSide { .unknown }
    case sell = "SELL"
    case buy = "BUY"
    case unknown = "UNKNOWN"

    var label: String {
        switch self {
        case .sell: "Продава"
        case .buy: "Купува"
        case .unknown: "—"
        }
    }
}

/// `ExchangeKind`, not `ExchangeListingKind` — the field name does not give
/// the type name here.
enum ExchangeKind: String, CaseIterable, LenientDecodable, Sendable {
    static var unknownCase: ExchangeKind { .unknown }
    case culture = "CULTURE"
    case fertilizer = "FERTILIZER"
    case seeds = "SEEDS"
    case product = "PRODUCT"
    case unknown = "UNKNOWN"

    var label: String {
        switch self {
        case .culture: "Култура"
        case .fertilizer: "Тор"
        case .seeds: "Семена"
        case .product: "Продукт"
        case .unknown: "Друго"
        }
    }
}

enum ExchangeListingStatus: String, CaseIterable, LenientDecodable, Sendable {
    static var unknownCase: ExchangeListingStatus { .unknown }
    case active = "ACTIVE"
    case fulfilled = "FULFILLED"
    case withdrawn = "WITHDRAWN"
    case expired = "EXPIRED"
    case unknown = "UNKNOWN"

    var label: String {
        switch self {
        case .active: "Активна"
        case .fulfilled: "Изпълнена"
        case .withdrawn: "Оттеглена"
        case .expired: "Изтекла"
        case .unknown: "—"
        }
    }
}

enum ExchangeInquiryStatus: String, CaseIterable, LenientDecodable, Sendable {
    static var unknownCase: ExchangeInquiryStatus { .unknown }
    case pending = "PENDING"
    case accepted = "ACCEPTED"
    case declined = "DECLINED"
    case unknown = "UNKNOWN"

    var label: String {
        switch self {
        case .pending: "Чака отговор"
        case .accepted: "Приета"
        case .declined: "Отхвърлена"
        case .unknown: "—"
        }
    }
}
