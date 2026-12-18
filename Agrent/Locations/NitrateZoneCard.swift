import Foundation

/// What the «Нитратно уязвима зона» card on a parcel's screen says, from the
/// server's answer (agri-saas #3525). Values only, so the wording is tested
/// without a screen.
///
/// Three rules, the same as the web card's:
/// - `outside` is not a pass. ДЗЕС applies outside a zone too, so it is said
///   in plain words and never drawn as a success.
/// - `unknown` is never outside. It says why, and offers the farmer's own
///   statement as the way out.
/// - The farmer's statement appears only under `unknown`, worded as theirs.
struct NitrateZoneCard: Equatable {
    static let title = "Нитратно уязвима зона"
    static let declareIn = "В зона е"
    static let declareOut = "Не е в зона"
    static let declareClear = "Изтрий отговора"

    /// The answer, one sentence.
    let headline: String
    /// What it means, and any caveat: near the line, a repaired outline.
    let notes: [String]
    /// In a zone, wholly or partly: the card is emphasised.
    let inZone: Bool
    /// The map cannot answer, so the farmer may.
    let offersStatement: Bool
    /// What the farmer said, when it is shown.
    let statement: String?
    /// Which statement is current, to mark its button.
    let declared: Bool?
    /// The zone names and the order the boundary comes from.
    let source: [String]

    init(_ c: NitrateZoneCoverage) {
        var notes: [String] = []
        switch c.status {
        case .inside:
            headline = "Парцелът е в нитратно уязвима зона."
            notes.append("Тук важат по-строги правила за торене с азот.")
        case .outside:
            headline = "Парцелът е извън нитратно уязвимите зони."
            notes.append("Правилата на ДЗЕС важат и извън зоните.")
        case .partial:
            let share = Int(((c.insideShare ?? 0) * 100).rounded())
            let ha = (c.insideAreaHa ?? 0).formatted(.number.precision(.fractionLength(0...2)).locale(BgDate.locale))
            headline = "\(share)% от парцела е в нитратно уязвима зона (\(ha) ха)."
            notes.append("Правилата за зоната важат за частта в нея.")
        case .unknown:
            switch c.unknownReason {
            case .invalidOutline: headline = "Не знаем. Очертанието на парцела е повредено."
            case .noZoneData: headline = "Не знаем. Картата на зоните още не е заредена."
            default: headline = "Не знаем. Парцелът няма очертание."
            }
            notes.append("Добавете очертание на парцела или посочете сами.")
        }
        if c.nearBoundary {
            notes.append("Парцелът граничи със зоната. Разликата е под 100 м² и не е взета предвид.")
        }
        if c.outlineRepaired {
            notes.append("Очертанието има грешки. Изчислено е след поправка.")
        }
        self.notes = notes
        inZone = c.status == .inside || c.status == .partial
        offersStatement = c.status == .unknown
        if c.status == .unknown, let said = c.declaration {
            statement = said.inZone ? "По Ваши думи парцелът е в зона." : "По Ваши думи парцелът не е в зона."
            declared = said.inZone
        } else {
            statement = nil
            declared = nil
        }

        var source: [String] = []
        if !c.zoneNames.isEmpty { source.append("Зона: \(c.zoneNames.joined(separator: ", "))") }
        if let d = c.designation {
            // The year's «г.» is the full stop: «2028 г.», never «2028 г..».
            let until = d.validUntil.map(BgDate.fullEndingSentence) ?? "—."
            source.append(d.expired
                ? "Зоните са определени до \(until) Проверете дали има нова заповед."
                : "Граница: МОСВ, заповед \(d.orderRef), валидна до \(until)")
        }
        self.source = source
    }

    /// The card's words for VoiceOver, WITHOUT its title: the section's
    /// heading reads that, and a label repeating it is heard twice.
    var spoken: String { A11y.sentence([headline] + notes + [statement].compactMap { $0 }) }
}
