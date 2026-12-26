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
    /// What to know or do about THIS answer: near the line, a repaired
    /// outline, an expired order, how to give the map an outline.
    let notes: [String]
    /// What the answer means and where the boundary comes from, behind «ⓘ»
    /// (owner, 2026-12-26).
    let explains: [String]
    /// «The parcel is in the zone» over the zone's own rules says it twice,
    /// so with rules shown the headline goes behind «ⓘ» too.
    let impliedByRules: Bool
    /// In a zone, wholly or partly: the card is emphasised.
    let inZone: Bool
    /// The map cannot answer, so the farmer may.
    let offersStatement: Bool
    /// What the farmer said, when it is shown.
    let statement: String?
    /// Which statement is current, to mark its button.
    let declared: Bool?

    init(_ c: NitrateZoneCoverage) {
        var notes: [String] = []
        var explains: [String] = []
        switch c.status {
        case .inside:
            headline = "Парцелът е в нитратно уязвима зона."
            explains.append("Тук важат по-строги правила за торене с азот.")
        case .outside:
            headline = "Парцелът е извън нитратно уязвимите зони."
            explains.append("Правилата на ДЗЕС важат и извън зоните.")
        case .partial:
            let share = Int(((c.insideShare ?? 0) * 100).rounded())
            let ha = (c.insideAreaHa ?? 0).formatted(.number.precision(.fractionLength(0...2)).locale(BgDate.locale))
            headline = "\(share)% от парцела е в нитратно уязвима зона (\(ha) ха)."
            explains.append("Правилата за зоната важат за частта в нея.")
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
        impliedByRules = c.status == .inside
        inZone = c.status == .inside || c.status == .partial
        offersStatement = c.status == .unknown
        if c.status == .unknown, let said = c.declaration {
            statement = said.inZone ? "По Ваши думи парцелът е в зона." : "По Ваши думи парцелът не е в зона."
            declared = said.inZone
        } else {
            statement = nil
            declared = nil
        }

        if !c.zoneNames.isEmpty { explains.append("Зона: \(c.zoneNames.joined(separator: ", "))") }
        if let d = c.designation {
            // The year's «г.» is the full stop: «2028 г.», never «2028 г..».
            let until = d.validUntil.map(BgDate.fullEndingSentence) ?? "—."
            if d.expired {
                notes.append("Зоните са определени до \(until) Проверете дали има нова заповед.")
            } else {
                explains.append("Граница: МОСВ, заповед \(d.orderRef), валидна до \(until)")
            }
        }
        self.notes = notes
        self.explains = explains
    }

    /// The card's words for VoiceOver, WITHOUT its title: the section's
    /// heading reads that, and a label repeating it is heard twice.
    func spoken(headline shown: Bool) -> String {
        A11y.sentence((shown ? [headline] : []) + notes + [statement].compactMap { $0 })
    }
}
