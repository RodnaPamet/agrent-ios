import Foundation

/// The assistant's changes laid over a diary record's correction form, after
/// the record is read (#907). What the form shows afterwards is what the
/// person checks, field by field, before «Запази».
extension TreatmentCorrection.Draft {
    /// `units` and `catalogue` name what was said by id, which is how a
    /// correction is sent. A product the catalogue does not have stays in the
    /// field, and the form says why it cannot be saved.
    mutating func apply(_ changes: [AssistantProposal.FieldChange], units: [Unit], catalogue: [InputItem]?,
                        now: Date = Date()) -> ProposedLines {
        var proposed = ProposedLines()
        name(units: units)
        for change in changes { apply(change, units: units, to: &proposed, now: now) }
        resolve(in: catalogue)
        return proposed
    }

    private mutating func apply(_ change: AssistantProposal.FieldChange, units: [Unit],
                                to proposed: inout ProposedLines, now: Date) {
        if let parcels = change.parcels {
            proposed.takesParcels(parcels, of: change.field, listed: Set(self.parcels.map(\.id)), chosen: &chosen)
            return
        }
        guard let to = change.to else { return }
        switch change.field {
        case "date":
            guard let day = proposed.takesDay(change, over: original.occurredOn, now: now) else { return }
            date = day
        case "productName":
            guard let name = to.text, !name.isEmpty,
                  proposed.takes(change, over: .text(original.productName), as: "Продуктът") else { return }
            productText = name
            proposed.add(change.field, "\(kind.inputLabel): \(name)")
        case "dose":
            guard let dose = to.number,
                  proposed.takes(change, over: .number(original.doseValue), as: "Дозата") else { return }
            doseText = Self.doseText(dose)
            proposed.add(change.field, "\(kind.doseWord): \(doseText)")
        case "doseUnitLabel":
            guard let said = to.text, !said.isEmpty,
                  proposed.takes(change, over: doseUnit.symbol.map { .text($0) } ?? .empty, as: "Мерната единица")
            else { return }
            let want = TreatmentDraft.unitKey(said)
            guard let unit = units.first(where: { unit in
                [unit.symbol, unit.name, unit.key].compactMap { $0 }.contains { TreatmentDraft.unitKey($0) == want }
            }) else {
                proposed.warn(change.field, "Мерната единица «\(said)» не е позната. Изберете я от списъка.")
                return
            }
            doseUnit = DoseUnit(id: unit.id, symbol: unit.symbol)
            proposed.add(change.field, "Мерна единица: \(unit.symbol)")
        case "targetNote" where spraying:
            guard let pest = to.text,
                  proposed.takes(change, over: .text(original.targetNote ?? ""), as: "Вредителят") else { return }
            pestText = pest
            proposed.add(change.field, pest.isEmpty ? "Без вредител" : "Вредител: \(pest)")
        case "quarantineDays" where spraying:
            guard let days = to.number,
                  proposed.takes(change, over: original.quarantinePeriodDays.map { .number(Decimal($0)) } ?? .empty,
                                 as: "Карантинният срок") else { return }
            quarantineText = NewListingView.fieldText(days)
            proposed.add(change.field, "Карантинен срок: \(quarantineText) дни")
        default:
            // The water rate, which this form does not have, and a spraying's
            // fields on a fertilising: said, so it is not taken for done.
            proposed.skipped(change.field)
        }
    }
}

extension ActivityCorrection.Draft {
    mutating func apply(_ changes: [AssistantProposal.FieldChange], now: Date = Date()) -> ProposedLines {
        var proposed = ProposedLines()
        for change in changes {
            if let parcels = change.parcels {
                proposed.takesParcels(parcels, of: change.field, listed: Set(self.parcels.map(\.id)), chosen: &chosen)
                continue
            }
            switch change.field {
            case "date":
                guard let day = proposed.takesDay(change, over: original.occurredOn, now: now) else { continue }
                date = day
            case "harvestKg" where isHarvest:
                guard let kg = change.to?.number,
                      proposed.takes(change, over: original.harvestKg.map { .number($0) } ?? .empty,
                                     as: "Прибраното количество") else { continue }
                harvestText = TreatmentCorrection.Draft.doseText(kg)
                proposed.add(change.field, "\(ActivityCorrection.harvestLabel): \(harvestText) кг")
            default:
                proposed.skipped(change.field)
            }
        }
        return proposed
    }
}

extension ProposedLines {
    fileprivate mutating func takesDay(_ change: AssistantProposal.FieldChange, over current: String?,
                                       now: Date) -> Date? {
        guard let day = change.to?.text.flatMap(BgDate.parseISODay),
              takes(change, over: current.map { .text($0) } ?? .empty, as: "Датата") else { return nil }
        add(change.field, "Дата: \(BgDate.rowDay(day, now: now))")
        return day
    }

    /// Ticks or unticks the parcels said. One the form does not list is in
    /// another block, or its block could not be read: never ticked unseen.
    fileprivate mutating func takesParcels(_ parcels: [AssistantProposal.NamedRecord], of field: String,
                                           listed: Set<String>, chosen: inout Set<String>) {
        let known = parcels.filter { listed.contains($0.id) }
        let names = { (some: [AssistantProposal.NamedRecord]) in some.map(\.label).joined(separator: ", ") }
        switch field {
        case "addParcels":
            chosen.formUnion(known.map(\.id))
            if !known.isEmpty { add(field, "Добавени парцели: \(names(known))") }
            let missing = parcels.filter { !listed.contains($0.id) }
            if !missing.isEmpty { warn("\(field).missing", "Няма ги в списъка с парцели: \(names(missing)).") }
        case "removeParcels":
            chosen.subtract(known.map(\.id))
            if !known.isEmpty { add(field, "Махнати парцели: \(names(known))") }
        default:
            skipped(field)
        }
    }

    fileprivate mutating func skipped(_ field: String) {
        warn(field, field == "waterRate" ? "Разходът на вода не се променя от тази форма."
             : "Част от промените не са за този запис. Проверете полетата.")
    }
}
