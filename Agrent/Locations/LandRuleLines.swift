import Foundation

/// The parcel's rules (agri-saas #3521), split up where each belongs.
///
/// Owner, 2026-12-19, on «Какво важи за парцела» folded whole into the slope
/// sheet: «This does not need to be literally folded — break it down and
/// keep only what's important as part of other sections». So there is no
/// card of its own any more:
/// - the strip without fertiliser by the water → «Водни обекти»;
/// - ДЗЕС 5 (over 10%) → the slope sheet, «Дял от площта по ДЗЕС»;
/// - the zone's slope rule (3–6°, 6–12°, over 12°) → the slope sheet,
///   «Дял от площта по нитратната програма»;
/// - the nitrogen ceiling and the winter ban → «Нитратно уязвима зона».
///
/// Only what binds the farmer is said: a rule that does not apply, an
/// unknown that the section beside it already explains, and «the parcel is
/// in the zone» (its section's own headline) are left out.
struct LandRuleLines: Equatable {
    struct Line: Equatable {
        enum Weight: Equatable { case strong, plain, muted }
        let text: String
        let weight: Weight
    }

    let water: [Line]
    let tillage: Line?
    let nitrateSlope: Line?
    let nitrate: [Line]
    /// «По заповедите, действащи към …», under the zone's rules.
    let asOf: String?

    init(_ r: LandRules) {
        let w = r.waterStrip
        var water: [Line] = []
        if w.applies == .yes {
            let metres = w.metres.map { Int($0.rounded()) } ?? 0
            let ha = Self.decimal(w.areaHa ?? 0, digits: 2)
            water.append(Line(text: "Ивица без торене до водата: \(metres) м (\(ha) ха от парцела).", weight: .strong))
            if let spray = w.noSprayMetres, spray > 0 {
                water.append(Line(text: "В тези \(Int(spray.rounded())) м и без препарати за растителна защита (ДЗЕС 4).", weight: .plain))
            }
            // Of 50 m, only the first 5 are grass (РД 09-792/2025).
            if let grassed = w.grassedMetres, grassed > 0, let all = w.metres {
                let g = Int(grassed.rounded()), rest = Int((all - grassed).rounded())
                water.append(Line(text: "Затревени са първите \(g) м; в останалите \(rest) м може да се оре и сее, но без торене и препарати.", weight: .plain))
            }
            if let liquid = w.liquidFraction {
                let ha = Self.decimal(liquid.areaHa ?? 0, digits: 2)
                water.append(Line(text: "Ако торите с течна фракция на оборски тор: \(Int(liquid.metres.rounded())) м (\(ha) ха), и в тях без препарати за растителна защита.", weight: .plain))
            }
            if w.assumedInZone {
                water.append(Line(text: "Не знаем дали парцелът е в нитратно уязвима зона, затова приехме, че е.", weight: .muted))
            }
        }
        self.water = water

        tillage = r.slopeTillage.applies == .yes
            ? Line(text: "Над 10%: обработвайте напречно на склона, по хоризонталите или без обръщане на пласта (ДЗЕС 5).", weight: .strong)
            : nil

        let inZone = r.inZone == .yes
        nitrateSlope = inZone ? {
            switch r.nitrogenSlope.rule {
            case .antiErosion: Line(text: "Наклон 3–6°: задължителни противоерозионни мерки.", weight: .strong)
            case .antiErosionSubsurface: Line(text: "Наклон 6–12°: противоерозионни мерки, торовете се внасят в почвата.", weight: .strong)
            case .specialistScheme: Line(text: "Наклон над 12°: торене само по схема от специалист по торене и специалист по ерозия.", weight: .strong)
            default: nil
            }
        }() : nil

        var nitrate: [Line] = []
        if inZone {
            nitrate.append(Line(text: "До \(Int(r.nitrogenCeiling.kgPerDecare.rounded())) кг азот на декар годишно.", weight: .strong))
            // ЗИУ 2.12: over 10%, mineral nitrogen in two parts (РД 09-792/2025).
            if let split = r.nitrogenSplit, split.applies == .yes {
                let kg = Int(split.maxKgPerDecare.rounded())
                nitrate.append(Line(text: "Над 10% наклон: азот от минерален тор над \(kg) кг/дка се внася на два пъти. Преди сеитбата — до 1/3. Всеки път — до \(kg) кг/дка.", weight: .strong))
            }
            if let ban = r.nitrogenWinterBan, ban.applies == .yes {
                nitrate.append(contentsOf: Self.winterLines(ban))
            }
        }
        self.nitrate = nitrate
        asOf = inZone ? Self.date(r.rulesAsOf).map { "По заповедите, действащи към \(BgDate.fullEndingSentence($0))" } : nil
    }

    /// The ban for the parcel's half, and only the exceptions whose dates
    /// differ from it — one with the same dates says nothing new.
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
        let main: [LandRules.DayMonthSpan] = switch ban.half {
        case "south": [ban.south]
        case "north": [ban.north]
        default: [ban.south, ban.north]
        }
        for x in ban.exceptions where !main.contains(where: { $0.from == x.from && $0.to == x.to }) {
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
