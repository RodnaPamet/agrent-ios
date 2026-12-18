import Foundation

/// What «Наклон на улица» says (agri-saas #3597), the web's words. Values
/// only, so the wording is tested without a screen.
enum StreetSlopeWords {
    static let title = "Наклон на улица"
    static let intro = "Намерете улица навсякъде по света и вижте колко е стръмна по дължината си."
    static let placeholder = "Улица и населено място, напр. Шипка, София"
    static let search = "Търси"
    static let pick = "Изберете улицата"
    static let nothingFound = "Не намерихме улица. Добавете населеното място или проверете името."
    static let busy = "Търсенето е заето. Опитайте пак след няколко секунди."
    static let reading = "Измерваме наклона…"
    static let overallLabel = "По цялата дължина"
    static let elevationMissing = "За това място няма данни за височината."
    static let approximate = "Височините са от сателитен модел на повърхността (30 м), с покривите и дърветата, затова в населено място цифрите са приблизителни."
    /// The two credits, drawn apart by `MetaSeparator` (the only way to draw «·»).
    static let streetCredit = "Улици © OpenStreetMap"
    static let elevationCredit = "Височини Copernicus GLO-30"
    static let another = "Друга улица"
    static let openOSM = "Отвори в OpenStreetMap"

    /// «28,8 % (16,1°)»
    static func grade(percent: Double, degrees: Double) -> String {
        "\(SlopeWords.decimal(percent)) % (\(SlopeWords.decimal(degrees))°)"
    }

    static func steepestLabel(_ metres: Int) -> String { "Най-стръмните \(metres) м (в оранжево на картата)" }

    static func fromTo(_ start: Int, _ end: Int) -> String { "от \(start) м до \(end) м надморска височина" }

    /// «Дължина 189 м», «изкачване 54 м», «спускане 0 м» — three facts, set
    /// apart by `MetaSeparator`.
    static func lengthParts(length: Int, climb: Int, descent: Int) -> [String] {
        ["Дължина \(length) м", "изкачване \(climb) м", "спускане \(descent) м"]
    }
}
