import Foundation

/// What the «Водни обекти» card on a parcel's screen says (agri-saas #3521),
/// from the server's answer. Values only, so the wording is tested without a
/// screen.
///
/// It never names a width as the one that applies: that depends on the slope,
/// which the server has not measured yet, so the card gives the area within
/// each width and says the choice is pending. And "no water" is only ever
/// said beside what was checked, because the cadastre covers only indexed
/// settlements.
struct WaterStripsCard: Equatable {
    static let title = "Водни обекти"

    let headline: String
    let lines: [String]
    let caveats: [String]
    let attribution: String?

    init(_ w: WaterStrips) {
        var lines: [String] = []
        var caveats: [String] = []
        if w.status == .unknown {
            headline = w.unknownReason == .invalidOutline
                ? "Не знаем. Очертанието на парцела е повредено."
                : "Не знаем. Парцелът няма очертание."
            lines = ["Добавете очертание на парцела, за да проверим водните обекти наоколо."]
        } else if let first = w.nearest.first {
            headline = "Най-близо: \(Self.describe(first))."
            for other in w.nearest.dropFirst().prefix(2) {
                lines.append("Също: \(Self.describe(other)).")
            }
            for strip in w.strips {
                lines.append("Площ до \(strip.metres) м от водата: \(Self.hectares(strip.areaHa)) ха.")
            }
            lines.append("Ширината на ивицата без торене зависи от наклона. Ще я покажем, когато го изчислим.")
        } else {
            headline = "Няма водни обекти до 50 м от парцела."
        }
        if w.status == .measured {
            if w.sources.cadastre != "checked" { caveats.append("Кадастърът за района на парцела още не е проверен.") }
            if w.sources.osm != "checked" { caveats.append("Данните от OpenStreetMap още не са заредени.") }
        }
        self.lines = lines
        self.caveats = caveats
        attribution = w.osmAttribution ? "Данни: © OpenStreetMap contributors" : nil
    }

    var spoken: String { A11y.sentence([headline] + lines + caveats) }

    /// «река, по кадастъра, на 3 м» — or «пресича парцела» at zero.
    static func describe(_ n: WaterStrips.Nearby) -> String {
        let source = n.source == .osm ? "по OpenStreetMap" : "по кадастъра"
        let named = n.name.map { "\(kindName(n.kind)) «\($0)»" } ?? kindName(n.kind)
        let distance = n.distanceM < 0.5 ? "пресича или допира парцела" : "на \(Int(n.distanceM.rounded())) м"
        return "\(named), \(source), \(distance)"
    }

    static func kindName(_ kind: WaterStrips.Kind) -> String {
        switch kind {
        case .river: "река"
        case .stream: "поток"
        case .lake: "езеро"
        case .reservoir: "язовир"
        case .pond: "водоем"
        case .fishpond: "рибарник"
        case .canal: "канал"
        case .irrigationCanal: "напоителен канал"
        case .drainageCanal: "отводнителен канал"
        case .drain: "отводнителна канавка"
        case .swamp: "блато"
        case .wetland: "влажна зона"
        case .spring: "извор"
        case .facility: "водно съоръжение"
        case .ravine: "дере"
        case .other: "воден обект"
        }
    }

    static func hectares(_ ha: Double) -> String {
        ha.formatted(.number.precision(.fractionLength(0...2)).locale(BgDate.locale))
    }
}
