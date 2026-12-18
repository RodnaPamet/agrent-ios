import Foundation

/// What the landscape features section says (agri-saas #3576), the web's
/// words. Values only, so the wording is tested without a screen. Every
/// detection is a SUGGESTION from satellite data and says so, with the year
/// of the imagery it came from.
enum LandscapeWords {
    static let title = "Елементи на ландшафта (ДЗЕС 8)"
    static let scanning = "Проверяваме парцела за дървета и храсти — около минута."
    static let notScanned = "Парцелът още не е проверен."
    static let none = "По парцела няма открити дървета или храсти."
    static let checkOnSite = "Предложенията са от сателитни данни — проверете ги на място."
    static let suggested = "Предложение"
    static let confirmed = "Потвърден"
    static let confirm = "Потвърди"
    static let delete = "Изтрий"
    static let keep = "Тези елементи се запазват (ДЗЕС 8б)."
    static let credit = "Височина на дърветата: Meta и World Resources Institute, Global Canopy Height Map v1 (CC BY 4.0)"
    static let redrawOnWeb = "Очертанието се променя от уеб версията."
    static let loadFailed = "Не успяхме да прочетем елементите на ландшафта."

    static func kind(_ k: LandscapeFeature.Kind) -> String {
        switch k {
        case .singleTree: "Отделно дърво"
        case .treeRow: "Дървета в редица"
        case .treeGroup: "Група дървета"
        case .hedgerow: "Жив плет или дървесна ивица"
        case .other: "Елемент на ландшафта"
        }
    }

    /// «10 × 9 м, до 12 м височина»
    static func measures(_ f: LandscapeFeature) -> String {
        "\(Int(f.lengthM.rounded())) × \(Int(f.widthM.rounded())) м, до \(Int(f.maxHeightM.rounded())) м височина"
    }

    /// «снимка от 2020» — the canopy map mixes 2010–2020 imagery, so how old
    /// it is matters. Nil when the date is unknown.
    static func imagery(_ f: LandscapeFeature) -> String? {
        guard let year = f.imageryDate?.prefix(4), year.count == 4 else { return nil }
        return "снимка от \(year)"
    }

    static func noCutting(_ span: ParcelLandscapeFeatures.Span) -> String {
        "Без рязане на живи плетове и дървета от \(LandRulesCard.dayMonth(span.from)) до \(LandRulesCard.dayMonth(span.to)) (ДЗЕС 8в)."
    }

    static func woodland(_ m2: Double) -> String {
        let ha = (m2 / 10_000).formatted(.number.precision(.fractionLength(0...1)).locale(BgDate.locale))
        return "Гора над 0,3 ха наблизо: \(ha) ха — тя не е елемент на ландшафта."
    }

    /// The satellite check's line, the web's words (agri-saas #3583). A prompt
    /// to look, never a finding; nothing when there is no summer to judge.
    static func satellite(_ f: LandscapeFeature) -> String? {
        switch f.satelliteCheck {
        case .clearedSuspect: "Вероятно изсечен — проверете на място. Миналото лято не е зелен като дървета (Sentinel-2)."
        case .present: "Зелен през последното лято (Sentinel-2)."
        case .tooSmall: "Твърде малък за сателитна проверка."
        case .noData, .other, nil: nil
        }
    }

    static func deleted(_ f: LandscapeFeature) -> String { "\(kind(f.kind)) — изтрит" }
}
