import Foundation
import Observation

/// «Нова доставка» while it is on screen (#905): the draft, the one request
/// it becomes, and how that ended.
@MainActor
@Observable
final class StockReceiptForm {
    /// `answer` is nil when the delivery was saved and the figures could not
    /// be read: the fact is said, the figures are not made up.
    struct Saved: Equatable, Sendable { let answer: StockReceiptAnswer? }

    typealias Send = @Sendable (StockReceiptBody, String) async throws -> StockReceiptAnswer?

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
    /// What was sent, while its answer is lost. The retry sends THIS and not
    /// the fields: the same body under the same key.
    private var sent: StockReceiptBody?

    /// - Parameters:
    ///   - nonce: the conversation passes the turn's id, so a delivery whose
    ///     answer was lost, opened again from the same button, is the same
    ///     delivery to the server.
    ///   - presetID: a product's own «Нова доставка».
    init(
        proposed: AssistantProposal.StockReceiptFields? = nil,
        presetID: String? = nil,
        nonce: String = UUID().uuidString,
        send: Send? = nil
    ) {
        draft = proposed.map { StockReceiptDraft(proposed: $0) } ?? StockReceiptDraft()
        awaitsMatch = proposed != nil || presetID != nil
        self.presetID = presetID
        self.nonce = nonce
        self.send = send ?? { body, key in
            try await IdempotentRetry.run { try await InventoryAPI.receive(body, idempotencyKey: key) }
        }
    }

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

    /// Why it cannot be sent yet, or nil.
    func problem(among items: [InputItem]) -> String? {
        if failure?.isUnknown == true { return nil }
        if draft.product == .new, case .exact = ProductMatch.of(draft.name, in: items) {
            return "Вече имате продукт с това име. Изберете него."
        }
        return draft.problem()
    }

    /// Saves the delivery. True once it is saved.
    @discardableResult
    func save(costsAvailable: Bool) async -> Bool {
        guard !saving, saved == nil else { return false }
        let previous = failure
        let retried = previous?.isUnknown == true ? sent : nil
        guard let body = retried ?? draft.body(costsAvailable: costsAvailable) else { return false }
        sent = body
        saving = true
        failure = nil
        defer { saving = false }
        do {
            saved = Saved(answer: try await send(body, CostIdempotencyKey.mint(nonce: nonce, draft: body)))
            return true
        } catch {
            failure = StockWriteFailure(error, after: previous)
            return false
        }
    }
}
