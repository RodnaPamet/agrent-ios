import SwiftUI

/// What left the store as inputs, at each lot's price (agri-saas #3888): a cost
/// of USE. It is inside the crops' costs already, and it is not what was PAID,
/// so it is never added to either.
struct StockUse: Decodable, Equatable, Sendable {
    struct Part: Decodable, Equatable, Sendable {
        let category: CostCategory
        let amount: Double
    }
    struct CropPart: Decodable, Equatable, Sendable {
        /// nil: a parcel with no crop recorded for that year.
        let commodity: String?
        let amount: Double
    }
    /// Used stock the farmer's own typed cost stands for.
    struct Replaced: Decodable, Equatable, Sendable {
        let commodity: String
        let category: CostCategory
        let amount: Double
    }
    struct Unpriced: Decodable, Equatable, Sendable {
        let count: Int
        let products: [String]
    }

    let total: Double
    let currency: String
    let byCategory: [Part]
    let byCrop: [CropPart]
    let unpriced: Unpriced
    let withoutParcel: Double
    let replacedByTyped: [Replaced]

    /// Used on land no crop on the screen carries.
    var withoutCrop: Double { byCrop.first { $0.commodity == nil }?.amount ?? 0 }
    var isEmpty: Bool { byCategory.isEmpty && unpriced.count == 0 }

    func replaced(for commodity: String) -> [Replaced] { replacedByTyped.filter { $0.commodity == commodity } }
}

/// «Използвано от склада» in the box «Разходи», folded: its kinds explain a
/// cost already counted and are not one more.
struct StockUseFold: View {
    let parts: [StockUse.Part]
    let currency: String
    var replaced: [StockUse.Replaced] = []
    /// The farm's alone: what no crop carries, and what has no price.
    var farm: StockUse?

    @State private var open = false

    /// In cents: money printed beside its own parts.
    private var total: Double { parts.reduce(0) { $0 + ($1.amount * 100).rounded() } / 100 }

    var body: some View {
        if parts.isEmpty {
            // Used, and none of it has a price: no figure, for 0 would be one.
            ValueRow(Self.title) { Text("без цена") }
        } else {
            DisclosureGroup(isExpanded: $open) {
                ForEach(parts, id: \.category) { row($0.category.label, $0.amount) }
                if let farm {
                    if farm.withoutCrop > 0 { row("На парцел без позната култура", farm.withoutCrop) }
                    if farm.withoutParcel > 0 { row("Без парцел", farm.withoutParcel) }
                }
                ForEach(replaced, id: \.self) { part in
                    row("Заменено от въведен разход: \(part.name(withCrop: farm != nil))", part.amount)
                }
                note(Self.explanation)
            } label: {
                ValueRow(Self.title) { Text(Money.text(total, currency)) }
            }
        }
        if let unpriced = farm?.unpriced, unpriced.count > 0 { note(Self.unpricedText(unpriced)) }
    }

    private func row(_ title: String, _ amount: Double) -> some View {
        ValueRow(title) { Text(Money.text(amount, currency)) }
    }

    private func note(_ text: String) -> some View {
        Text(text)
            .font(.footnote)
            .foregroundStyle(Palette.secondaryText)
            .fixedSize(horizontal: false, vertical: true)
    }

    static let title = "Използвано от склада"
    static let explanation = "Каквото е излязло от склада, по цената на партидата. "
        + "Разходът на културите вече го включва. Не го събирайте с платеното."

    /// Up to three products by name: where to go is «Склад», not this list.
    nonisolated static func unpricedText(_ unpriced: StockUse.Unpriced) -> String {
        let names = unpriced.products.prefix(3).joined(separator: ", ")
        let more = unpriced.products.count > 3 ? " и други" : ""
        return "Без цена: \(names.isEmpty ? "\(unpriced.count)" : names + more). Не е в сумата. Въведете цената в „Склад“."
    }
}

extension StockUse.Replaced: Hashable {
    func hash(into hasher: inout Hasher) {
        hasher.combine(commodity)
        hasher.combine(category)
    }

    func name(withCrop: Bool) -> String {
        guard withCrop else { return category.label }
        return "\(CommodityName.canonical(commodity) ?? commodity), \(category.label.lowercased())"
    }
}
