import Foundation

/// «Ново мероприятие», step one: the fields of one treatment, every one of
/// them required (agrent-ios#293; agri-saas #1740).
///
/// ── The ДНЕВНИК's own columns ──
///
/// The owner modelled the flow on PRZ's «Добавяне на мероприятие», and its
/// fields are the БАБХ ДНЕВНИК's: the chemical table's Дата, Вредител,
/// средство за РЗ, Доза, Техника, Карантинен срок and Най-ранна дата за
/// прибиране; the fertiliser table's Дата, Търговско наименование and
/// Употребено количество. The treated area is not typed: it is the parcels
/// chosen in step two.
///
/// ── Done work only (owner, 2026-10-13) ──
///
/// A record of a treatment that happened, so its date is today or earlier.
/// Handing work to an operator stays in Задачи.
///
/// Pure, so the rules are read by a test rather than by tapping a form.
struct TreatmentDraft: Equatable, Sendable {
    enum Kind: String, CaseIterable, Identifiable, Sendable {
        case spray = "SPRAY"
        case fertilize = "FERTILIZE"
        /// «Сеитба»: a seed variety at a rate (#439; agri-saas #2368, owner
        /// 2026-10-25). It goes the treatments' way, with its seed, but it is
        /// in neither БАБХ table, so it has no per-entry ДНЕВНИК page.
        case seed = "SEED"
        var id: String { rawValue }
        var label: String {
            switch self {
            case .spray: "Пръскане"
            case .fertilize: "Торене"
            case .seed: "Сеитба"
            }
        }
        /// The input's own word, as the ДНЕВНИК's tables name it.
        var inputLabel: String {
            switch self {
            case .spray: "Препарат"
            case .fertilize: "Тор"
            case .seed: "Семена"
            }
        }
        /// Which of the farm's products this kind takes (`TypedProduct.Use`).
        var use: TypedProduct.Use {
            switch self {
            case .spray: .product
            case .fertilize: .fertilizer
            case .seed: .seed
            }
        }
        /// In the БАБХ register: plant protection and fertilising, never a
        /// sowing (owner, 2026-10-25).
        var isInBabhRegister: Bool { self != .seed }
        /// «Третирана площ», «Наторена площ», «Засята площ».
        var areaWord: String {
            switch self {
            case .spray: "Третирана площ"
            case .fertilize: "Наторена площ"
            case .seed: "Засята площ"
            }
        }
        /// «Нужен препарат» on «Проверка»: the amount the dose comes to.
        var neededWord: String {
            switch self {
            case .spray: "Нужен препарат"
            case .fertilize: "Нужен тор"
            case .seed: "Нужни семена"
            }
        }
        /// The product field's name: a sowing's is its variety.
        var productField: String { self == .seed ? "Сорт" : "Търговско наименование" }
        /// The dose's: a sowing's is its seeding rate.
        var doseWord: String { self == .seed ? "Сеитбена норма" : "Доза" }
        /// Nothing typed for the product.
        var productMissingText: String { self == .seed ? "Въведете сорта." : "Въведете препарат или тор." }

        /// What a product of another kind is told, typed under this one:
        /// where it belongs instead.
        func wrongKindText(_ item: InputItem) -> String {
            if item.isSeed { return "«\(item.name)» е семе. Запишете го като «Сеитба»." }
            switch self {
            case .seed: return "«\(item.name)» не е семе. Изберете сорт от каталога или въведете нов."
            case .fertilize, .spray: return "«\(item.name)» не е тор. Запишете го като «Пръскане»."
            }
        }
    }

    var kind: Kind = .spray
    /// Other work instead of a treatment (#439): pruning, cultivation or a
    /// harvest, with no product or dose. Nil for a treatment, which `kind`
    /// then names.
    var activity: ActivityKind?
    /// A harvest's quantity in kg, one total (owner, 2026-10-25).
    var harvestText = ""
    var date: Date
    /// The trade name, typed and matched against the farm's catalogue — see
    /// `TypedProduct`.
    var productText = ""
    /// A NEW plant protection product's ЗЗР registration number. A product
    /// the farm already has carries its own.
    var registrationText = ""
    /// Prefilled from the product's registration and editable, as PRZ's
    /// form has it. A new product's is typed here too.
    var quarantineText = ""
    /// «Вредител»: what the treatment was against, as the ДНЕВНИК prints it.
    var pestText = ""
    var doseText = ""
    var doseUnit: Unit?
    /// «Фенофаза/BBCH» (#363): the crop's growth stage on the day, optional
    /// (owner, 2026-10-20), and none for a sowing. Free text, because the register's
    /// column takes a BBCH code or a stage name, as PRZ's field does.
    var phenophaseText = ""
    /// «Начален час» of a spraying, «07:30» (agri-saas #4146). Nil is not given.
    var startTime: String?
    /// The treated area typed for a chosen parcel, in decares, by parcel id
    /// (#363, agri-saas #2086). Empty means the whole parcel. Here, in the
    /// draft, so a changed area is a changed entry and mints a new save key
    /// (`TreatmentAttempt`): a reused key with a changed body is replayed,
    /// not refused, so an area kept outside the draft would be lost.
    var treatedText: [String: String] = [:]
    var technique: ApplicationTechnique = .boom

    /// What the prefill put in, so a later product can replace it while the
    /// person has not touched it — and nothing they typed is ever replaced.
    private(set) var prefilledQuarantine: String?
    private(set) var prefilledUnitID: String?

    /// What the assistant resolved from the chat (#663, agri-saas#3162): the
    /// parcels to tick, the crop to open on, and the dose unit as said. The
    /// form still shows them for the person to check; nothing here is saved
    /// until «Добави».
    var saidParcels: Set<String> = []
    var saidCrop: String?
    var saidUnit: String?

    init(date: Date = Date()) { self.date = date }

    /// The unit the farmer SAID, once the catalogue is in hand: matched on
    /// its symbol, name or key, spaces and case ignored. It wins over a
    /// product's default (it is what they said), and an unmatched word is
    /// left for the person to pick — never guessed. Applied once.
    mutating func applySaidUnit(units: [Unit]) {
        guard let said = saidUnit, !units.isEmpty else { return }
        let want = Self.unitKey(said)
        if let unit = units.first(where: { candidate in
            [candidate.symbol, candidate.name, candidate.key].compactMap { $0 }.contains { Self.unitKey($0) == want }
        }) {
            doseUnit = unit
            prefilledUnitID = nil
        }
        saidUnit = nil
    }

    static func unitKey(_ text: String) -> String {
        text.lowercased().replacingOccurrences(of: " ", with: "").replacingOccurrences(of: "\u{00A0}", with: "")
    }

    /// One thing still missing or wrong, in the order the form asks for it.
    enum Problem: Equatable, Sendable {
        case futureDate
        case cropMissing
        case productMissing
        case product(String)
        case registrationMissing
        case pestMissing
        case doseMissing
        case doseNotPositive
        case unitMissing
        case quarantineMissing
        case phenophaseTooLong
        case harvestMissing

        var text: String {
            switch self {
            case .futureDate: "Датата не може да е в бъдещето — записват се извършени мероприятия."
            case .cropMissing: "Изберете културата."
            case .productMissing: "Въведете препарат или тор."
            case .product(let sentence): sentence
            case .registrationMissing: "За нов препарат въведете рег. № по ЗЗР."
            case .pestMissing: "Въведете вредителя."
            case .doseMissing: "Въведете дозата."
            case .doseNotPositive: "Дозата трябва да е по-голяма от нула."
            case .unitMissing: "Изберете мерна единица за дозата."
            case .quarantineMissing: "Въведете карантинния срок в дни."
            case .phenophaseTooLong: "Фенофазата е твърде дълга — до \(TreatmentDraft.phenophaseMaxLength) знака."
            case .harvestMissing: "Въведете прибраното количество в килограми."
            }
        }
    }

    /// The typed name against the catalogue. While the catalogue is not in
    /// hand a name counts as NEW, as on the parcel sheet: its registration is
    /// asked for, and the server ignores it should it find the product.
    func typed(in catalogue: [InputItem]?) -> TypedProduct {
        guard let catalogue else {
            return TypedProduct.cleaned(productText).isEmpty ? .empty : .new
        }
        return TypedProduct.classify(productText, use: kind.use, catalogue: catalogue)
    }

    /// Whether the product is one of the register's, under its own number.
    func isFromRegister(_ products: [RegisterProduct]) -> Bool {
        products.contains { $0.name == productText && $0.number == registrationText }
    }

    var dose: Decimal? { Self.decimal(doseText) }

    /// The harvest typed, over zero.
    var harvestKg: Decimal? { Self.decimal(harvestText).flatMap { $0 > 0 ? $0 : nil } }

    /// What «Вид» shows: the treatment's kind, or the work.
    var entryKind: EntryKind {
        get { activity.map(EntryKind.activity) ?? .treatment(kind) }
        set {
            switch newValue {
            case .treatment(let kind): self.kind = kind; activity = nil
            case .activity(let work): activity = work
            }
        }
    }

    /// The treated area of each chosen parcel that ISN'T the whole parcel.
    ///
    /// An entry within the register's tolerance of the parcel's own area is
    /// the whole parcel and left out: the field shows that area rounded, and
    /// typing the shown figure back must not read as larger than the parcel,
    /// which the server refuses (`TREATMENT_AREA_EXCEEDS_PARCEL`, inclusive).
    /// A parcel with no recorded area takes any positive value.
    static func treatedAreas(_ texts: [String: String], for fields: [TreatmentPlace.Field]) -> [String: Area] {
        var areas: [String: Area] = [:]
        for field in fields {
            guard let text = texts[field.id]?.recorded, let area = Area.parse(decares: text) else { continue }
            if let whole = field.parcel.areaHa.map({ Area(hectares: $0) }), !area.differs(from: whole) { continue }
            areas[field.id] = area
        }
        return areas
    }

    /// The first chosen parcel whose typed area can't go out, in list order.
    static func treatedProblem(_ texts: [String: String], for fields: [TreatmentPlace.Field]) -> String? {
        for field in fields {
            guard let text = texts[field.id]?.recorded else { continue }
            guard let area = Area.parse(decares: text) else {
                return "Въведете площ над нула за «\(field.parcel.name)» или оставете полето празно."
            }
            if let whole = field.parcel.areaHa.map({ Area(hectares: $0) }),
               area.wireHectares > whole.wireHectares, area.differs(from: whole) {
                return "Площта на «\(field.parcel.name)» е по-голяма от парцела (\(whole.text))."
            }
        }
        return nil
    }

    /// The server's cap (`RecordDiaryTreatment.phenophase`, agri-saas #2083).
    static let phenophaseMaxLength = 64

    /// Trimmed, and nil when empty: the server stores an omitted stage as
    /// "not captured", never as a blank one.
    var phenophase: String? {
        let text = phenophaseText.trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : text
    }

    var quarantineDays: Int? {
        guard let days = Int(quarantineText.trimmingCharacters(in: .whitespacesAndNewlines)),
              days >= 0 else { return nil }
        return days
    }

    /// «Най-ранна дата за прибиране»: the date plus the quarantine period,
    /// as the ДНЕВНИК computes it (`buildChemicalRows`). Shown, never typed.
    var earliestHarvest: Date? {
        guard kind == .spray, let days = quarantineDays else { return nil }
        return TreatmentCheck.earliestHarvest(after: date, days: days)
    }

    /// Everything still in the way of «Напред», first problem first.
    func problems(catalogue: [InputItem]?, now: Date = Date()) -> [Problem] {
        var found: [Problem] = []
        if Calendar(identifier: .gregorian).startOfDay(for: date)
            > Calendar(identifier: .gregorian).startOfDay(for: now) {
            found.append(.futureDate)
        }
        // Other work asks only for its day, and a harvest for its quantity:
        // no product, dose, pest or period to give (#439).
        if let activity {
            if activity == .harvest, harvestKg == nil { found.append(.harvestMissing) }
            return found
        }
        let typed = typed(in: catalogue)
        switch typed {
        case .empty:
            found.append(kind == .seed ? .product(kind.productMissingText) : .productMissing)
        case .wrongKind(let item):
            found.append(.product(kind.wrongKindText(item)))
        case .sample(let item):
            found.append(.product("«\(item.name)» е образцов продукт. Въведете истинското търговско наименование."))
        case .new where TypedProduct.isTooLong(productText):
            found.append(.product("Наименованието е твърде дълго — до \(TypedProduct.maxLength) знака."))
        case .new where kind == .spray
            && registrationText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty:
            found.append(.registrationMissing)
        case .new, .existing:
            break
        }
        if kind == .spray, pestText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            found.append(.pestMissing)
        }
        if let dose {
            if dose <= 0 { found.append(.doseNotPositive) }
        } else {
            found.append(.doseMissing)
        }
        if doseUnit == nil { found.append(.unitMissing) }
        if kind == .spray, quarantineDays == nil { found.append(.quarantineMissing) }
        if kind != .seed, let stage = phenophase, stage.count > Self.phenophaseMaxLength {
            found.append(.phenophaseTooLong)
        }
        return found
    }

    /// The product's own quarantine period and dose unit — PRZ's prefill.
    ///
    /// Into a field the person has not touched: empty, or still holding what
    /// the last prefill put there. So «Карате» on the way to «Карате Зеон 5
    /// CS» does not leave the first product's period behind for the second —
    /// a wrong period is a wrong «Най-ранна дата за прибиране» on a legal
    /// register — and a name that stops matching any product takes the
    /// prefill away again. What was typed is never replaced.
    ///
    /// The unit is taken from `units` (`/units`), never `/items`' own copy,
    /// which has no name and would not match the picker's tags.
    mutating func prefill(from typed: TypedProduct, units: [Unit]) {
        let item: InputItem? = if case .existing(let found) = typed { found } else { nil }
        if quarantineText.isEmpty || quarantineText == prefilledQuarantine {
            let days = item?.quarantinePeriodDays.map(String.init)
            quarantineText = days ?? ""
            prefilledQuarantine = days
        }
        if doseUnit == nil || (doseUnit?.id).map({ $0 == prefilledUnitID }) == true {
            let unit = item?.defaultUnit.flatMap { wanted in units.first { $0.id == wanted.id } }
            doseUnit = unit
            prefilledUnitID = unit?.id
        }
    }

    /// Comma or point, spaces ignored — the parcel sheet's rule.
    static func decimal(_ text: String) -> Decimal? {
        WireDecimal.typed(text)
    }
}

extension Dictionary where Key == String, Value == String {
    /// A field's typed text by id, for a binding: a key path can't carry
    /// `[key, default: ""]`, whose default is a closure (see `AppRouter`).
    /// Clearing the field removes the entry, so "whole parcel" is no entry.
    subscript(typed key: String) -> String {
        get { self[key] ?? "" }
        set { self[key] = newValue.isEmpty ? nil : newValue }
    }
}
