import SwiftUI

/// What saving a treatment would take from «Склад», and what it costs
/// (agri-saas #4007): the server's figures, by the rule it saves with. Read and
/// not reserved.
struct StockUsePreview: Decodable, Equatable, Sendable {
    let status: String
    let used: Double?
    /// On hand over all of the product's lots. `after` is below zero when
    /// there is not enough, which does not stop the record.
    let before: Double?
    let after: Double?
    let unit: RecordStock.Unit?
    /// EUR. nil when a part of it has no price: said as such, never 0.
    let cost: Double?
    /// Of a correction (agri-saas #4010): what the treatment has taken of this
    /// product so far. `before` is the store as it is now.
    var earlier: Earlier? = nil
    /// What goes back and is not replaced: the product recorded by mistake.
    var returned: [Returned]? = nil

    struct Earlier: Decodable, Equatable, Sendable {
        let used: Double
        let cost: Double?
    }

    struct Returned: Decodable, Equatable, Sendable {
        let product: String
        let quantity: Double
        let unit: RecordStock.Unit
    }

    /// A correction that leaves the store and the cost as they are.
    private var changesNothing: Bool {
        guard let earlier, let used, returned?.isEmpty ?? true else { return false }
        return earlier.used == used && earlier.cost == cost && before == after
    }

    /// «20 литра Раундъп», or nil.
    var givenBack: String? {
        guard let returned, !returned.isEmpty else { return nil }
        return returned.map { "\(RecordStock.amount($0.quantity, $0.unit)) \($0.product)" }.joined(separator: ", ")
    }

    private func soFar(_ unit: RecordStock.Unit) -> String {
        earlier.map { ", досега \(RecordStock.amount($0.used, unit))" } ?? ""
    }

    /// «80 литра. В склада: 112 → 82 литра», or nil when nothing is taken.
    var change: String? {
        guard let used, let before, let after, let unit else { return nil }
        return "\(RecordStock.amount(used, unit))\(soFar(unit)). В склада: \(Self.figure(before)) → \(RecordStock.amount(after, unit))"
    }

    /// The arrow in words: VoiceOver says it as a symbol, or not at all.
    var spokenChange: String? {
        guard let used, let before, let after, let unit else { return nil }
        return "\(RecordStock.amount(used, unit))\(soFar(unit)). В склада са \(RecordStock.amount(before, unit)), остават \(RecordStock.amount(after, unit))"
    }

    var costText: String? {
        guard change != nil else { return nil }
        let was = earlier.map { ", досега \(Self.money($0.cost))" } ?? ""
        return Self.money(cost) + was
    }

    private static func money(_ cost: Double?) -> String {
        guard let cost else { return StockText.noPrice }
        let figure = cost.formatted(.number.precision(.fractionLength(2)).grouping(.automatic).locale(BgDate.locale))
        return "\(figure)\(StockText.space)EUR"
    }

    var problem: String? {
        RecordStock.problem(status, shortBy: after.map { max(0, -$0) }, unit: unit)
    }

    /// A farm that does not deduct is told nothing, as on a saved record.
    var saysSomething: Bool { !changesNothing && (change != nil || problem != nil || givenBack != nil) }

    private static func figure(_ value: Double) -> String { StockText.number(Decimal(value)) }
}

/// The use to ask about, or nil when it cannot be said whole: a product the
/// farm does not have yet, a parcel without an area.
struct PlannedStockUse: Hashable, Sendable {
    let itemID: String
    let dose: Decimal
    let doseUnitKey: String
    let hectares: Double
    let day: Date
    /// The treatment being corrected; nil for a new one.
    let correcting: String?

    init?(_ record: TreatmentRecord, item: InputItem?, doseUnit: Unit?, total: TreatmentPlace.Total) {
        guard record.activity == nil, let item, let doseUnit,
              total.withoutArea == 0, total.area.wireHectares > 0 else { return nil }
        itemID = item.id
        dose = record.dose
        doseUnitKey = doseUnit.key
        hectares = total.area.wireHectares
        day = record.date
        correcting = nil
    }

    /// A correction, when it touches what was used. Asked under the treatment's
    /// handle: what it has taken goes back first.
    init?(_ draft: TreatmentCorrection.Draft, units: [Unit]) {
        let moves: Set<TreatmentCorrection.Body.Field> = [.occurredOn, .productItemId, .doseValue, .doseUnitId, .parcels]
        let areas = draft.chosenParcels.map { draft.area(of: $0.id).area?.wireHectares ?? $0.areaHa }
        guard !moves.isDisjoint(with: draft.changed), let dose = draft.dose, dose > 0,
              let unit = units.first(where: { $0.id == draft.doseUnit.id }),
              !areas.isEmpty, areas.allSatisfy({ ($0 ?? 0) > 0 }) else { return nil }
        itemID = draft.product?.id ?? draft.original.productItemId
        self.dose = dose
        doseUnitKey = unit.key
        hectares = areas.compactMap(\.self).reduce(0, +)
        day = draft.date
        correcting = draft.original.treatmentGroupId
    }

    var path: String {
        // A sum of areas carries the noise of its additions.
        let area = (hectares * 1_000_000).rounded() / 1_000_000
        return InventoryAPI.usePreviewPath(itemID)
            + "?dose=\(dose.description)&unit=\(URLEscape.queryValue(doseUnitKey))&areaHa=\(area)&day=\(BgDate.isoDay(day))"
            + (correcting.map { "&correcting=\(URLEscape.queryValue($0))" } ?? "")
    }
}

/// «От склада» and «Струва» on the check. Nothing without an answer: the record
/// is kept without a signal too, so it is never waited for. The check reads it:
/// rows that show nothing yet would never start a read of their own.
struct StockUseRows: View {
    let preview: StockUsePreview?

    var body: some View {
        if let preview, preview.saysSomething {
            if let back = preview.givenBack { ValueRow("Връща се в склада") { Text(back) } }
            if let change = preview.change {
                ValueRow("От склада") { Text(change).accessibilityLabel(preview.spokenChange ?? change) }
            }
            if let problem = preview.problem {
                Label(problem, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(Palette.warning)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let cost = preview.costText { ValueRow("Струва") { Text(cost) } }
        }
    }
}
