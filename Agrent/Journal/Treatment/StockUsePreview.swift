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

    /// «80 литра. В склада: 112 → 82 литра», or nil when nothing is taken.
    var change: String? {
        guard let used, let before, let after, let unit else { return nil }
        return "\(RecordStock.amount(used, unit)). В склада: \(Self.figure(before)) → \(RecordStock.amount(after, unit))"
    }

    /// The arrow in words: VoiceOver says it as a symbol, or not at all.
    var spokenChange: String? {
        guard let used, let before, let after, let unit else { return nil }
        return "\(RecordStock.amount(used, unit)). В склада са \(RecordStock.amount(before, unit)), остават \(RecordStock.amount(after, unit))"
    }

    var costText: String? {
        guard change != nil else { return nil }
        guard let cost else { return StockText.noPrice }
        let figure = cost.formatted(.number.precision(.fractionLength(2)).grouping(.automatic).locale(BgDate.locale))
        return "\(figure)\(StockText.space)EUR"
    }

    var problem: String? {
        RecordStock.problem(status, shortBy: after.map { max(0, -$0) }, unit: unit)
    }

    /// A farm that does not deduct is told nothing, as on a saved record.
    var saysSomething: Bool { change != nil || problem != nil }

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

    init?(_ record: TreatmentRecord, item: InputItem?, doseUnit: Unit?, total: TreatmentPlace.Total) {
        guard record.activity == nil, let item, let doseUnit,
              total.withoutArea == 0, total.area.wireHectares > 0 else { return nil }
        itemID = item.id
        dose = record.dose
        doseUnitKey = doseUnit.key
        hectares = total.area.wireHectares
        day = record.date
    }

    var path: String {
        // A sum of areas carries the noise of its additions.
        let area = (hectares * 1_000_000).rounded() / 1_000_000
        return "\(FarmPath.root)/items/\(URLEscape.segment(itemID))/use-preview"
            + "?dose=\(dose.description)&unit=\(URLEscape.queryValue(doseUnitKey))&areaHa=\(area)&day=\(BgDate.isoDay(day))"
    }
}

/// «От склада» and «Струва» on the check. Nothing without an answer: the record
/// is kept without a signal too, so it is never waited for. The check reads it:
/// rows that show nothing yet would never start a read of their own.
struct StockUseRows: View {
    let preview: StockUsePreview?

    var body: some View {
        if let preview, preview.saysSomething {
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
