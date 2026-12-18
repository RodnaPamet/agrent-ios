import Foundation

/// What the «Какво важи за парцела» card says (agri-saas #3521), from the
/// server's answer. Values only, so the wording is tested without a screen.
///
/// The card never decides anything itself. An unknown input reads as "not
/// known yet", never as "does not apply"; a width that assumed the zone says
/// so; over 12° is a specialist's scheme, never a ban; and the farmer's own
/// zone statement is worded as theirs.
struct LandRulesCard: Equatable {
    static let title = "Какво важи за парцела"

    struct Line: Equatable {
        enum Weight: Equatable { case strong, plain, muted }
        let text: String
        let weight: Weight
    }

    let lines: [Line]
    let footnotes: [String]

    init(_ r: LandRules) {
        var lines: [Line] = []
        let s = r.inputs.slope
        if let pct = s.medianPct, let deg = s.medianDeg {
            lines.append(Line(text: "Наклон: \(Self.decimal(pct))% (\(Self.decimal(deg))°).", weight: .plain))
            if s.lowConfidence {
                lines.append(Line(text: "Наклонът е изчислен на малко точки — проверете на място.", weight: .muted))
            }
        }

        let w = r.waterStrip
        switch w.applies {
        case .yes:
            let metres = w.metres.map { Int($0.rounded()) } ?? 0
            let ha = Self.decimal(w.areaHa ?? 0, digits: 2)
            lines.append(Line(text: "Ивица без торене до водата: \(metres) м (\(ha) ха от парцела).", weight: .strong))
            if let spray = w.noSprayMetres, spray > 0 {
                lines.append(Line(text: "В тези \(Int(spray.rounded())) м и без препарати за растителна защита (ДЗЕС 4).", weight: .plain))
            }
            if let liquid = w.liquidFraction {
                let ha = Self.decimal(liquid.areaHa ?? 0, digits: 2)
                lines.append(Line(text: "Ако торите с течна фракция на оборски тор: \(Int(liquid.metres.rounded())) м (\(ha) ха), и в тях без препарати за растителна защита.", weight: .plain))
            }
            if w.assumedInZone {
                lines.append(Line(text: "Не знаем дали парцелът е в нитратно уязвима зона, затова приехме, че е.", weight: .muted))
            }
        case .no:
            lines.append(Line(text: "Няма водни обекти до 50 м — ивица без торене не се изисква.", weight: .plain))
        case .unknown:
            let text = w.pending.contains("water")
                ? "Водните обекти около парцела още не са проверени."
                : "Ширината на ивицата до водата зависи от наклона, а той още не е изчислен."
            lines.append(Line(text: text, weight: .muted))
        }

        switch r.slopeTillage.applies {
        case .yes:
            lines.append(Line(text: "Наклонът е над 10%: обработвайте напречно на склона, по хоризонталите или без обръщане на пласта (ДЗЕС 5).", weight: .strong))
        case .no:
            lines.append(Line(text: "Наклонът е до 10%: ДЗЕС 5 не се прилага.", weight: .plain))
        case .unknown:
            let text = r.inputs.slope.unknownReason == "elevation-pending"
                ? "Релефът под този парцел още се зарежда — наклонът ще се появи до ден."
                : "Наклонът още не е изчислен."
            lines.append(Line(text: text, weight: .muted))
        }

        let stated = r.zoneBasis == .statement
        switch r.inZone {
        case .yes:
            lines.append(Line(text: stated ? "По Ваши думи парцелът е в нитратно уязвима зона." : "Парцелът е в нитратно уязвима зона.", weight: .strong))
            switch r.nitrogenSlope.rule {
            case .antiErosion: lines.append(Line(text: "Наклон 3–6°: задължителни противоерозионни мерки.", weight: .strong))
            case .antiErosionSubsurface: lines.append(Line(text: "Наклон 6–12°: противоерозионни мерки, торовете се внасят в почвата.", weight: .strong))
            case .specialistScheme: lines.append(Line(text: "Наклон над 12°: торене само по схема от специалист по торене и специалист по ерозия.", weight: .strong))
            default: break
            }
            lines.append(Line(text: "До \(Int(r.nitrogenCeiling.kgPerDecare.rounded())) кг азот на декар годишно.", weight: .plain))
            if let ban = r.nitrogenWinterBan, ban.applies == .yes {
                lines.append(contentsOf: Self.winterLines(ban))
            }
        case .no:
            lines.append(Line(text: stated ? "По Ваши думи парцелът не е в нитратно уязвима зона." : "Парцелът не е в нитратно уязвима зона.", weight: .plain))
        case .unknown:
            lines.append(Line(text: "Не знаем дали парцелът е в нитратно уязвима зона.", weight: .muted))
        }
        self.lines = lines

        var notes: [String] = []
        if let asOf = Self.date(r.rulesAsOf) { notes.append("По заповедите, действащи към \(BgDate.fullEndingSentence(asOf))") }
        if let credit = r.attribution.copernicus { notes.append("Наклон: Copernicus GLO-30 (\(credit)).") }
        if r.attribution.osm { notes.append("Водни обекти: © OpenStreetMap contributors") }
        footnotes = notes
    }

    /// The rules and then their sources, so VoiceOver also hears which
    /// orders they were read from.
    var spoken: String { A11y.sentence(lines.map(\.text) + footnotes) }

    /// The half's dates, or both halves' when the half is not known, then the
    /// three exceptions of I.1.3–1.5 as conditions — parcels record no sowing
    /// dates, so the card cannot pick one (owner, 2026-12-18).
    static func winterLines(_ ban: LandRules.WinterBan) -> [Line] {
        var out: [Line] = []
        switch ban.half {
        case "south":
            out.append(Line(text: "Без азотни торове от \(dayMonth(ban.south.from)) до \(dayMonth(ban.south.to)) (Южна България).", weight: .strong))
        case "north":
            out.append(Line(text: "Без азотни торове от \(dayMonth(ban.north.from)) до \(dayMonth(ban.north.to)) (Северна България).", weight: .strong))
        default:
            out.append(Line(text: "Без азотни торове от \(dayMonth(ban.south.from)) до \(dayMonth(ban.south.to)) в Южна България и до \(dayMonth(ban.north.to)) в Северна.", weight: .strong))
        }
        for x in ban.exceptions {
            let span = "от \(dayMonth(x.from)) до \(dayMonth(x.to))"
            switch x.id {
            case "autumn-crops": out.append(Line(text: "За есенници: \(span).", weight: .plain))
            case "bare-for-sowing": out.append(Line(text: "За свободни площи, подготвени за засяване: \(span).", weight: .plain))
            case "new-orchards": out.append(Line(text: "При създаване на нови овощни насаждения: \(span).", weight: .plain))
            default: break
            }
        }
        return out
    }

    /// `11-01` → «1 ноември». Read as a day in a fixed year through BgDate,
    /// which is where every date on the phone is formatted.
    static func dayMonth(_ mmdd: String) -> String {
        guard let date = BgDate.parseISODay("2001-\(mmdd)") else { return mmdd }
        return BgDate.dayMonth(date)
    }

    static func decimal(_ value: Double, digits: Int = 1) -> String {
        value.formatted(.number.precision(.fractionLength(0...digits)).locale(BgDate.locale))
    }

    /// `2026-05-26` — the rules' date, as the server writes it.
    static func date(_ iso: String) -> Date? {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withFullDate]
        return f.date(from: iso)
    }
}
