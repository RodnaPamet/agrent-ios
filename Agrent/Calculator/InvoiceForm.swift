import Foundation
import Observation

/// «От фактура» while it is on screen: the lines as the person corrects them,
/// the one request they become, and how that ended (#918).
///
/// As «Нова доставка» does (`StockReceiptForm`, #905): when the answer is lost
/// the lines are locked to what was sent, and the only next step is the same
/// request under the same key. A corrected copy would be another request, and
/// could book the invoice twice.
@MainActor
@Observable
final class InvoiceForm: Identifiable {
    /// ONE attempt at the request; the form repeats it (`delays`).
    typealias Send = @Sendable (CostsAPI.Sheet, String) async throws -> Void

    /// Where the lines came from: `InvoiceForms` finds an unanswered form by it.
    let source: String
    var review: InvoiceReview
    private(set) var saving = false
    private(set) var failure: StockWriteFailure?
    private(set) var saved = false

    private let nonce: String
    private let delays: [Duration]
    private let changed: @MainActor () -> Void
    private let send: Send
    /// What was sent, while its answer is lost.
    private var sent: CostsAPI.Sheet?

    init(_ review: InvoiceReview, source: String = InvoiceForms.invoice, nonce: String = UUID().uuidString,
         delays: [Duration] = IdempotentRetry.delays,
         changed: @escaping @MainActor () -> Void = { CostChanges.shared.changed() },
         send: @escaping Send = { _ = try await CostsAPI.createSheet($0, idempotencyKey: $1) }) {
        self.review = review
        self.source = source
        self.nonce = nonce
        self.delays = delays
        self.changed = changed
        self.send = send
    }

    var isUnknown: Bool { failure?.isUnknown == true }

    /// The books may have these lines already, so the form is not thrown away.
    var pending: Bool { !saved && (saving || isUnknown) }

    /// The lines are what was sent, or what is saved: neither may change.
    var locked: Bool { pending || saved }

    var maySave: Bool { !saving && !saved && (isUnknown || review.sheet != nil) }

    /// Saves the lines. True once they are saved.
    @discardableResult
    func save() async -> Bool {
        let previous = failure
        guard maySave, let sheet = isUnknown ? sent : review.sheet else { return false }
        let key = CostIdempotencyKey.mint(nonce: nonce, draft: sheet)
        sent = sheet
        saving = true
        failure = nil
        defer { saving = false }
        // What all the attempts together say, not the last one alone.
        var outcome = previous
        do {
            try await IdempotentRetry.run(
                delays: delays, failed: { outcome = StockWriteFailure($0, after: outcome) }
            ) { try await send(sheet, key) }
            saved = true
            changed()
            return true
        } catch {
            failure = outcome ?? StockWriteFailure(error, after: previous)
            // It may have landed: the list behind reads itself again.
            if isUnknown { changed() }
            return false
        }
    }
}

/// The forms put away with their answer still lost (#918). Opened again from
/// the same place, the person gets that form and not a new one.
@MainActor
@Observable
final class InvoiceForms {
    static let shared = InvoiceForms()

    /// One place for every scanned invoice: a second photo of the same paper
    /// is another file, so nothing but the person can tell they are one. The
    /// unanswered one is settled before the next is read.
    static let invoice = "invoice"

    private var unanswered: [String: InvoiceForm] = [:]

    func unanswered(from source: String = InvoiceForms.invoice) -> InvoiceForm? { unanswered[source] }

    /// The form has gone from the screen.
    func putAway(_ form: InvoiceForm) { unanswered[form.source] = form.pending ? form : nil }

    func reset() { unanswered = [:] }
}
