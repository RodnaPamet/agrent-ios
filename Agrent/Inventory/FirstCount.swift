import Foundation
import Observation

/// `GET /inventory/count` (agri-saas #3889): what there is to count, and from
/// which day the diary deducts.
struct StockCountView: Decodable, Equatable, Sendable {
    struct Unit: Decodable, Equatable, Sendable {
        let id: String
        let key: String
        let symbol: String
        var word: String { StockUnits.word(key) == key ? symbol : StockUnits.word(key) }
    }
    struct Product: Decodable, Equatable, Identifiable, Sendable {
        let itemId: String
        let name: String
        let unit: Unit
        let onHand: WireDecimal
        /// Without one, the count makes the first lot, which can carry a price.
        let hasLots: Bool
        var id: String { itemId }
    }

    /// `YYYY-MM-DD`. nil: nothing is deducted yet.
    let stockUseFrom: String?
    /// Today and tomorrow in Bulgaria, or fewer. Tomorrow is always the last.
    let days: [String]
    /// Work is already recorded for today, so what is on the shelf is what is
    /// left after it.
    let usedToday: Bool
    let products: [Product]
}

struct StockCountBody: Encodable, Equatable, Sendable {
    struct Line: Encodable, Equatable, Sendable {
        let itemId: String
        let quantity: Decimal
        var unitCostAmount: Decimal?
    }
    let from: String
    let lines: [Line]
}

struct StockCountResult: Decodable, Equatable, Sendable {
    struct Product: Decodable, Equatable, Sendable { let itemId: String }
    let stockUseFrom: String
    let products: [Product]
    /// Records from the first day on that came off the store now.
    let settledUses: Int
}

extension InventoryAPI {
    /// «Преброяване» is on for the caller; the routes answer 404 without it.
    static let countFlag = "stock.opening-count"
    static var countPath: String { "\(FarmPath.root)/inventory/count" }

    /// Never from the cache: the figures and the days are today's.
    static func countView() async throws -> StockCountView {
        try await APIClient.shared.decode(try await APIClient.shared.data(for: countPath), as: StockCountView.self)
    }

    /// The same count twice changes nothing, so it carries no key.
    static func saveCount(_ body: StockCountBody) async throws -> StockCountResult {
        let data = try await APIClient.shared.postReturningData(countPath, body: body, idempotencyKey: nil)
        return try await APIClient.shared.decode(data, as: StockCountResult.self)
    }
}

/// «Преброяване» while it is on screen (#906): what is on the shelf becomes
/// what is in the books, and from the chosen day the diary deducts.
///
/// Every field starts empty: one filled with the book's figure would save the
/// old number as a count nobody made. An empty one leaves its product as it
/// is, so half a store can be counted today.
@MainActor
@Observable
final class FirstCount {
    struct Typed: Equatable { var quantity = "", price = "" }

    private(set) var products: [StockCountView.Product]
    let days: [String]
    var from: String
    var typed: [String: Typed] = [:]
    private(set) var saving = false
    private(set) var failure: StockWriteFailure?

    private let send: @Sendable (StockCountBody) async throws -> StockCountResult
    private let delays: [Duration]
    private let changed: @MainActor () -> Void

    init(_ view: StockCountView, delays: [Duration] = IdempotentRetry.delays,
         changed: @escaping @MainActor () -> Void = { StockChanges.shared.changed() },
         send: @escaping @Sendable (StockCountBody) async throws -> StockCountResult = { try await InventoryAPI.saveCount($0) }) {
        products = view.products
        days = view.days
        from = (view.usedToday ? view.days.last : view.days.first) ?? ""
        self.delays = delays
        self.changed = changed
        self.send = send
    }

    /// The count starts tomorrow: what is left after today's work.
    var isAfterWork: Bool { from == days.last }

    subscript(id: String) -> Typed {
        get { typed[id] ?? Typed() }
        set { typed[id] = newValue }
    }

    /// A product of the catalogue with nothing in the store.
    func add(_ item: InputItem) {
        guard let unit = item.defaultUnit, !products.contains(where: { $0.id == item.id }) else { return }
        products.append(.init(itemId: item.id, name: item.name,
                              unit: .init(id: unit.id, key: unit.key, symbol: unit.symbol),
                              onHand: WireDecimal(0), hasLots: false))
    }

    /// What can still be added: harvested produce is counted in its own place.
    func others(_ items: [InputItem]) -> [InputItem] {
        let here = Set(products.map(\.id))
        return items.filter { !here.contains($0.id) && $0.category != "HARVESTED_PRODUCE" && $0.defaultUnit != nil }
    }

    func asksPrice(_ product: StockCountView.Product) -> Bool {
        !product.hasLots && (WireDecimal.typed(self[product.id].quantity) ?? 0) > 0
    }

    /// What is wrong with one product's figures, or nil.
    func problem(_ product: StockCountView.Product) -> String? {
        let typed = self[product.id]
        guard !Self.isBlank(typed.quantity) else { return nil }
        guard let quantity = WireDecimal.typed(typed.quantity), quantity >= 0 else { return "Количеството не е разчетено." }
        if quantity > StockReceiptDraft.maxQuantity { return "Количеството е твърде голямо." }
        guard asksPrice(product), !Self.isBlank(typed.price) else { return nil }
        guard let price = WireDecimal.typed(typed.price), price >= 0 else { return "Цената не е разчетена." }
        return price > StockReceiptDraft.maxUnitPrice ? "Цената е твърде голяма." : nil
    }

    /// nil until something is counted and every figure reads.
    var body: StockCountBody? {
        guard !from.isEmpty, products.allSatisfy({ problem($0) == nil }) else { return nil }
        let lines: [StockCountBody.Line] = products.compactMap { product in
            guard let quantity = WireDecimal.typed(self[product.id].quantity) else { return nil }
            return .init(itemId: product.id, quantity: quantity,
                         unitCostAmount: asksPrice(product) ? WireDecimal.typed(self[product.id].price) : nil)
        }
        return lines.isEmpty ? nil : StockCountBody(from: from, lines: lines)
    }

    /// What the server did, or nil when it was not saved.
    func save() async -> StockCountResult? {
        guard !saving, let body else { return nil }
        let previous = failure
        saving = true
        failure = nil
        defer { saving = false }
        var outcome = previous
        do {
            let result = try await IdempotentRetry.run(
                delays: delays, failed: { outcome = StockWriteFailure($0, after: outcome) }
            ) { try await send(body) }
            changed()
            return result
        } catch {
            failure = outcome ?? StockWriteFailure(error, after: previous)
            if failure?.isUnknown == true { changed() }
            return nil
        }
    }

    private static func isBlank(_ text: String) -> Bool { text.trimmingCharacters(in: .whitespaces).isEmpty }

    /// «Преброени са 3 продукта. Приспаднати са 2 вече записани третирания.»
    nonisolated static func text(_ result: StockCountResult) -> String {
        let counted = result.products.count == 1 ? "Преброен е 1 продукт." : "Преброени са \(result.products.count) продукта."
        return switch result.settledUses {
        case 0: counted
        case 1: "\(counted) Приспаднато е 1 вече записано третиране."
        default: "\(counted) Приспаднати са \(result.settledUses) вече записани третирания."
        }
    }
}
