import Foundation

/// One batch of a product in the shed (`InventoryLotDTO`, agri-saas).
///
/// `id`, the product and the quantity are what the row IS, and a lot without
/// them is not read. Everything else costs only itself.
struct InventoryLot: Decodable, Identifiable, Equatable, Hashable, Sendable {
    struct Product: Decodable, Equatable, Hashable, Sendable {
        let id: String
        let name: String
        let category: String?
    }

    /// No key here: a lot carries the unit's id and symbol only.
    struct UnitRef: Decodable, Equatable, Hashable, Sendable {
        let id: String
        let symbol: String
    }

    let id: String
    let lotCode: String
    let item: Product
    let unit: UnitRef
    /// May be below zero: more was taken out than was ever put in.
    let quantityOnHand: Decimal
    let expiresAt: String?
    let receivedAt: String?
    /// EUR for one of `unit`. nil is «без цена»; 0 is free. Never the same.
    let unitCostAmount: Decimal?
    /// THIS lot under the product's minimum, which says nothing about the
    /// product: two lots of 60 are 120 (`StockProduct.low`).
    let lowStock: Bool

    private enum CodingKeys: String, CodingKey {
        case id, lotCode, item, unit, quantityOnHand, expiresAt, receivedAt, unitCostAmount, lowStock
    }

    init(id: String, lotCode: String, item: Product, unit: UnitRef, quantityOnHand: Decimal,
         expiresAt: String? = nil, receivedAt: String? = nil, unitCostAmount: Decimal? = nil,
         lowStock: Bool = false) {
        self.id = id
        self.lotCode = lotCode
        self.item = item
        self.unit = unit
        self.quantityOnHand = quantityOnHand
        self.expiresAt = expiresAt
        self.receivedAt = receivedAt
        self.unitCostAmount = unitCostAmount
        self.lowStock = lowStock
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        item = try c.decode(Product.self, forKey: .item)
        unit = try c.decode(UnitRef.self, forKey: .unit)
        quantityOnHand = try c.decode(WireDecimal.self, forKey: .quantityOnHand).value
        lotCode = (try? c.decodeIfPresent(String.self, forKey: .lotCode)) ?? ""
        expiresAt = try? c.decodeIfPresent(String.self, forKey: .expiresAt)
        receivedAt = try? c.decodeIfPresent(String.self, forKey: .receivedAt)
        unitCostAmount = (try? c.decodeIfPresent(WireDecimal.self, forKey: .unitCostAmount))?.value
        lowStock = (try? c.decodeIfPresent(Bool.self, forKey: .lowStock)) ?? false
    }

    var unitWord: String { StockUnits.word(unit.symbol) }
    /// Its box's title: «Партида AN-118».
    var heading: String { lotCode.isEmpty ? "Партида" : "Партида \(lotCode)" }

    /// The lot by ear, after an action's name: two lots offer the same
    /// «Преброй», and one without a number has only its day or its amount.
    var spokenName: String {
        if !lotCode.isEmpty { return "партида \(lotCode)" }
        if let received = BgDate.parseInstantOrDay(receivedAt) { return "партида от \(BgDate.full(received))" }
        return "партида с \(amountText)"
    }

    var amountText: String { StockText.amount(quantityOnHand, unitWord) }
    var priceText: String { StockText.price(unitCostAmount, per: unitWord) }
    var expiry: Date? { BgDate.parseInstantOrDay(expiresAt) }
}

/// One page of `GET /inventory/lots?limit=`. The bare GET is an array the
/// server cuts at 200 without saying so, so the phone always pages.
struct InventoryLotsPage: Decodable, Equatable, Sendable {
    struct PageInfo: Decodable, Equatable, Sendable {
        let nextCursor: String?
        let hasNextPage: Bool
    }
    let items: [InventoryLot]
    let pageInfo: PageInfo
    /// A row could not be read and was left out: the totals are not whole.
    var hasUnreadable = false

    /// Where the next page starts, or nil at the end.
    var next: String? { pageInfo.hasNextPage ? pageInfo.nextCursor : nil }
}

extension InventoryLotsPage {
    private enum CodingKeys: String, CodingKey { case items, pageInfo }

    /// Row by row: one lot nobody can read costs itself, not the warehouse.
    init(from decoder: Decoder) throws {
        struct Lossy: Decodable {
            let lot: InventoryLot?
            init(from decoder: Decoder) throws { lot = try? InventoryLot(from: decoder) }
        }
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let rows = try c.decode([Lossy].self, forKey: .items)
        items = rows.compactMap(\.lot)
        hasUnreadable = items.count < rows.count
        pageInfo = try c.decode(PageInfo.self, forKey: .pageInfo)
    }
}

/// What a product's stock is, across its lots.
struct StockProduct: Identifiable, Equatable, Sendable {
    struct Total: Equatable, Sendable {
        let unitID: String
        let unitWord: String
        let quantity: Decimal
        var text: String { StockText.amount(quantity, unitWord) }
    }

    let id: String
    let name: String
    let category: String?
    let lots: [InventoryLot]
    /// One per unit. Kilograms and litres are never added up, and neither
    /// are kilograms and tonnes: the lots say what they were counted in.
    let totals: [Total]
    let low: Bool

    var negative: Bool { totals.contains { $0.quantity < 0 } }
    var totalText: String { totals.map(\.text).joined(separator: ", ") }

    /// The lots by product, by name.
    static func group(_ lots: [InventoryLot], minimums: [String: Minimum] = [:]) -> [StockProduct] {
        Dictionary(grouping: lots, by: \.item.id).map { id, lots in
            let sorted = lots.sorted(by: oldestFirst)
            return StockProduct(id: id, name: sorted[0].item.name, category: sorted[0].item.category,
                                lots: sorted, totals: totals(sorted),
                                low: isLow(sorted, minimum: minimums[id]))
        }
        .sorted {
            let order = $0.name.compare($1.name, options: .caseInsensitive, locale: BgDate.locale)
            return order == .orderedSame ? $0.id < $1.id : order == .orderedAscending
        }
    }

    /// By name, as «Нова доставка» searches; no words is everything.
    static func search(_ words: String, in products: [StockProduct]) -> [StockProduct] {
        let wanted = ProductMatch.normal(words)
        return wanted.isEmpty ? products : products.filter { ProductMatch.normal($0.name).contains(wanted) }
    }

    /// Good through its last day.
    static func isExpired(_ expiry: Date, today: Date = Date()) -> Bool {
        BgDate.isoDay(expiry) < BgDate.isoDay(today)
    }

    /// The product's own minimum, from the catalogue: it is kept in the
    /// product's unit.
    struct Minimum: Equatable, Sendable {
        let quantity: Decimal
        let unitID: String
    }

    /// Whether the PRODUCT is under its minimum.
    ///
    /// The server's flag is per lot, so it is only borrowed when it settles
    /// the question: one lot that is not low means the product is not, and a
    /// product with a single lot is that lot. Several low lots may well add
    /// up to enough, so without the minimum nothing is claimed.
    private static func isLow(_ lots: [InventoryLot], minimum: Minimum?) -> Bool {
        let totals = totals(lots)
        if let minimum, totals.count == 1, totals[0].unitID == minimum.unitID {
            return totals[0].quantity < minimum.quantity
        }
        return lots.count == 1 && lots[0].lowStock
    }

    private static func totals(_ lots: [InventoryLot]) -> [Total] {
        var order: [String] = []
        var sums: [String: (word: String, quantity: Decimal)] = [:]
        for lot in lots {
            if sums[lot.unit.id] == nil { order.append(lot.unit.id) }
            sums[lot.unit.id, default: (lot.unitWord, 0)].quantity += lot.quantityOnHand
        }
        return order.compactMap { id in
            sums[id].map { Total(unitID: id, unitWord: $0.word, quantity: $0.quantity) }
        }
    }

    /// What arrived first is used first, so it is listed first. A used-up
    /// lot goes under those that still have something in them.
    private static func oldestFirst(_ a: InventoryLot, _ b: InventoryLot) -> Bool {
        if (a.quantityOnHand == 0) != (b.quantityOnHand == 0) { return b.quantityOnHand == 0 }
        let (left, right) = (a.receivedAt ?? "", b.receivedAt ?? "")
        return left == right ? a.lotCode < b.lotCode : left < right
    }
}

/// `ItemCategory`, in the words this app already uses for an input («Препарат»,
/// not the web's «Пестицид»).
enum StockCategory: String, CaseIterable, Identifiable, Sendable {
    case fertilizer = "FERTILIZER"
    case pesticide = "PESTICIDE"
    case seed = "SEED"
    case fuel = "FUEL"
    case amendment = "AMENDMENT"
    case produce = "HARVESTED_PRODUCE"
    case other = "OTHER"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .fertilizer: "Тор"
        case .pesticide: "Препарат"
        case .seed: "Семена"
        case .fuel: "Гориво"
        case .amendment: "Подобрител"
        case .produce: "Прибрана продукция"
        case .other: "Друго"
        }
    }

    /// The label for the wire's word; «Друго» for one this build does not know.
    static func label(for wire: String?) -> String {
        (wire.flatMap { StockCategory(rawValue: $0.uppercased()) } ?? .other).label
    }
}
