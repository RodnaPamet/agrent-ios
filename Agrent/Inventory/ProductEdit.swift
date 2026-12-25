import Foundation

/// `GET …/items/{id}`, as much of it as the edit form shows.
struct ProductDetail: Decodable, Equatable, Sendable {
    let id: String
    let name: String
    let category: String?
    /// In the product's own unit. nil: nobody asked to be warned.
    let reorderLevel: WireDecimal?
    let quarantinePeriodDays: Int?
    /// The unit its stock and its minimum are in.
    var defaultUnitID: String? = nil

    private enum CodingKeys: String, CodingKey {
        case id, name, category, reorderLevel, quarantinePeriodDays
        case defaultUnitID = "defaultUnitId"
    }
}

/// What a product's edit form holds, with the assistant's changes laid over
/// what the product says now (#907).
struct ProductEdit: Equatable {
    var name: String
    var minimumText: String
    var quarantineText: String
    private(set) var proposed = ProposedLines()
    private let original: ProductDetail

    /// `unitSymbol` comes with the proposal: the product's route names the
    /// unit by id only.
    init(_ product: ProductDetail, proposed changes: [AssistantProposal.FieldChange] = [], unitSymbol: String? = nil) {
        original = product
        name = product.name
        minimumText = product.reorderLevel.map { NewListingView.fieldText($0.value) } ?? ""
        quarantineText = product.quarantinePeriodDays.map(String.init) ?? ""
        for change in changes { apply(change, unit: unitSymbol.map { StockText.space + StockUnits.word($0) } ?? "") }
    }

    private mutating func apply(_ change: AssistantProposal.FieldChange, unit: String) {
        guard let to = change.to else { return }
        switch change.field {
        case "newName":
            guard let text = to.text, !text.isEmpty,
                  proposed.takes(change, over: .text(name), as: "Името") else { return }
            name = text
            proposed.add(change.field, "Име: \(text)")
        case "minimumStock":
            guard proposed.takes(change, over: original.reorderLevel.map { .number($0.value) } ?? .empty,
                                 as: "Минималната наличност") else { return }
            minimumText = to.number.map(NewListingView.fieldText) ?? ""
            proposed.add(change.field, to.number.map { "Минимална наличност: \(StockText.number($0))\(unit)" }
                         ?? "Без минимална наличност")
        case "quarantineDays":
            guard proposed.takes(change, over: original.quarantinePeriodDays.map { .number(Decimal($0)) } ?? .empty,
                                 as: "Карантинният срок") else { return }
            quarantineText = to.number.map(NewListingView.fieldText) ?? ""
            proposed.add(change.field, to.number.map { "Карантинен срок: \(StockText.number($0))\(StockText.space)дни" }
                         ?? "Без карантинен срок")
        default:
            return
        }
    }

    /// A waiting time is a pesticide's; on another product only when it has
    /// one already, or was asked for.
    var asksQuarantine: Bool {
        isPesticide || original.quarantinePeriodDays != nil || !quarantineText.isEmpty
    }

    private var isPesticide: Bool { original.category?.uppercased() == StockCategory.pesticide.rawValue }

    /// Why it cannot be saved, or nil.
    var problem: String? {
        if Self.trimmed(name).isEmpty { return "Напишете име." }
        if Self.trimmed(name).count > Self.maxName { return "Името е твърде дълго." }
        if !Self.trimmed(minimumText).isEmpty, minimum == nil { return "Проверете минималната наличност." }
        if !Self.trimmed(quarantineText).isEmpty, quarantine == nil {
            return "Карантинният срок е цял брой дни."
        }
        // The server refuses it too: a spraying is recorded with it.
        if isPesticide, quarantine == nil, original.quarantinePeriodDays != nil {
            return "Препарат не може да остане без карантинен срок."
        }
        return nil
    }

    static let maxName = 200

    private var minimum: Decimal? { WireDecimal.typed(minimumText).flatMap { $0 >= 0 ? $0 : nil } }
    private var quarantine: Int? { Int(Self.trimmed(quarantineText)).flatMap { $0 >= 0 ? $0 : nil } }

    /// Only what differs from the product as it was read.
    var patch: Patch {
        var patch = Patch()
        if Self.trimmed(name) != original.name { patch.name = Self.trimmed(name) }
        if minimum != original.reorderLevel?.value { patch.minimum = .some(minimum) }
        if quarantine != original.quarantinePeriodDays { patch.quarantine = .some(quarantine) }
        return patch
    }

    private static func trimmed(_ text: String) -> String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

    /// `PATCH …/items/{id}`. The outer nil leaves a field alone, the inner
    /// one empties it.
    struct Patch: Encodable, Equatable, Sendable {
        var name: String?
        var minimum: Decimal??
        var quarantine: Int??

        var isEmpty: Bool { self == Patch() }

        private enum CodingKeys: String, CodingKey {
            case name
            case minimum = "reorderLevel"
            case quarantine = "quarantinePeriodDays"
        }

        func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encodeIfPresent(name, forKey: .name)
            if let minimum { try c.encode(minimum, forKey: .minimum) }
            if let quarantine { try c.encode(quarantine, forKey: .quarantine) }
        }
    }
}
