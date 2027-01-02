import Foundation

/// An entry's facts in the journal's sections (#770; owner,
/// 2026-12-18): «Какво», «Кога», «Къде» — what was done, when, and where —
/// as the paper ДНЕВНИК groups them. Values only, so the grouping is tested
/// without a screen; a section with nothing in it is left out rather than
/// drawn empty.
struct JournalSections: Equatable {
    struct Fact: Equatable, Identifiable {
        let label: String
        let value: String
        /// What VoiceOver says instead of `value`, when the two differ
        /// («3,5 г/дка» spoken as grams per decare).
        let spoken: String?
        /// Under the marker: a date that must be kept.
        let marked: Bool
        var id: String { label }

        init(_ label: String, _ value: String, spoken: String? = nil, marked: Bool = false) {
            self.label = label
            self.value = value
            self.spoken = spoken
            self.marked = marked
        }
    }

    /// One of the page's parts — «Какво», «Кога», «Къде». Not called
    /// `Section`, which is SwiftUI's.
    struct Part: Equatable, Identifiable {
        let title: String
        let facts: [Fact]
        var id: String { title }
    }

    static let what = "Какво"
    static let when = "Кога"
    static let whereTitle = "Къде"
    static let notes = "Бележки"

    let sections: [Part]

    /// `date` is the day as corrected, when it was; `treatment` is nil for an
    /// entry that is not a treatment or other work.
    init(date: String, treatment: JournalTreatment?, areaLabel: String?) {
        var what: [Fact] = []
        var when: [Fact] = [Fact("Дата", date)]
        var place: [Fact] = []

        if let treatment {
            if let kg = treatment.harvestKg {
                what.append(Fact(ActivityCorrection.harvestLabel, TreatmentCheckView.kgText(kg),
                                 spoken: TreatmentCheck.Amount(value: NSDecimalNumber(decimal: kg).doubleValue, unit: "кг").spoken))
            }
            if let dose = treatment.doseText {
                what.append(Fact("Доза", dose, spoken: treatment.doseSpoken))
            }
            if let pest = treatment.targetNote?.recorded { what.append(Fact("Вредител", pest)) }
            if let stage = treatment.phenophase?.recorded { what.append(Fact("Фенофаза/BBCH", stage)) }
            if let technique = ApplicationTechnique.display(treatment.applicationTechnique) {
                what.append(Fact("Техника", technique))
            }
            if let time = treatment.startTime { when.append(Fact("Начален час", time)) }
            // The two dates a farmer must keep, under the marker.
            if let days = treatment.quarantinePeriodDays {
                when.append(Fact("Карантинен срок", Plural.bg(days, "ден", "дни"), marked: true))
            }
            if let harvest = treatment.earliestHarvest {
                when.append(Fact("Най-ранна дата за прибиране", BgDate.full(harvest), marked: true))
            }
            place.append(Fact("Парцели", Plural.bg(treatment.parcelCount, "парцел", "парцела")))
            if let area = treatment.area, let areaLabel {
                place.append(Fact(areaLabel, area.text, spoken: area.spoken))
            }
            if !treatment.blockNames.isEmpty {
                place.append(Fact(treatment.blockNames.count == 1 ? "Блок" : "Блокове",
                                  treatment.blockNames.joined(separator: ", ")))
            }
        }

        sections = [
            Part(title: Self.what, facts: what),
            Part(title: Self.when, facts: when),
            Part(title: Self.whereTitle, facts: place),
        ].filter { !$0.facts.isEmpty }
    }
}
