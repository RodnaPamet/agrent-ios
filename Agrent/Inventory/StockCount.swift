import Foundation
import Observation

/// «Преброй» (#905): the person types what is there, and the server is sent
/// the DIFFERENCE, because its adjustment adds to the lot.
///
/// So the figure it is taken from must be today's. The lot is read again
/// just before sending; when it has moved since the page was drawn (a
/// spraying was written meanwhile), nothing is sent and the person sees the
/// new figure first.
@MainActor
@Observable
final class StockCount {
    struct Calls: Sendable {
        var lot: @Sendable (_ id: String) async throws -> InventoryLot = { try await InventoryAPI.lot($0) }
        var adjust: @Sendable (_ id: String, _ change: InventoryAPI.Adjustment, _ key: String) async throws -> Void = { id, change, key in
            try await IdempotentRetry.run { try await InventoryAPI.adjust(id, change, idempotencyKey: key) }
        }
    }

    static let usualReason = "Преброяване"

    private(set) var lot: InventoryLot
    var countedText = ""
    var reason = StockCount.usualReason
    private(set) var saving = false
    private(set) var failure: StockWriteFailure?
    /// The lot moved while the sheet was open: the new figure is on screen
    /// and the person decides again.
    private(set) var moved = false

    private let nonce: String
    private let calls: Calls
    /// What was sent, while its answer is lost.
    private var sent: InventoryAPI.Adjustment?

    init(lot: InventoryLot, nonce: String = UUID().uuidString, calls: Calls = Calls()) {
        self.lot = lot
        self.nonce = nonce
        self.calls = calls
    }

    var locked: Bool { saving || failure?.isUnknown == true }

    var counted: Decimal? { WireDecimal.typed(countedText) }

    /// What goes to the server, or nil while there is nothing to send.
    var difference: Decimal? { counted.map { $0 - lot.quantityOnHand } }

    /// «с 22,5 кг по-малко» / «с 3 кг повече».
    var differenceText: String? {
        guard problem == nil, let difference else { return nil }
        let amount = StockText.amount(abs(difference), lot.unitWord)
        return difference < 0 ? "С \(amount) по-малко от записаното." : "С \(amount) повече от записаното."
    }

    var problem: String? {
        if failure?.isUnknown == true { return nil }
        if countedText.trimmingCharacters(in: .whitespaces).isEmpty { return "Въведете колко има." }
        guard let counted else { return "Количеството не е разчетено." }
        if counted < 0 { return "Количеството не може да е под нула." }
        if counted > StockReceiptDraft.maxQuantity { return "Количеството е твърде голямо." }
        if counted == lot.quantityOnHand { return "Толкова е и записано. Няма какво да се променя." }
        if reasonText.isEmpty { return "Въведете причина." }
        if reasonText.count > 500 { return "Причината е твърде дълга." }
        return nil
    }

    private var reasonText: String { reason.trimmingCharacters(in: .whitespacesAndNewlines) }

    /// True once the count is in the books.
    func save() async -> Bool {
        guard !saving else { return false }
        let previous = failure
        guard problem == nil else { return false }
        saving = true
        failure = nil
        moved = false
        defer { saving = false }
        do {
            let change: InventoryAPI.Adjustment
            if previous?.isUnknown == true, let sent {
                // Not read again: the lot may already carry this change, and
                // the same key is what says so.
                change = sent
            } else {
                guard let fresh = await current() else { return false }
                if fresh.quantityOnHand != lot.quantityOnHand {
                    lot = fresh
                    moved = true
                    return false
                }
                guard let difference else { return false }
                change = InventoryAPI.Adjustment(delta: difference, reason: reasonText)
                sent = change
            }
            try await calls.adjust(lot.id, change, CostIdempotencyKey.mint(nonce: nonce, draft: change))
            return true
        } catch {
            failure = StockWriteFailure(error, after: previous)
            return false
        }
    }

    /// The lot as it is now. A read that fails is a count that was not sent.
    private func current() async -> InventoryLot? {
        do {
            return try await calls.lot(lot.id)
        } catch {
            failure = .notSaved(UserMessage.text(for: error))
            return nil
        }
    }
}

/// «Въведи цена» as typed: nil in `changed` is a price taken away.
enum StockPrice {
    enum Entry: Equatable, Sendable {
        case problem(String)
        case changed(Decimal?)
    }

    static func read(_ text: String, had: Decimal?) -> Entry {
        if text.trimmingCharacters(in: .whitespaces).isEmpty {
            return had == nil ? .problem("Въведете цена.") : .changed(nil)
        }
        guard let price = WireDecimal.typed(text) else { return .problem("Цената не е разчетена.") }
        if price < 0 { return .problem("Цената не може да е под нула.") }
        if price > StockReceiptDraft.maxUnitPrice { return .problem("Цената е твърде голяма.") }
        if price == had { return .problem("Цената е същата.") }
        return .changed(price)
    }
}
