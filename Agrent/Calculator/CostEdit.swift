import Foundation

/// What an expense's edit form holds, with the assistant's changes laid over
/// what the expense says now (#907).
struct CostEdit: Equatable {
    var amountText: String
    var category: CostCategory
    var day: Date
    var supplier: String
    var details: String
    private(set) var proposed = ProposedLines()
    private let original: CostEntry

    init(_ cost: CostEntry, proposed changes: [AssistantProposal.FieldChange] = [], now: Date = Date()) {
        original = cost
        amountText = NewListingView.fieldText(cost.amount.value)
        category = cost.category
        day = cost.incurredOn
        supplier = cost.supplier ?? ""
        details = cost.description ?? ""
        for change in changes { apply(change, now: now) }
    }

    /// A field this form has no place for is skipped, not guessed at.
    private mutating func apply(_ change: AssistantProposal.FieldChange, now: Date) {
        guard let to = change.to else { return }
        switch change.field {
        case "amount":
            guard let amount = to.number,
                  proposed.takes(change, over: .number(original.amount.value), as: "Сумата") else { return }
            amountText = NewListingView.fieldText(amount)
            proposed.add(change.field, "Сума: \(amountText) \(original.currency)")
        case "category":
            guard let chosen = to.text.flatMap(CostCategory.init(rawValue:)), CostCategory.selectable.contains(chosen),
                  proposed.takes(change, over: .text(original.category.rawValue), as: "Видът") else { return }
            category = chosen
            proposed.add(change.field, "Вид: \(chosen.label)")
        case "date":
            guard let chosen = to.text.flatMap(BgDate.parseISODay),
                  proposed.takes(change, over: .text(BgDate.isoDay(original.incurredOn)), as: "Датата")
            else { return }
            day = chosen
            proposed.add(change.field, "Дата: \(BgDate.rowDay(chosen, now: now))")
        case "supplier":
            guard let text = to.text, proposed.takes(change, over: .text(supplier), as: "Доставчикът") else { return }
            supplier = text
            proposed.add(change.field, text.isEmpty ? "Без доставчик" : "Доставчик: \(text)")
        case "description":
            guard let text = to.text, proposed.takes(change, over: .text(details), as: "Бележката") else { return }
            details = text
            proposed.add(change.field, text.isEmpty ? "Бележката е изчистена" : "Нова бележка")
        default:
            return
        }
    }

    /// Why it cannot be saved, or nil.
    var problem: String? {
        guard let amount = WireDecimal.typed(amountText), amount > 0, amount <= CreateCostEntry.maxAmount else {
            return "Сумата трябва да е по-голяма от нула."
        }
        if Self.trimmed(supplier).count > Self.maxSupplier { return "Доставчикът е твърде дълъг." }
        if Self.trimmed(details).count > Self.maxDetails { return "Бележката е твърде дълга." }
        return nil
    }

    /// The server's own limits (`UpdateCostEntrySchema`).
    static let maxSupplier = 200
    static let maxDetails = 8000

    /// Only what differs from the expense as it was read.
    var patch: Patch {
        var patch = Patch()
        if let amount = WireDecimal.typed(amountText), amount != original.amount.value { patch.amount = amount }
        if category != original.category { patch.category = category.rawValue }
        if BgDate.isoDay(day) != BgDate.isoDay(original.incurredOn) { patch.incurredOn = BgDate.isoDay(day) }
        if Self.trimmed(supplier) != Self.trimmed(original.supplier ?? "") { patch.supplier = Self.trimmed(supplier) }
        if Self.trimmed(details) != Self.trimmed(original.description ?? "") { patch.details = Self.trimmed(details) }
        return patch
    }

    private static func trimmed(_ text: String) -> String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

    /// `PATCH …/costs/{id}`. A key that is not there leaves the field alone;
    /// null empties it, which is what a cleared text is sent as.
    struct Patch: Encodable, Equatable, Sendable {
        var amount: Decimal?
        var category: String?
        var incurredOn: String?
        var supplier: String?
        var details: String?

        var isEmpty: Bool { self == Patch() }

        private enum CodingKeys: String, CodingKey {
            case amount, category, incurredOn, supplier
            case details = "description"
        }

        func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encodeIfPresent(amount, forKey: .amount)
            try c.encodeIfPresent(category, forKey: .category)
            try c.encodeIfPresent(incurredOn, forKey: .incurredOn)
            if let supplier { try c.encode(supplier.isEmpty ? nil : supplier, forKey: .supplier) }
            if let details { try c.encode(details.isEmpty ? nil : details, forKey: .details) }
        }
    }
}
