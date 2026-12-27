import Foundation

/// A parcel's agronomic archive: what it grew, what was applied to it, and
/// what was growing there that nobody planted.
///
/// ── Built from the generated spec, not from a conversation ──
///
/// Every field below was read from `src/generated/openapi.json` on the
/// agri-saas `main` branch (fetched 2026-09-25). That file is committed,
/// regenerated on every contract change, and a pre-commit hook fails the
/// commit if it drifts from the source modules — so it is the contract, and
/// a DTO relayed by hand is a copy of it with one more chance to be wrong.
/// Four times this month a declared contract here described something
/// untrue and survived because nothing checked it against reality; this is
/// the check.
///
/// ── What is deliberately NOT here ──
///
/// `GET /history` and its `ParcelHistory` envelope. The envelope is the part
/// still moving — an unbounded archive on one request, with a cap put to the
/// owner and not yet decided — so modelling it now would pin the one shape
/// that is expected to change. The ITEM schemas are settled, and the writes
/// and deletes are settled, which is what this file covers.
///
/// ── The three of them do not share a timeline type ──
///
/// A season is a YEAR, an operation is an INSTANT, an observation is a DAY
/// somebody walked the field. Merging them into one sorted feed reads well
/// on a mock and loses the only thing each is good for, so they stay three
/// lists.

// MARK: - What the parcel grew

/// One crop in one harvest year.
///
/// ── `year` is the HARVEST year and is never derived ──
///
/// The server says so explicitly, and gives the reason: wheat sown in
/// October 2025 is the 2026 harvest. Deriving the year from `sownAt` would
/// misfile most autumn cropping in Bulgaria by exactly one year — which is
/// the kind of wrong that looks right on a screen, because every row is
/// plausible and only the totals per year are nonsense.
///
/// So `year` is read, never computed, and `sownAt` is never consulted for
/// it. `ParcelHistoryTests` pins that with an October sowing.
///
/// ── More than one season per year is legal ──
///
/// A catch crop after an early harvest is ordinary practice, and the server
/// does not refuse it as a duplicate. Anything grouping these by year must
/// therefore handle 2+ entries in a group — `grouped(byYear:)` returns
/// arrays for that reason rather than a dictionary of single values.
struct CropSeason: Decodable, Identifiable, Equatable, Sendable {
    let id: String
    /// The harvest year. Read, never derived — see the type's header.
    let year: Int
    /// FREE TEXT, open set. The server does not validate it against the crop
    /// catalogue, and says why: live data already holds values outside it,
    /// and refusing them would make the farm's own history un-recordable.
    /// So a picker offers the catalogue and accepts what they grew — and
    /// display goes through `CommodityName.freeText`, which leaves an
    /// unmapped value exactly as stored.
    let cropType: String
    let notes: String?

    /// The strings as they arrived, parsed on demand rather than decoded.
    /// The response schema pinned no format when this was written; it pins
    /// `date-time` now, which the parser accepts — see
    /// `BgDate.parseInstantOrDay` for why it stays the one path, and what a
    /// throwing `Date` decode would cost here.
    let sownAtRaw: String?
    let harvestedAtRaw: String?

    /// What the parcel yielded that year, in KILOGRAMS PER DECARE (owner,
    /// 2026-11-06: "Реколти should include both the crop and the yield";
    /// agri-saas #2802). A STRING on the wire (`Decimal(10,2)`), a number on
    /// the way in; null is not recorded, and 0 is a reported failure.
    ///
    /// Not `YieldRecord`, and never summed into one: that is a block's
    /// weighbridge tonnage, this a farmer's per-field recollection, and the
    /// two are deliberately not reconciled (owner ruling, via backend 1).
    let yieldKgPerDca: WireDecimal?

    enum CodingKeys: String, CodingKey {
        case id, year, cropType, notes, yieldKgPerDca
        case sownAtRaw = "sownAt"
        case harvestedAtRaw = "harvestedAt"
    }

    /// OPTIONAL on purpose, and not only because the wire allows null: a
    /// back-filled season is often remembered without the drilling date.
    /// The server's own words. An archive whose earliest entry is the day
    /// the farm bought software is not an archive.
    var sownAt: Date? { BgDate.parseInstantOrDay(sownAtRaw) }
    var harvestedAt: Date? { BgDate.parseInstantOrDay(harvestedAtRaw) }

    /// «Пшеница», or the farm's own word for it.
    var cropLabel: String { CommodityName.freeText(cropType) ?? cropType }

    /// «Добив 520,5 кг/дка», or nil when none was recorded.
    var yieldText: String? {
        yieldKgPerDca.map { "Добив \(Num.text(NSDecimalNumber(decimal: $0.value).doubleValue)) кг/дка" }
    }
}

extension Array where Element == CropSeason {
    /// Newest harvest year first, and every season in the year it was
    /// harvested in.
    ///
    /// Returns pairs rather than a dictionary because a dictionary has no
    /// order and this is a list on a screen, and arrays per year because a
    /// year can legally hold a catch crop as well as a main crop.
    func groupedByYear() -> [(year: Int, seasons: [CropSeason])] {
        Dictionary(grouping: self, by: \.year)
            .sorted { $0.key > $1.key }
            .map { (year: $0.key, seasons: $0.value) }
    }
}

// MARK: - What was applied

/// A COMPLETED field-operation line for this parcel.
///
/// ── A projection, not `OperationParcel` ──
///
/// These are the same database rows that record a spray or a fertiliser
/// application — which is why "linked completed tasks" and "what was
/// applied" are one list here and not two — but this is a narrower shape
/// with `productName` and `doseUnit` already resolved to strings. Reusing
/// the write model would mean carrying its unit IDs and its validation, and
/// inventing the fields this projection does not send.
///
/// PENDING LINES ARE ABSENT. A plan is not history, and the server filters
/// them out, so an empty list means nothing has been done to this parcel —
/// not that nothing is scheduled.
struct ParcelHistoryOperation: Decodable, Identifiable, Equatable, Sendable {
    let id: String
    /// The task this line belongs to, for navigating to the operation
    /// itself. NOT the same as `id`, which identifies the line.
    let taskId: String
    let operationType: FieldOperationType?
    let doseUnit: String

    /// WHAT THE PRODUCT WAS, which is the harder signal about what the dose is.
    ///
    /// Added server-side on 2026-09-25 at this client's request, after I asked
    /// which input pair a line's `doseValue` came from. `operationType` answers
    /// that most of the time and is NOT an invariant — the server derives it
    /// from the collapsed pair only when the caller sends none, and an explicit
    /// caller value wins, so a fertiliser recorded as `SPRAY` is possible.
    ///
    /// This is derived from the product's own category, so it is right even
    /// when `operationType` is null or was overridden, and it works
    /// retroactively on rows written before the field existed.
    ///
    /// NULLABLE and lenient: `["string","null"]` with seven values, and the key
    /// is `required` so only the VALUE can be absent. A line whose product
    /// relation is gone has no category, which is a real state rather than a
    /// defect.
    let productCategory: ProductCategory?

    /// The seven the spec pins, plus a sentinel.
    ///
    /// `AMENDMENT` is a soil improver — lime, gypsum — which is neither a spray
    /// nor a fertiliser in the sense the operation types mean, so it gets its
    /// own word rather than being folded into «Торене».
    enum ProductCategory: String, LenientDecodable, Sendable {
        case seed = "SEED"
        case pesticide = "PESTICIDE"
        case fertilizer = "FERTILIZER"
        case amendment = "AMENDMENT"
        case fuel = "FUEL"
        case harvestedProduce = "HARVESTED_PRODUCE"
        case other = "OTHER"
        case unknown = "UNKNOWN"

        static var unknownCase: Self { .unknown }

        /// NIL where the category says nothing useful about the work done.
        ///
        /// `OTHER` and an unrecognised value are not kinds of operation, and
        /// `FUEL` and `HARVESTED_PRODUCE` are not applications to a field at
        /// all — a line carrying one is something other than a spray or a
        /// spread, and naming it «Друга» would be inventing a classification
        /// the data does not make.
        var operationLabel: String? {
            switch self {
            case .seed: "Сеитба"
            case .pesticide: "Пръскане"
            case .fertilizer: "Торене"
            case .amendment: "Подобрител"
            case .fuel, .harvestedProduce, .other, .unknown: nil
            }
        }
    }

    /// What kind of work this was, in words, or nil when nothing says.
    ///
    /// `operationType` FIRST, because it is what the operator recorded and a
    /// farmer reading his own archive should see his own classification.
    /// `productCategory` second, because it is derived rather than recorded —
    /// but it is the only thing left when `operationType` is null, which is the
    /// gap this closes: such a row previously said nothing at all about what
    /// had been done to the field.
    ///
    /// Deliberately NOT a disagreement check. When the two differ — a
    /// fertiliser recorded as a spray — this shows what was recorded, because
    /// correcting a farmer's own entry from a derived field is a bigger
    /// decision than a row label, and one nobody has asked for.
    var recordedKind: String? {
        if let operationType, operationType != .unknown { return operationType.label }
        return productCategory?.operationLabel
    }
    let targetNote: String?

    /// EMPTY means "not recorded", and all three of these can be empty.
    ///
    /// `title`, `productName` and `doseUnit` are each a `?? ''` collapse of an
    /// absent relation on the server — `line.task?.title`,
    /// `line.product?.name`, `line.doseUnit?.symbol` — and the spec now says
    /// so in this schema's description. They are `required` and `type: string`
    /// truthfully, because a string is what arrives; it is just sometimes the
    /// empty one. See `String.recorded`.
    ///
    /// Found on the server side by grep, not here: this client had already
    /// shipped the `doseUnit` case as a trailing space and would have shipped
    /// the other two the same way, because an empty title renders as a blank
    /// row rather than as an error.
    var title: String? { titleRaw.recorded }
    var productName: String? { productNameRaw.recorded }

    private let titleRaw: String
    private let productNameRaw: String

    /// A decimal STRING on the wire, and the server says what happens if
    /// that is ignored: "parsing it as a float rounds the dose". `л/дка` on
    /// a spray sheet is the number an operator sets a boom to.
    ///
    /// ── OPTIONAL AS DEFENCE, NOT BECAUSE A NULL ARRIVES TODAY ──
    ///
    /// This was written non-optional from the schema, then made optional on a
    /// reading of THIS CLIENT'S write path that turned out to be inverted. The
    /// correction is worth keeping in full, because the wrong version of it was
    /// nearly this file's own contribution to the defect class it complains
    /// about.
    ///
    /// What I argued: the old parcel sheet (retired, #616) sent `doseValue: spraying ? dose
    /// : nil` and puts a fertiliser dose in `fertilizerDoseValue`, so every
    /// fertiliser line must have a null in the column this projection reads.
    ///
    /// What is actually true (agri-saas source, 2026-09-25) — there is ONE
    /// dose column and no fertiliser columns exist at all:
    ///
    ///     model OperationParcel {
    ///       doseValue   Decimal  @db.Decimal(14, 4)   // NOT NULL
    ///       doseUnitId  String                        // NOT NULL
    ///     }
    ///
    /// `fertilizerItemId` / `fertilizerDoseValue` / `fertilizerDoseUnitId` are
    /// REQUEST fields — an XOR alternative to product-plus-dose — and the
    /// usecase collapses whichever pair arrived into that single stored pair. A
    /// fertiliser with no dose is REFUSED with `FERTILIZER_DOSE_REQUIRED`, not
    /// stored as zero. So the two fields on the sheet are a client-side shape,
    /// the write must carry one complete pair, and no line has ever stored
    /// nothing here.
    ///
    /// The optional STAYS, on the grounds that made the dates lenient rather
    /// than on the grounds I first gave: a schema promising non-null cannot
    /// stop a future handler sending one, and a throw here fails the
    /// `[ParcelHistoryOperation]` decode, which fails the whole `ParcelHistory`
    /// envelope — crop seasons and weed observations included, over a dose
    /// nobody opened the screen to read. Cheap insurance against an expensive
    /// blast radius. What it is NOT is a fix for a live defect.
    ///
    /// ── The dose is the dose, whichever input recorded it ──
    ///
    /// Because the pairs collapse, `doseValue` carries a fertiliser
    /// application's dose exactly as it carries a spray's. There is no
    /// narrowing in the projection: one dose per line is all the data model
    /// has.
    ///
    /// `operationType` is what tells them apart — the server derives it from
    /// the collapsed pair (`input.operationType ?? (isFertilizer ? FERTILIZE :
    /// SPRAY)`) and `isFertilizer` is computed, never persisted, so
    /// `operationType` is the only carrier. But AN EXPLICIT VALUE FROM THE
    /// CALLER WINS, so a fertiliser recorded as `SPRAY` is possible. It is a
    /// reliable default, not an enforced invariant: read it as "what this was
    /// recorded as", which is what a farmer means by it anyway, and never as
    /// proof of which column a number came from.
    let doseValue: WireDecimal?

    let completedAtRaw: String?

    enum CodingKeys: String, CodingKey {
        case id, taskId, operationType, doseUnit, targetNote, doseValue
        case productCategory
        case titleRaw = "title"
        case productNameRaw = "productName"
        case completedAtRaw = "completedAt"
    }

    /// Synthesised but for ONE field: `doseValue`.
    ///
    /// A bare activity line (agri-saas #2316, since 2026-10-25) — pruning,
    /// cultivation, a harvest — has no dose, and the server sends it as `""`
    /// (`line.doseValue?.toString() ?? ''`), not as null and not as a number.
    /// `WireDecimal` rightly refuses `""`, and a refused field failed the
    /// WHOLE archive: «Сървърът върна отговор в неочакван формат» over a
    /// parcel whose only fault was being pruned (owner, 2026-11-06). Blank is
    /// no dose; anything else must still be a decimal.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        taskId = try c.decode(String.self, forKey: .taskId)
        operationType = try c.decodeIfPresent(FieldOperationType.self, forKey: .operationType)
        doseUnit = try c.decode(String.self, forKey: .doseUnit)
        productCategory = try c.decodeIfPresent(ProductCategory.self, forKey: .productCategory)
        targetNote = try c.decodeIfPresent(String.self, forKey: .targetNote)
        titleRaw = try c.decode(String.self, forKey: .titleRaw)
        productNameRaw = try c.decode(String.self, forKey: .productNameRaw)
        completedAtRaw = try c.decodeIfPresent(String.self, forKey: .completedAtRaw)
        if let text = try? c.decodeIfPresent(String.self, forKey: .doseValue),
           text.trimmingCharacters(in: .whitespaces).isEmpty {
            doseValue = nil
        } else {
            doseValue = try c.decodeIfPresent(WireDecimal.self, forKey: .doseValue)
        }
    }

    var completedAt: Date? { BgDate.parseInstantOrDay(completedAtRaw) }

    /// THE SERVER'S OWN DIGITS, localised — deliberately NOT padded.
    ///
    /// `WireDecimal.text(scale:)` pads, and padding is right for money:
    /// `1234.5` becomes `1234,50` because the column IS `Decimal(14,2)` and
    /// `1234,50` is how money is written. A dose is not written that way.
    ///
    /// The column is `Decimal(14,4)` — asked, and answered 2026-09-25. That
    /// is a BOUND, not a format: at most four places can ever arrive, and
    /// padding to it would print `2,5000 л/дка` where the operation sheet
    /// says `2,5`. So the fraction length comes from what arrived, which
    /// round-trips exactly.
    ///
    /// ── An empty unit is a MEANING, not a missing value ──
    ///
    /// `doseUnit` is the unit's SYMBOL — `л/дка`, already Bulgarian and
    /// display-ready — and it falls back to an EMPTY STRING rather than to
    /// null when a line has no unit recorded. So empty means "no unit", never
    /// "unit unknown", and a placeholder here would invent an uncertainty the
    /// data does not have. The number is shown alone.
    ///
    /// Interpolating it regardless left a trailing space on every such line,
    /// which is invisible in a diff and visible in a right-aligned column.
    /// NIL when no dose was recorded, so a caller leaves the part out rather
    /// than printing a dose this line does not have. A ploughing has no dose
    /// and inventing «0 л/дка» for it would put a number on a spray sheet
    /// that nobody set a boom to.
    var doseText: String? {
        guard let doseValue else { return nil }
        let fraction = doseValue.raw.split(separator: ".").dropFirst().first?.count ?? 0
        let number = doseValue.text(scale: fraction)
        guard let unit = doseUnit.recorded else { return number }
        return "\(number) \(unit)"
    }
}

// MARK: - What was growing there anyway

/// Weeds identified in a parcel on one walk of it.
///
/// ── The two lists are the server's split, not the client's ──
///
/// A client sends ONE `weeds` array mixing catalogue binomials and free
/// text. The SERVER splits it: entries matching its weed catalogue become
/// `weedKeys`, the rest become `otherWeeds`. A client cannot choose which
/// column a value lands in, and that is the point — it is what keeps
/// `weedKeys` countable across years when the free-text half is whatever
/// somebody typed.
///
/// So this model never merges them in storage and always renders them
/// together, which is exactly what the server asks for.
struct WeedObservation: Decodable, Identifiable, Equatable, Sendable {
    let id: String
    /// Catalogue Latin binomials — the reportable half. Group and count on
    /// these.
    let weedKeys: [String]
    /// Free text for a species the catalogue does not carry.
    let otherWeeds: [String]
    let notes: String?

    let observedAtRaw: String

    enum CodingKeys: String, CodingKey {
        case id, weedKeys, otherWeeds, notes
        case observedAtRaw = "observedAt"
    }

    var observedAt: Date? { BgDate.parseInstantOrDay(observedAtRaw) }

    /// Both halves, in Bulgarian where a Bulgarian name is known, in one
    /// list for display. Catalogue entries first: they are the half that
    /// means the same thing from year to year.
    var displayNames: [String] {
        weedKeys.map(WeedCatalogue.name(for:)) + otherWeeds
    }
}

/// The weed catalogue, as a DISPLAY TABLE and a picker suggestion — never as
/// a validator.
///
/// ── Pinned on the READ side, open on the WRITE side, and that is the design ──
///
/// This said the catalogue was "the one thing the generated spec does NOT
/// pin". That was true when written and I then kept checking the wrong half
/// of an asymmetry. Corrected 2026-09-25:
///
///     ParcelWeedObservation.weedKeys        items: { enum: [ …13 binomials ] }
///     CreateParcelWeedObservation.weeds     items: { type: "string" }
///
/// The READ is a closed enum. The WRITE is deliberately unconstrained, and the
/// server is what makes the pair honest: `partitionWeeds` splits every
/// submitted entry, so anything matching the catalogue lands in `weedKeys` and
/// everything else in `otherWeeds`. `weedKeys` therefore CANNOT hold a
/// non-catalogue value whatever a client sends — which is what makes the read
/// enum enforceable rather than aspirational — while a farmer can still record
/// a weed the catalogue does not carry instead of being refused.
///
/// The thirteen here were relayed by hand and now match that enum exactly,
/// same values and same order, checked. `ParcelHistoryTests` pins it, so this
/// table drifting from the contract is a red test rather than a wrong name on
/// a screen.
///
/// ── The Bulgarian names are the web's ──
///
/// The enum pins the KEYS; the names are not in any contract. They were
/// written here first and confirmed by the farm owner on 2026-09-25 — then
/// the web named the same thirteen in `messages/bg.json` (`weeds`), and the
/// two differed: «полска паламида» against «Паламида», and lower case against
/// capitals. Owner, 2026-10-08: «make them match». So they are the web's,
/// verbatim (agri-saas main, `messages/bg.json` at 6d50aeb77), and a farmer
/// reads the same name for the same weed on both. `ParcelHistoryTests` pins
/// them, so drifting from that table is a red test.
///
/// The fallback stays regardless: an unmapped key renders as its binomial, so
/// a fourteenth weed shows as `Lolium perenne` rather than as a blank, a
/// crash, or a wrong name.
enum WeedCatalogue {
    /// Binomial → Bulgarian, in the order the catalogue was relayed in.
    /// A `KeyValuePairs` rather than a dictionary so the picker's order is
    /// stable and reviewable.
    static let entries: KeyValuePairs<String, String> = [
        "Sorghum halepense": "Балур",
        "Echinochloa crus-galli": "Кокоше просо",
        "Setaria viridis": "Зелена кощрява",
        "Avena fatua": "Див овес",
        "Cynodon dactylon": "Троскот",
        "Cirsium arvense": "Паламида",
        "Convolvulus arvensis": "Полска поветица",
        "Chenopodium album": "Бяла лобода",
        "Amaranthus retroflexus": "Обикновен щир",
        "Sinapis arvensis": "Полски синап",
        "Raphanus raphanistrum": "Дива ряпа",
        "Papaver rhoeas": "Полски мак",
        "Galium aparine": "Лепка",
    ]

    /// The binomials, for a picker. NOT for validation, and the reason is
    /// sharper than "the list might be wrong".
    ///
    /// Constraining a write UI to these thirteen would make `otherWeeds`
    /// UNREACHABLE FROM THE PHONE. The write side is open precisely so a
    /// farmer can record a weed the catalogue does not carry; a picker that
    /// only offered the catalogue would quietly remove that, and the
    /// half of the feature that exists for the unusual case would be
    /// reachable only from the web.
    ///
    /// So: offer these, accept anything.
    static var binomials: [String] { entries.map(\.key) }

    /// A mixed list as a form holds it: the catalogue's to tick, the rest
    /// for «Друго», comma-separated. The Bulgarian name of a catalogue weed
    /// ticks it too: the assistant may repeat the person's own word (#907).
    static func split(_ weeds: [String]) -> (known: Set<String>, other: String) {
        var known = Set<String>(), other: [String] = []
        for weed in weeds {
            let word = weed.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !word.isEmpty else { continue }
            let match = entries.first {
                $0.key.caseInsensitiveCompare(word) == .orderedSame
                    || $0.value.caseInsensitiveCompare(word) == .orderedSame
            }
            if let match { known.insert(match.key) } else { other.append(word) }
        }
        return (known, other.joined(separator: ", "))
    }

    /// The grasses among them — the first five, as agri-saas's
    /// `weed-options.ts` groups them («Житен плевел»; the rest are
    /// «Широколистен плевел»). The division that decides the herbicide, so
    /// the order a farmer scans a list in (#226's close form).
    static let grasses: Set<String> = [
        "Sorghum halepense", "Echinochloa crus-galli", "Setaria viridis", "Avena fatua", "Cynodon dactylon",
    ]

    /// The Bulgarian name alone, for a row of its own: «Балур» — the form
    /// lists the Latin nowhere, since every row is one of these thirteen.
    /// A key this build lacks stays its binomial, as in `name(for:)`.
    static func rowName(for key: String) -> String {
        entries.first(where: { $0.key == key })?.value ?? key
    }

    /// «Балур (Sorghum halepense)» for a known one, the binomial verbatim
    /// for anything else.
    ///
    /// The Latin stays alongside the Bulgarian on purpose: it is what the
    /// server stores, what an agronomist's spray label says, and the only
    /// half of the pair this client did not invent.
    static func name(for key: String) -> String {
        guard let bulgarian = entries.first(where: { $0.key == key })?.value else {
            return key
        }
        return "\(bulgarian) (\(key))"
    }
}

// MARK: - The writes

/// A season to record. `year` and `cropType` are the only required fields.
///
/// Back-fillable ON PURPOSE — years long before the farm started using this
/// system are accepted, so the form must not refuse them either. The
/// server's reason is worth keeping: an archive whose earliest entry is
/// today is not an archive.
///
/// NO `Idempotency-Key`. The spec documents the header on six writes —
/// journal create and edit, farm-task, field-operation, task status and the
/// new exchange message send — and documents its ABSENCE where it matters
/// (`POST /locations/:id/parcels`: "a replayed create draws a SECOND
/// parcel"). It says nothing at all about these two, so this client sends
/// none and must not auto-retry: a replay would write a second season.
/// Same discipline as a grain cost — one in-flight write, and a timeout
/// reported as UNKNOWN rather than as failure.
struct NewCropSeason: Encodable, Equatable, Sendable {
    let year: Int
    let cropType: String
    var sownAt: Date?
    var harvestedAt: Date?
    var notes: String?
    /// kg per decare, a NUMBER on the way in (agri-saas #2802).
    var yieldKgPerDca: Decimal?
}

/// Weeds seen on a walk. ONE list, mixing catalogue binomials and free text;
/// the server splits it.
///
/// `weeds` must be non-empty — an observation resolving to nothing is
/// refused, and duplicates collapse server-side. Sending an empty list is a
/// 400 the form should prevent rather than discover.
///
/// No `Idempotency-Key`, for the reason on `NewCropSeason`.
struct NewWeedObservation: Encodable, Equatable, Sendable {
    let observedAt: Date
    let weeds: [String]
    var notes: String?

    /// Trimmed, de-duplicated case-insensitively, and emptied entries
    /// dropped — so the 400 the server would return for "nothing resolvable"
    /// is something the caller can test for before sending.
    ///
    /// Duplicates collapse on the server too. Doing it here as well is not
    /// redundancy: it makes `weeds.isEmpty` an honest submit guard, which it
    /// is not if the array can hold three blanks.
    static func cleaned(_ raw: [String]) -> [String] {
        var seen = Set<String>()
        return raw
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .filter { seen.insert($0.lowercased()).inserted }
    }
}

// MARK: - The corrections (#542, owner 2026-11-06)

/// A season corrected in place: `PATCH …/crop-seasons/{id}`.
///
/// PARTIAL, and only what changed: an omitted field is left alone, and a
/// body that changes nothing is refused (`NO_FIELDS_TO_UPDATE`), so
/// `isEmpty` is checked before anything is sent. `year` and `cropType`
/// refuse `null`, so they are never sent as one. The edit is audited
/// server-side (`changedFields`), which is why nothing unchanged is sent.
struct CropSeasonChange: Encodable, Equatable, Sendable {
    var year: Int?
    var cropType: String?
    /// `.some(nil)` CLEARS the yield; nil leaves it alone.
    var yieldKgPerDca: Decimal??
    /// Only from a form the assistant prepared (#907), and only what was
    /// said: nil leaves the row's own alone.
    var sownAt: Date?
    var harvestedAt: Date?
    var notes: String?

    var isEmpty: Bool {
        year == nil && cropType == nil && yieldKgPerDca == nil
            && sownAt == nil && harvestedAt == nil && notes == nil
    }

    /// What `year`, `crop` and `yield` change on `season`; nil where they
    /// don't. A yield is compared by value: «520» and «520,00» are one.
    init(from season: CropSeason, year: Int, crop: String, yield: Decimal? = nil, keepsYield: Bool = true) {
        self.year = year == season.year ? nil : year
        self.cropType = crop == season.cropType ? nil : crop
        let stored = season.yieldKgPerDca?.value
        if keepsYield || yield == stored {
            self.yieldKgPerDca = nil
        } else {
            self.yieldKgPerDca = .some(yield)
        }
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encodeIfPresent(year, forKey: .year)
        try c.encodeIfPresent(cropType, forKey: .cropType)
        if case .some(let value) = yieldKgPerDca {
            if let value { try c.encode(value, forKey: .yieldKgPerDca) } else { try c.encodeNil(forKey: .yieldKgPerDca) }
        }
        try c.encodeIfPresent(sownAt, forKey: .sownAt)
        try c.encodeIfPresent(harvestedAt, forKey: .harvestedAt)
        try c.encodeIfPresent(notes, forKey: .notes)
    }

    private enum CodingKeys: String, CodingKey { case year, cropType, yieldKgPerDca, sownAt, harvestedAt, notes }
}

/// An observation corrected in place: `PATCH …/weed-observations/{id}`.
/// The weeds as ONE list, as on create; sent only when the set changed.
struct WeedObservationChange: Encodable, Equatable, Sendable {
    var weeds: [String]?

    var isEmpty: Bool { weeds == nil }

    /// `weeds` (already `NewWeedObservation.cleaned`) against what is
    /// stored, compared as sets, case-insensitively: a reorder is no edit.
    init(from observation: WeedObservation, weeds: [String]) {
        let stored = Set((observation.weedKeys + observation.otherWeeds).map { $0.lowercased() })
        self.weeds = Set(weeds.map { $0.lowercased() }) == stored ? nil : weeds
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encodeIfPresent(weeds, forKey: .weeds)
    }

    private enum CodingKeys: String, CodingKey { case weeds }
}

// MARK: - The whole archive, in one answer

/// `GET /history` — three lists, three cursors, one request.
///
/// ── Why this was not modelled with the item schemas ──
///
/// It was the part still moving. The route answered with the entire archive
/// unbounded, a cap was with the owner, and a client built on that envelope
/// would have been built on the shape expected to change. The items shipped
/// first (2026-09-25), the cap landed the same day, and the screen is now a
/// store and a view over models that already existed. That ordering was the
/// right one and is worth repeating: build against the settled half, and the
/// moving half costs a day rather than a rewrite.
///
/// ── Three cursors, because there is no single position ──
///
/// The sections sort by three different keys — harvest YEAR, completion date,
/// observation date — so there is nothing to page from in common. Each list
/// carries its own cursor, null when that list has no older rows, and each is
/// paged independently: a parcel with 200 operations and 3 crop seasons
/// returns a cursor for the operations only.
///
/// ── Cursors are OPAQUE. Do not parse one. ──
///
/// They happen to be base64url of `<sortKey>|<rowId>`, which the server
/// states so that nobody believes a cursor keeps ids out of a URL — it does
/// not, it encodes one. But the encoding is explicitly NOT a contract, and
/// the reason is specific: `cropSeasonsCursor` keys on an integer YEAR while
/// the other two key on timestamps. A client that parsed and rebuilt one
/// would paginate on a value the `ORDER BY` never uses, which SKIPS ROWS
/// rather than failing — and a short archive looks exactly like a young farm.
struct ParcelHistory: Decodable, Equatable, Sendable {
    let parcel: ParcelRef
    let cropSeasons: [CropSeason]
    let operations: [ParcelHistoryOperation]
    let weedObservations: [WeedObservation]

    /// Null means that list has nothing older. Non-null does NOT guarantee
    /// more rows exist — see `ParcelHistoryStore.Section.exhausted` for why a
    /// client cannot trust it as a "has more" flag.
    let cropSeasonsCursor: String?
    let operationsCursor: String?
    let weedObservationsCursor: String?

    /// «Почвен анализ», newest first (agri-saas #4012). nil from a server, or a
    /// kept copy, of before it.
    var soilAnalyses: [SoilAnalysis]? = nil
    var soilAnalysesCursor: String? = nil

    /// The parcel this archive belongs to, as the route projects it.
    struct ParcelRef: Decodable, Equatable, Sendable {
        let id: String
        let name: String
        /// The farmer's own name (#667); nil on an older server, and set in
        /// place by a rename on this screen.
        var displayName: String? = nil

        /// The CURRENT crop, and a single overwritten field.
        ///
        /// It carries no year and no history, which is the entire reason
        /// `cropSeasons` exists. The server is explicit that a client must
        /// not infer this year from here and the rest from the archive: the
        /// archive is the record, and this is a label on the parcel.
        let cropType: String?

        var cropLabel: String? { CommodityName.freeText(cropType) }
    }
}
