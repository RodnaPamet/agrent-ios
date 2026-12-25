import Foundation

/// Which of the farm's products a name means (#905).
///
/// A name the farmer SAID is matched here and never sent: the assistant
/// passes the words on, and the form decides in front of the person. Only a
/// name that is the same but for case and spaces is chosen for them.
/// Anything looser is offered: putting 100 kg on the wrong product is a
/// mistake nobody sees until the stock is counted.
enum ProductMatch: Equatable, Sendable {
    case exact(InputItem)
    /// The nearest names, best first. Never chosen without a tap.
    case close([InputItem])
    case none

    static let offered = 5

    /// The farm's own products. The seeded placeholders («Generic …») are
    /// not in anybody's shed.
    static func own(_ items: [InputItem]) -> [InputItem] { items.filter { !$0.isArchetype } }

    static func of(_ said: String, in items: [InputItem]) -> ProductMatch {
        let name = normal(said)
        guard !name.isEmpty else { return .none }
        let own = own(items)
        let same = own.filter { normal($0.name) == name }
        if same.count == 1 { return .exact(same[0]) }
        // Two products told apart only by a space: which one is the person's.
        if same.count > 1 { return .close(Array(same.prefix(offered))) }
        let near = closest(said, in: own)
        return near.isEmpty ? .none : .close(near)
    }

    /// What the product field lists while a name is typed: the products that
    /// contain it, those that start with it first, then the near ones. With
    /// nothing typed, all of them by name.
    static func suggestions(_ typed: String, in items: [InputItem]) -> [InputItem] {
        let own = own(items).sorted {
            $0.name.compare($1.name, options: .caseInsensitive, locale: BgDate.locale) == .orderedAscending
        }
        let name = normal(typed)
        guard !name.isEmpty else { return own }
        let starting = own.filter { normal($0.name).hasPrefix(name) }
        let containing = own.filter { normal($0.name).contains(name) && !normal($0.name).hasPrefix(name) }
        let listed = starting + containing
        return listed + closest(typed, in: own).filter { near in !listed.contains { $0.id == near.id } }
    }

    /// Lowercased, without spaces: the server's own rule for a taken name is
    /// `lower(name)`, and a space is what speech gets wrong.
    static func normal(_ text: String) -> String {
        text.lowercased(with: BgDate.locale).filter { !$0.isWhitespace }
    }

    // MARK: - Near names

    private static func closest(_ said: String, in items: [InputItem]) -> [InputItem] {
        let wanted = words(said)
        guard !wanted.isEmpty else { return [] }
        let near = items
            .map { (item: $0, score: score(wanted, words($0.name))) }
            .filter { $0.score >= 0.5 }
        let ranked = near.sorted { one, other in
            if one.score != other.score { return one.score > other.score }
            return one.item.name.compare(other.item.name, locale: BgDate.locale) == .orderedAscending
        }
        return ranked.prefix(offered).map(\.item)
    }

    private static func words(_ text: String) -> [String] {
        text.lowercased(with: BgDate.locale)
            .split { !$0.isLetter && !$0.isNumber }
            .map(String.init)
            .filter { $0.count >= 2 }
    }

    /// How much of what was said is in the name, 0…1: the mean of each said
    /// word's best likeness.
    private static func score(_ said: [String], _ name: [String]) -> Double {
        let best = said.map { word in name.map { likeness(word, $0) }.max() ?? 0 }
        return best.reduce(0, +) / Double(said.count)
    }

    private static func likeness(_ a: String, _ b: String) -> Double {
        if a == b { return 1 }
        // A number is that number or another one: «16» is not nearly «15».
        if a.contains(where: \.isNumber) || b.contains(where: \.isNumber) { return 0 }
        let (short, long) = a.count <= b.count ? (a, b) : (b, a)
        guard short.count >= 3 else { return 0 }
        if long.hasPrefix(short) { return 0.9 }
        // Bulgarian endings: «белите» and «белия» share «бели».
        let shared = zip(a, b).prefix { $0 == $1 }.count
        if shared >= 4, Double(shared) >= 0.6 * Double(long.count) { return 0.7 }
        if short.count >= 4, distance(a, b) <= (short.count >= 7 ? 2 : 1) { return 0.7 }
        return 0
    }

    /// Levenshtein, for words of a name.
    private static func distance(_ a: String, _ b: String) -> Int {
        let b = Array(b)
        var row = Array(0...b.count)
        for (i, left) in a.enumerated() {
            var diagonal = row[0]
            row[0] = i + 1
            for (j, right) in b.enumerated() {
                let cost = min(row[j] + 1, row[j + 1] + 1, diagonal + (left == right ? 0 : 1))
                diagonal = row[j + 1]
                row[j + 1] = cost
            }
        }
        return row[b.count]
    }
}
