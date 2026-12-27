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
    /// Marking on the parcel (agrent-ios #778).
    static let add = "Добави елемент"
    static let addTitle = "Нов елемент"
    static let redraw = "Очертай"
    static let redrawTitle = "Очертай елемента"
    static let drawHint = "Докоснете картата във всеки ъгъл на елемента. Или преместете картата и добавете точката в центъра."
    static let addCenter = "Точка в центъра"
    static let undo = "Назад"
    static let clear = "Изчисти"
    static let kindLabel = "Вид"
    static let save = "Запази"
    static func corner(_ n: Int) -> String { "Ъгъл \(n)" }
    static let loadFailed = "Не успяхме да прочетем елементите на ландшафта."

    static func kind(_ k: LandscapeFeature.Kind) -> String {
        switch k {
        case .singleTree: "Отделно дърво"
        case .treeRow: "Дървета в редица"
        case .treeGroup: "Група дървета"
        case .hedgerow: "Жив плет или дървесна ивица"
        case .lowScrub: "Храсти за проверка"
        case .greenPart: "Част от нивата, зелена цял сезон"
        case .other: "Елемент на ландшафта"
        }
    }

    /// «10 × 9 м, до 12 м височина»; low scrub has no height (under 2 m is
    /// all that is known): «42 × 38 м, зелено, докато нивата е гола».
    static func measures(_ f: LandscapeFeature) -> String {
        let size = "\(Int(f.lengthM.rounded())) × \(Int(f.widthM.rounded())) м"
        // Drawn by hand: no height was measured (#778).
        if f.isDrawn { return size }
        if f.kind == .lowScrub { return "\(size), зелено, докато нивата е гола" }
        if f.kind == .greenPart {
            let ha = (f.areaM2 / 10_000).formatted(.number.precision(.fractionLength(0...1)).locale(BgDate.locale))
            return "\(ha) ха, зелена, докато останалата нива е гола"
        }
        return "\(size), до \(Int(f.maxHeightM.rounded())) м височина"
    }

    /// Said under a low-scrub area: it is something to look at, not a
    /// feature to keep (agri-saas #3584, the web's words).
    static func note(_ f: LandscapeFeature) -> String? {
        switch f.kind {
        case .lowScrub: "Това не е елемент по ДЗЕС 8. Проверете дали нивата не обраства с храсти или плевели."
        case .greenPart: "Друга култура, ливада или неизползвана част? Това не е елемент по ДЗЕС 8."
        default: nil
        }
    }

    /// «снимка от 2020» — the canopy map mixes 2010–2020 imagery, so how old
    /// it is matters. Nil when the date is unknown.
    static func imagery(_ f: LandscapeFeature) -> String? {
        guard let year = f.imageryDate?.prefix(4), year.count == 4 else { return nil }
        return "снимка от \(year)"
    }

    static func noCutting(_ span: ParcelLandscapeFeatures.Span) -> String {
        "Без рязане на живи плетове и дървета от \(LandRuleLines.dayMonth(span.from)) до \(LandRuleLines.dayMonth(span.to)) (ДЗЕС 8в)."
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
        case .noData: "Няма достатъчно ясни сателитни снимки за проверка."
        case .other, nil: nil
        }
    }

    static func deleted(_ f: LandscapeFeature) -> String { "\(kind(f.kind)) — изтрит" }
}
