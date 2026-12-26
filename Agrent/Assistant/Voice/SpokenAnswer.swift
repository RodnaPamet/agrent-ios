import Foundation

/// An answer as it is SAID (#913): the same words as on the screen, with the
/// marks taken out and the units, the money and the dates written in full,
/// because a voice reads «€/т» and «10.12.2026» as signs.
///
/// Never shorter than what is written, and nothing of its own: the person may
/// not be looking, and must hear what they would have read.
enum SpokenAnswer {
    static func text(_ answer: String, note: String? = nil) -> String {
        let parts = AssistantAnswer.blocks(answer).flatMap(lines) + [note].compactMap { $0 }
        return parts.map { sentence(said($0)) }.filter { !$0.isEmpty }.joined(separator: "\n")
    }

    private static func lines(_ block: AssistantAnswer.Block) -> [String] {
        switch block {
        case .paragraph(let text), .heading(let text): [text]
        case .bullets(let items), .numbered(let items): items
        case .table(let header, let rows):
            rows.map { row in
                zip(header, row).filter { !$1.isEmpty }
                    .map { $0.isEmpty ? $1 : "\($0): \($1)" }.joined(separator: ", ")
            }
        case .divider: []
        }
    }

    /// Ended, so the voice pauses between two lines.
    private static func sentence(_ line: String) -> String {
        let text = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let last = text.last else { return "" }
        return ".!?:…".contains(last) ? text : text + "."
    }

    static func said(_ text: String) -> String {
        var out = text
        for (pattern, with) in marks { out = out.replacing(pattern, with) }
        out = dates(thousands(out))
        for unit in units { out = unit.apply(out) }
        return out.replacing(#"[ \t]{2,}"#, " ")
    }

    /// Markdown and quotes.
    private static let marks: [(String, String)] = [
        (#"\[([^\]]+)\]\([^)]*\)"#, "$1"), (#"[*_`#]"#, ""), (#"[«»„“”"]"#, ""),
        (#"\s+[–—]\s+"#, ", "),
    ]

    /// «18 420» as one number, and only where it cannot be two: «Нива 3 200 мл»
    /// is a field and a dose. A space that does not break is a thousand's. A
    /// plain one is after a word that is no name, or a few that begin a line.
    private static func thousands(_ text: String) -> String {
        guard let groups = try? NSRegularExpression(pattern: #"(?<!\d)(?<!\d\h)\d{1,3}(?:\h\d{3})+(?!\d)"#) else { return text }
        var out = text
        for match in groups.matches(in: text, range: NSRange(text.startIndex..., in: text)).reversed() {
            guard let range = Range(match.range, in: text), let place = Range(match.range, in: out) else { continue }
            let number = text[range]
            let word = String(text[..<range.lowerBound].trimmingCharacters(in: .whitespaces)
                .split(whereSeparator: \.isWhitespace).last ?? "")
            let isName = word.first?.isUppercase == true && !counts.contains(word)
            guard !number.contains(" ") || !(isName || places.contains(word.lowercased())) else { continue }
            out.replaceSubrange(place, with: number.filter { !$0.isWhitespace })
        }
        return out
    }

    private static let counts: Set<String> = ["Имате", "Има", "Общо", "Остават", "Налични", "Платихте", "Похарчихте", "Разходите"]
    private static let places: Set<String> = ["нива", "нивата", "парцел", "парцела", "блок", "блока", "имот", "имота", "поле", "полето"]

    private static func dates(_ text: String) -> String {
        guard let day = try? NSRegularExpression(pattern: #"(?<![\d.])(\d{1,2})\.(\d{1,2})\.(\d{4})(?: ?г\.)?(?![\d.]*\d)"#) else { return text }
        var out = text
        for match in day.matches(in: text, range: NSRange(text.startIndex..., in: text)).reversed() {
            guard let whole = Range(match.range, in: out), let d = Range(match.range(at: 1), in: text).flatMap({ Int(text[$0]) }),
                  let m = Range(match.range(at: 2), in: text).flatMap({ Int(text[$0]) }), let y = Range(match.range(at: 3), in: text),
                  (1...31).contains(d), months.indices.contains(m - 1) else { continue }
            out.replaceSubrange(whole, with: "\(d) \(months[m - 1]) \(text[y]) година")
        }
        return out
    }

    private static let months = ["януари", "февруари", "март", "април", "май", "юни", "юли", "август", "септември",
                                 "октомври", "ноември", "декември"]

    private struct Unit {
        let sign: String
        let one: String
        let many: String

        /// Only right after a number: «т» and «л» are letters elsewhere.
        func apply(_ text: String) -> String {
            let after = #"(?![\p{L}\d/])"#
            return text
                .replacing(#"(?<![\d.,])1 ?"# + sign + after, "1 \(one)")
                .replacing(#"(?<=\d) ?"# + sign + after, " \(many)")
        }
    }

    /// The longest first: «кг/дка» before «кг».
    private static let units: [Unit] = [
        Unit(sign: "€/т", one: "евро за тон", many: "евро за тон"), Unit(sign: "€/кг", one: "евро за килограм", many: "евро за килограм"),
        Unit(sign: "€/л", one: "евро за литър", many: "евро за литър"), Unit(sign: "€/дка", one: "евро на декар", many: "евро на декар"),
        Unit(sign: "кг/дка", one: "килограм на декар", many: "килограма на декар"), Unit(sign: "г/дка", one: "грам на декар", many: "грама на декар"),
        Unit(sign: "мл/дка", one: "милилитър на декар", many: "милилитра на декар"), Unit(sign: "л/дка", one: "литър на декар", many: "литра на декар"),
        Unit(sign: "т/дка", one: "тон на декар", many: "тона на декар"),
        Unit(sign: "€", one: "евро", many: "евро"), Unit(sign: "EUR", one: "евро", many: "евро"),
        Unit(sign: "дка", one: "декар", many: "декара"), Unit(sign: "ха", one: "хектар", many: "хектара"),
        Unit(sign: "кг", one: "килограм", many: "килограма"), Unit(sign: "мл", one: "милилитър", many: "милилитра"),
        Unit(sign: "мм", one: "милиметър", many: "милиметра"), Unit(sign: "км", one: "километър", many: "километра"),
        Unit(sign: "г", one: "грам", many: "грама"), Unit(sign: "т", one: "тон", many: "тона"), Unit(sign: "л", one: "литър", many: "литра"),
        Unit(sign: "м", one: "метър", many: "метра"), Unit(sign: "%", one: "процент", many: "процента"), Unit(sign: "°C", one: "градус", many: "градуса"),
        Unit(sign: "°", one: "градус", many: "градуса"),
    ]
}

private extension String {
    func replacing(_ pattern: String, _ template: String) -> String {
        replacingOccurrences(of: pattern, with: template, options: .regularExpression)
    }
}
