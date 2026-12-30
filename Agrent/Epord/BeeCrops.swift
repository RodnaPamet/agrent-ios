import Foundation

/// Crops bees go to for nectar or pollen (agri-saas #4110). The law bans
/// spraying ANY crop in flower (Закон за пчеларството, чл. 33, ал. 1); wheat
/// and maize are left out, because a note on every notice is one nobody reads.
///
/// The website's list, `src/lib/agro/bee-crops.ts`: change the two together.
/// It says nothing of WHEN they flower. No published dates were found, and the
/// farmer can see the field.
enum BeeCrops {
    private static let start = "(?<![а-яa-z])"
    private static let visited: NSRegularExpression = {
        let stems = [
            "рапиц", "canola", "rapeseed", "слънчоглед", "sunflower", "\(start)соя", "soy", "фасул",
            "\(start)тикв", "\(start)дин[яи]", "пъпеш", "краставиц",
            "(?<!райска )(?<!земна )ябълк", "apple", "круш", "\(start)слив", "череш", "вишн", "прасков", "нектарин", "кайси",
            "\(start)ягод", "малин", "лавандул", "lavender", "маслодайна роза", "люцерн", "alfalfa",
            "кориандър", "коландро", "coriander", "бадем", "almond", "дюл[яи]", "фацели", "еспарзет", "детелин", "clover",
            "синап", "mustard", "анасон", "резене", "маточин",
        ]
        // A constant pattern: it compiles or it never does, and the test runs it.
        return try! NSRegularExpression(pattern: stems.joined(separator: "|"), options: [.caseInsensitive])
    }()

    /// The crops a note is for, each once, in the order given.
    static func visited(among crops: [String]) -> [String] {
        crops.reduce(into: [String]()) { found, crop in
            let whole = NSRange(crop.startIndex..., in: crop)
            if !found.contains(crop), visited.firstMatch(in: crop, range: whole) != nil { found.append(crop) }
        }
    }
}
