import Foundation

/// «Нова доставка» as it is filled in (#905). Pure, so what is matched, what
/// is asked for and what is sent can be tested without the form.
struct StockReceiptDraft: Equatable, Sendable {
    enum Product: Equatable, Sendable {
        case none
        case existing(InputItem)
        /// `name` is the product: one of the farm's own, not in it yet.
        case new
    }

    enum PriceKind: Hashable, Sendable { case each, total }

    var product: Product = .none
    /// What is searched for, and the name of a new product.
    var name = ""
    /// A new product's. No default: the person says what it is.
    var category: StockCategory?
    /// The server asks for both on a plant protection product.
    var registrationText = ""
    var quarantineText = ""

    var quantityText = ""
    /// What the quantity AND the price for one are in.
    var unit: Unit?
    /// The unit from the conversation when the product cannot be counted in
    /// it: shown, never converted.
    private(set) var misfit: String?

    var priceText = ""
    var priceKind: PriceKind = .each
    /// «Запиши и в „Разходи“»: on until the person says otherwise.
    var recordsPurchase = true
    /// «Разходи» already has this amount on this day (agri-saas #3899): the
    /// form starts with the purchase off and says why.
    var purchaseIsRecorded = false {
        didSet { if purchaseIsRecorded { recordsPurchase = false } }
    }

    var supplier = ""
    var day: Date
    var lotCode = ""
    var hasExpiry = false
    /// nil until the person picks it: the date is on the label, and one
    /// filled in for them would be kept as if it were.
    var expiry: Date?

    /// A unit's key from the conversation or picked by hand. Never the one a
    /// product brought with it: that one goes when the product does.
    private var saidUnit: String?
    /// The conversation's, so it may be called their words.
    private var unitWasSaid = false
    /// The unit the product brought. Another one in `unit` was picked by hand.
    private var fittedUnitID: String?

    init(today: Date = Date()) {
        day = today
    }

    // MARK: - From the conversation

    /// The assistant's words, before the farm's products are known.
    init(proposed fields: AssistantProposal.StockReceiptFields, today: Date = Date()) {
        self.init(today: today)
        name = fields.productName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        category = fields.category.flatMap { StockCategory(rawValue: $0.uppercased()) }
        quantityText = fields.quantity.map { NewListingView.fieldText($0.value) } ?? ""
        saidUnit = fields.unitLabel?.lowercased()
        unitWasSaid = saidUnit != nil
        if let total = fields.totalCostAmount {
            priceText = NewListingView.fieldText(total.value)
            priceKind = .total
        } else if let each = fields.unitCostAmount {
            priceText = NewListingView.fieldText(each.value)
        }
        supplier = fields.supplier ?? ""
        if let said = fields.receivedAt.flatMap(BgDate.parseISODay) { day = min(said, today) }
    }

    /// The words against the farm's products, once both are here: the same
    /// name is chosen, a near one is only offered, and with none like it the
    /// new product is filled in.
    mutating func match(_ items: [InputItem], units: [Unit]) {
        guard product == .none, !name.isEmpty else { return }
        switch ProductMatch.of(name, in: items) {
        case .exact(let item): choose(item, units: units)
        case .close: break
        case .none: makeNew(units: units)
        }
    }

    // MARK: - The product

    mutating func choose(_ item: InputItem, units: [Unit]) {
        keepPickedUnit()
        product = .existing(item)
        name = item.name
        fitUnit(units)
    }

    mutating func makeNew(units: [Unit]) {
        keepPickedUnit()
        product = .new
        fitUnit(units)
    }

    /// Back to the list, with what else was typed kept. The name of a
    /// product being left goes: searched for, it found only that product.
    /// A new one's was typed, and is still what they are looking for.
    mutating func clearProduct() {
        keepPickedUnit()
        if case .existing = product { name = "" }
        product = .none
        misfit = nil
        unit = nil
        fittedUnitID = nil
    }

    /// A unit picked by hand goes with the quantity to the next product.
    private mutating func keepPickedUnit() {
        guard let unit, unit.id != fittedUnitID else { return }
        saidUnit = unit.key.lowercased()
        unitWasSaid = false
    }

    /// The units the chosen product takes.
    func units(among units: [Unit]) -> [Unit] {
        switch product {
        case .none: []
        case .existing(let item): item.defaultUnit.map { StockUnits.fitting($0, among: units) } ?? []
        case .new: StockUnits.forNewProduct(units)
        }
    }

    private mutating func fitUnit(_ all: [Unit]) {
        let choices = units(among: all)
        misfit = nil
        if let said = saidUnit {
            unit = choices.first { $0.key.lowercased() == said }
            // Said in litres, kept in kilograms: the person decides what was
            // delivered. Nothing is chosen, so nothing can be sent.
            if unit == nil { misfit = said }
        } else if case .existing(let item) = product {
            // The list's own copy of it: `/items` sends a unit without its
            // name, and a picker finds nothing chosen among the others.
            unit = item.defaultUnit.map { own in choices.first { $0.id == own.id } ?? own }
        } else {
            unit = choices.first { $0.key.lowercased() == "kg" }
        }
        fittedUnitID = unit?.id
    }

    /// What to say about a unit that does not fit, or nil.
    var misfitText: String? {
        guard let misfit, unit == nil else { return nil }
        let word = StockUnits.word(misfit)
        guard case .existing(let item) = product, let own = item.defaultUnit else {
            return "Мярката „\(word)“ не може да се избере. Изберете друга."
        }
        return "\(unitWasSaid ? "Казахте" : "Избрахте") „\(word)“, а продуктът се води в\(StockText.space)\(StockUnits.word(own)). "
            + "Изберете мярка и проверете количеството и цената."
    }

    // MARK: - Figures

    var quantity: Decimal? { WireDecimal.typed(quantityText) }

    /// nil when no price is typed, and when it cannot be read.
    var price: Decimal? { priceText.isBlank ? nil : WireDecimal.typed(priceText) }

    /// The purchase can be recorded only when it cost something.
    func offersPurchase(costsAvailable: Bool) -> Bool { costsAvailable && (price ?? 0) > 0 }

    // MARK: - What is missing

    static let expiryMissing = "Изберете срока на годност от етикета."

    /// The fields a reason belongs to, box by box.
    enum Place: Hashable, Sendable { case product, amount, price, delivery, more }

    struct Missing: Equatable, Sendable {
        let place: Place
        let text: String

        init(_ place: Place, _ text: String) {
            self.place = place
            self.text = text
        }
    }

    static let maxQuantity = Decimal(999_999_999_999)
    static let maxUnitPrice = Decimal(9_999_999_999)

    /// Chosen, and kept in a unit nothing can be delivered in (л/дка). The
    /// server takes no other for it, and refuses kilograms with words about
    /// a dose; only another unit on the product itself helps.
    var rateText: String? {
        guard case .existing(let item) = product, let unit = item.defaultUnit, StockUnits.isRate(unit) else { return nil }
        return "Този продукт се води в „\(StockUnits.word(unit))“, а това е норма. Сменете мярката му в сайта."
    }

    /// The first thing that keeps the delivery from being sent, in words.
    func problem(today: Date = Date()) -> String? { missing(today: today)?.text }

    /// The same, with the box it is about.
    func missing(today: Date = Date()) -> Missing? {
        if let text = productProblem { return .init(.product, text) }
        if let text = rateText ?? amountProblem { return .init(.amount, text) }
        if let text = priceProblem { return .init(.price, text) }
        if BgDate.isoDay(day) > BgDate.isoDay(today) { return .init(.delivery, "Датата не може да е в бъдещето.") }
        if supplier.count > 200 { return .init(.delivery, "Името на доставчика е твърде дълго.") }
        if lotCode.count > 120 { return .init(.more, "Номерът на партидата е твърде дълъг.") }
        if hasExpiry, expiry == nil { return .init(.more, Self.expiryMissing) }
        return nil
    }

    private var productProblem: String? {
        switch product {
        case .none:
            return "Изберете продукт."
        case .new:
            if name.isBlank { return "Въведете име на продукта." }
            if name.count > 200 { return "Името е твърде дълго." }
            guard let category else { return "Изберете вид на продукта." }
            guard category == .pesticide else { return nil }
            if registrationText.isBlank { return "Въведете номера на разрешението на препарата." }
            // The server's own limit; past it the answer was only
            // «Проверете данните».
            if registrationText.trimmed.count > 120 { return "Номерът на разрешението е твърде дълъг." }
            guard let days = quarantine, days >= 0 else { return "Въведете карантинния срок в дни." }
            return nil
        case .existing:
            return nil
        }
    }

    private var amountProblem: String? {
        if quantityText.isBlank { return "Въведете количество." }
        guard let quantity else { return "Количеството не е разчетено." }
        if quantity <= 0 { return "Количеството трябва да е над нула." }
        if quantity > Self.maxQuantity { return "Количеството е твърде голямо." }
        return unit == nil ? "Изберете мярка." : nil
    }

    private var priceProblem: String? {
        guard !priceText.isBlank else { return nil }
        guard let price else { return "Цената не е разчетена." }
        if price < 0 { return "Цената не може да е под нула." }
        return price > (priceKind == .each ? Self.maxUnitPrice : Self.maxQuantity) ? "Цената е твърде голяма." : nil
    }

    private var quarantine: Int? { Int(quarantineText.trimmingCharacters(in: .whitespaces)) }

    // MARK: - What is sent

    /// The one request, or nil while something is missing.
    func body(costsAvailable: Bool, today: Date = Date()) -> StockReceiptBody? {
        guard problem(today: today) == nil, let quantity, let unit else { return nil }
        var itemID: String?
        var newItem: StockReceiptBody.NewItem?
        switch product {
        case .none:
            return nil
        case .existing(let item):
            itemID = item.id
        case .new:
            guard let category else { return nil }
            let isPesticide = category == .pesticide
            newItem = .init(name: name.trimmed, category: category.rawValue, defaultUnitId: unit.id,
                            pppRegistrationNo: isPesticide ? registrationText.trimmed : nil,
                            quarantinePeriodDays: isPesticide ? quarantine : nil)
        }
        let price = price
        return StockReceiptBody(
            itemId: itemID, newItem: newItem, quantity: quantity, unitId: unit.id,
            unitCostAmount: priceKind == .each ? price : nil,
            totalCostAmount: priceKind == .total ? price : nil,
            // Always said, as a day: left out, a retry after midnight would
            // be another delivery's body under the first one's key.
            receivedAt: BgDate.isoDay(day),
            expiresAt: hasExpiry ? expiry.map { BgDate.isoDay($0) } : nil,
            lotCode: lotCode.isBlank ? nil : lotCode.trimmed,
            supplier: supplier.isBlank ? nil : supplier.trimmed,
            recordPurchase: offersPurchase(costsAvailable: costsAvailable) && recordsPurchase ? true : nil)
    }
}

private extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
    var isBlank: Bool { trimmed.isEmpty }
}

/// `POST /inventory/receipts`. What is nil is left out of the JSON.
struct StockReceiptBody: Encodable, Equatable, Sendable {
    struct NewItem: Encodable, Equatable, Sendable {
        let name: String
        let category: String
        let defaultUnitId: String
        var pppRegistrationNo: String?
        var quarantinePeriodDays: Int?
    }

    var itemId: String?
    var newItem: NewItem?
    let quantity: Decimal
    let unitId: String
    var unitCostAmount: Decimal?
    var totalCostAmount: Decimal?
    let receivedAt: String
    var expiresAt: String?
    var lotCode: String?
    var supplier: String?
    var recordPurchase: Bool?
}

/// The 201: what the stock was and what it is, in the PRODUCT's unit.
struct StockReceiptAnswer: Decodable, Equatable, Sendable {
    struct Item: Decodable, Equatable, Sendable {
        struct UnitRef: Decodable, Equatable, Sendable { let key: String }
        let name: String
        let unit: UnitRef
    }

    let item: Item
    let onHandBefore: WireDecimal
    let onHandAfter: WireDecimal
    let costEntryId: String?

    var beforeText: String { StockText.amount(onHandBefore.value, StockUnits.word(item.unit.key)) }
    var afterText: String { StockText.amount(onHandAfter.value, StockUnits.word(item.unit.key)) }
}
