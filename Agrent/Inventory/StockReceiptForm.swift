import Foundation
import Observation

/// «Нова доставка» while it is on screen (#905): the draft, the one request
/// it becomes, and how that ended.
@MainActor
@Observable
final class StockReceiptForm {
    /// ONE attempt at the request; the form repeats it (`delays`).
    typealias Send = @Sendable (StockReceiptBody, String) async throws -> StockReceiptAnswer?

    /// `answer` is nil when the delivery was saved and the figures could not
    /// be read: the fact is said, the figures are not made up.
    struct Saved: Equatable, Sendable { let answer: StockReceiptAnswer? }

    var draft: StockReceiptDraft
    private(set) var saving = false
    private(set) var failure: StockWriteFailure?
    private(set) var saved: Saved?
    /// The draft came from the conversation and has not met the farm's
    /// products yet.
    private(set) var awaitsMatch: Bool
    /// The conversation's name is nobody's exactly: the near ones are shown.
    private(set) var onlyNear = false

    private let nonce: String
    private let presetID: String?
    private let send: Send
    private let delays: [Duration]
    private let changed: @MainActor () -> Void
    /// What was sent, while its answer is lost. The retry sends THIS and not
    /// the fields: the same body under the same key.
    private var sent: StockReceiptBody?

    /// - Parameters:
    ///   - presetID: a product's own «Нова доставка».
    ///   - nonce: half of the key; the body is the other half
    ///     (`CostIdempotencyKey`). So a form filled in anew under the same
    ///     nonce is NOT the same delivery: one product more in the list, or
    ///     one field changed, is another body and another key. What makes a
    ///     lost delivery the same one when it is opened again is this form
    ///     itself, kept with what it sent (`AssistantStore.deliveryForm`).
    ///   - delays: between the attempts one tap makes.
    ///   - changed: the shelves are not what they were, or may not be.
    init(
        proposed: AssistantProposal.StockReceiptFields? = nil,
        presetID: String? = nil,
        nonce: String = UUID().uuidString,
        delays: [Duration] = IdempotentRetry.delays,
        changed: @escaping @MainActor () -> Void = { StockChanges.shared.changed() },
        send: @escaping Send = { try await InventoryAPI.receive($0, idempotencyKey: $1) }
    ) {
        draft = proposed.map { StockReceiptDraft(proposed: $0) } ?? StockReceiptDraft()
        awaitsMatch = proposed != nil || presetID != nil
        self.presetID = presetID
        self.nonce = nonce
        self.delays = delays
        self.changed = changed
        self.send = send
    }

    /// On its way, or sent with the answer lost: what is on screen may be in
    /// the books already, so this form is not thrown away.
    var pending: Bool { saved == nil && (saving || failure?.isUnknown == true) }

    /// The fields are what was sent, or what is saved: neither may change.
    var locked: Bool { saving || failure?.isUnknown == true || saved != nil }

    /// The words from the conversation against the farm's products, ONCE:
    /// after that the person has the form, and a later read of the list must
    /// not choose over them.
    func meet(_ items: [InputItem], units: [Unit]) {
        guard awaitsMatch else { return }
        awaitsMatch = false
        if let presetID {
            if let item = items.first(where: { $0.id == presetID }) { draft.choose(item, units: units) }
        } else {
            draft.match(items, units: units)
            onlyNear = draft.product == .none && !draft.name.isEmpty
        }
    }

    /// The list as the server has it NOW, after it refused the delivery: a
    /// chosen product that is no longer there would only be refused again.
    func dropProduct(missingFrom items: [InputItem]) {
        guard !locked, case .existing(let item) = draft.product,
              !items.contains(where: { $0.id == item.id }) else { return }
        draft.clearProduct()
    }

    /// Why it cannot be sent yet, and beside which fields to say it, or nil.
    func missing(among items: [InputItem]) -> StockReceiptDraft.Missing? {
        if failure?.isUnknown == true { return nil }
        if draft.product == .new, case .exact = ProductMatch.of(draft.name, in: items) {
            return .init(.product, "Вече имате продукт с това име. Изберете него.")
        }
        return draft.missing()
    }

    func problem(among items: [InputItem]) -> String? { missing(among: items)?.text }

    /// Saves the delivery. True once it is saved.
    @discardableResult
    func save(costsAvailable: Bool) async -> Bool {
        guard !saving, saved == nil else { return false }
        let previous = failure
        let retried = previous?.isUnknown == true ? sent : nil
        guard let body = retried ?? draft.body(costsAvailable: costsAvailable) else { return false }
        let key = CostIdempotencyKey.mint(nonce: nonce, draft: body)
        sent = body
        saving = true
        failure = nil
        defer { saving = false }
        // What all the attempts together say, not the last one alone.
        var outcome = previous
        do {
            saved = Saved(answer: try await IdempotentRetry.run(
                delays: delays, failed: { outcome = StockWriteFailure($0, after: outcome) }
            ) { try await send(body, key) })
            changed()
            return true
        } catch {
            failure = outcome ?? StockWriteFailure(error, after: previous)
            if failure?.isUnknown == true { changed() }
            return false
        }
    }
}
