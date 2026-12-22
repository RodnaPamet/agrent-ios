import Foundation

/// The numbers typed into a block map's search (#711, owner 2026-12-03), and
/// which of the farm's parcels each one names.
///
/// Pure, so every rule here is a unit test rather than a screenshot.
///
/// ── Reading what was typed ──
///
/// One number or many. A new line, a space, «;» and «,» separate them. But a
/// WHOLE ЕКАТТЕ.масив.имот is taken out first, written with dots or with
/// commas: on a Bulgarian keypad the decimal key is a comma, so «00000,12,34»
/// is ONE number, and splitting on the comma first would make it three. A
/// whole number is five digits for the ЕКАТТЕ, then two more parts, and it
/// keeps its place in the typed order.
///
/// Pasted lines keep apart too: the field turns a line break into a
/// separator rather than gluing two numbers into one (`SearchField`'s
/// `.separate`).
///
/// ── Matching, as the assistant matches (agri-saas `assistant/place.ts`) ──
///
/// Each number is compared with every parcel on the farm, in every block:
/// the cadastral number with spaces removed, the folded «Поле №» and the
/// folded nickname, all exact. Only when none of those hits, a part of the
/// «Поле №» or of the nickname — but never for a typed WHOLE number, which
/// names one parcel or none (`FarmMatcher`). The same words find the same
/// parcels in the chat and on the map. Leading zeros are significant
/// (agri-saas `lib/cadastre/identifier.ts`): nothing here reads a number as
/// a number.
enum CadastreQuery {

    // MARK: - Reading the text

    /// The typed text as numbers: in the typed order, each once, a whole
    /// ЕКАТТЕ.масив.имот written with dots whatever it was typed with.
    static func numbers(in text: String) -> [String] {
        // Full-width dots, as the server's own normaliser takes them.
        let text = text.replacingOccurrences(of: "．", with: ".").replacingOccurrences(of: "。", with: ".")
        let all = NSRange(text.startIndex..., in: text)
        var pieces: [String] = []
        var rest = text.startIndex
        for match in whole.matches(in: text, range: all) {
            guard let found = Range(match.range, in: text) else { continue }
            pieces += separated(text[rest..<found.lowerBound])
            pieces.append(text[found].replacingOccurrences(of: ",", with: "."))
            rest = found.upperBound
        }
        pieces += separated(text[rest...])
        var seen = Set<String>()
        return pieces.map(dottedCadastral).filter { seen.insert(fold($0)).inserted }
    }

    /// `dotted`, but never for a ФБ (owner, 2026-12-06: ФБ keep their
    /// dashes): «00000-1365» is МЗХ's physical block 1365, and dotted it read
    /// as a cadastral number one part short and found nothing (agrent-ios
    /// #743). Three parts or more are a cadastral number written with
    /// dashes, as #731 found the imports holding them.
    static func dottedCadastral(_ word: String) -> String {
        isBlockPrefix(word) ? word : dotted(word)
    }

    /// The start of a ФБ number: the ЕКАТТЕ, a dash, and digits or none —
    /// «00000-», «00000-136». Searched by STARTS-WITH (agri-saas #3424).
    static func isBlockPrefix(_ typed: String) -> Bool {
        typed.range(of: #"^[0-9]{5}-[0-9]*$"#, options: .regularExpression) != nil
    }

    /// The start of a cadastral number that is not a whole one: the ЕКАТТЕ,
    /// then at most two dotted parts, the last possibly empty — «00000»,
    /// «00000.13», «00000.13.». Searched by STARTS-WITH across the country
    /// (owner, 2026-12-07), after the farm's own exact matches.
    static func isCadastralPrefix(_ typed: String) -> Bool {
        !isCadastralNumber(typed)
            && typed.range(of: #"^[0-9]{5}(?:\.[0-9]+)?(?:\.[0-9]*)?$"#, options: .regularExpression) != nil
    }

    /// Whether a typed piece goes to one of the server's partial searches.
    static func isPrefix(_ typed: String) -> Bool { isBlockPrefix(typed) || isCadastralPrefix(typed) }

    /// A местност typed whole (#806; owner 2026-12-21): letters and spaces
    /// only — a digit makes it a number — and at least two letters, as the
    /// server asks. The WHOLE phrase, not its words, because a местност has
    /// several («Муртино бърдо»); a leading «местност» or «м.» is dropped.
    /// Nil for anything else.
    static func localityQuery(in text: String) -> String? {
        guard text.rangeOfCharacter(from: .decimalDigits) == nil else { return nil }
        var words = text.components(separatedBy: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ",;")))
            .map { $0.trimmingCharacters(in: wrapping) }
            .filter { !$0.isEmpty }
        if let first = words.first?.lowercased(), ["местност", "м", "м-ст"].contains(first) {
            words.removeFirst()
        }
        let phrase = words.joined(separator: " ")
        guard phrase.unicodeScalars.filter(CharacterSet.letters.contains).count >= 2 else { return nil }
        return String(phrase.prefix(60))
    }

    /// The key a местност's answer is kept under beside the typed numbers:
    /// never one a typed number could be.
    static func localityKey(_ phrase: String) -> String { "местност:" + phrase }

    /// The settlement a farm field lies in, as agri-saas reads it for its
    /// имоти (`fieldSettlement`, #3424): its ЕКАТТЕ, else the start of its
    /// cadastral number, else of a name that starts with a settlement code
    /// («00000.13», «00000-19»). Nil when none says.
    static func fieldSettlement(of parcel: Parcel) -> String? {
        if let ekatte = parcel.ekatte?.recorded, ekatte.range(of: #"^[0-9]{5}$"#, options: .regularExpression) != nil {
            return ekatte
        }
        if let id = parcel.cadastralId?.recorded?.trimmingCharacters(in: .whitespaces),
           id.range(of: #"^[0-9]{5}\."#, options: .regularExpression) != nil {
            return String(id.prefix(5))
        }
        let name = parcel.name.trimmingCharacters(in: .whitespaces)
        guard name.range(of: #"^[0-9]{5}[.-]"#, options: .regularExpression) != nil else { return nil }
        return String(name.prefix(5))
    }

    /// A number written with dashes, in the dotted form: «68134-8360-729»
    /// → «68134.8360.729» (owner, 2026-12-06, #731). Imports kept whatever
    /// their files held, so one farm has parcels named both ways, and a
    /// dashed number typed into the search never reached the cadastre,
    /// which takes dots only. Only digits joined by dashes are touched: a
    /// field's name with a dash in it stays as it was written.
    static func dotted(_ word: String) -> String {
        let parts = word.split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count >= 2,
              parts.allSatisfy({ !$0.isEmpty && $0.allSatisfy { $0.isASCII && $0.isNumber } })
        else { return word }
        return parts.joined(separator: ".")
    }

    /// Five digits, then two or more dotted parts, or exactly two parts
    /// written with commas. Not inside a longer run of digits or letters, and
    /// not a piece of a longer dotted number: «123456.1.1» is not «23456.1.1».
    ///
    /// Two or more dotted parts because an import keeps whatever its file
    /// held (agri-saas `parse.ts` takes three parts or more). With commas,
    /// exactly two: «00000,1,1,00000,2,2» is two numbers, not one of six parts.
    private static let whole: NSRegularExpression = {
        // A constant pattern: it compiles on every run or on none, so a
        // failure is a typo caught by the first test, never a farmer's input.
        try! NSRegularExpression(
            pattern: #"(?<![\p{L}0-9.])[0-9]{5}(?:(?:\.[0-9]+){2,}|[.,][0-9]+[.,][0-9]+)(?![\p{L}0-9]|\.[0-9])"#)
    }()

    /// What is left between whole numbers, cut at the separators, each piece
    /// without the quotes and the stray full stop it was typed with.
    private static func separated(_ text: Substring) -> [String] {
        text.split { $0.isWhitespace || $0 == ";" || $0 == "," }
            .map { $0.trimmingCharacters(in: wrapping) }
            .filter { piece in piece.unicodeScalars.contains { $0.properties.isAlphabetic || ("0"..."9").contains($0) } }
    }

    /// Around a typed word, never part of it: quotes, brackets, a «№», and a
    /// full stop at either end («SYNTH-1.»).
    private static let wrapping = CharacterSet(charactersIn: "«»\"„“”'‘’()[]{}:№.")
        .union(.whitespacesAndNewlines)

    /// A full cadastral number, as agri-saas validates one a person typed
    /// (`CADASTRE_IDENTIFIER_RE`): five digits, a dot, the масив, a dot, the
    /// имот. Only these can be looked up in the national cadastre.
    static func isCadastralNumber(_ typed: String) -> Bool {
        typed.range(of: #"^[0-9]{5}\.[0-9]+\.[0-9]+$"#, options: .regularExpression) != nil
    }

    /// A whole number as `numbers(in:)` takes one out, dotted: five digits,
    /// then two parts or more. A cadastral number, or one an import kept
    /// with more parts. It names one parcel or none, so it is matched whole
    /// only (`FarmMatcher`).
    static func isWholeNumber(_ typed: String) -> Bool {
        typed.range(of: #"^[0-9]{5}(?:\.[0-9]+){2,}$"#, options: .regularExpression) != nil
    }

    /// SHAPED like a cadastral number and not one: digits and dots only,
    /// with two dots or more — «0000.1.1», a digit short; «00000.1.1.5», a
    /// part too many. That is a number typed wrong, and is told the format.
    ///
    /// Not a number of two parts. «00000.13» is the shape of a farm's own
    /// «Поле №» (the importer builds them from the ЕКАТТЕ and the file's
    /// number), so one the farm does not have is a field it does not have,
    /// not a malformed cadastral number. Nor plain digits, nor a word.
    static func isMalformedNumber(_ typed: String) -> Bool {
        guard !isCadastralNumber(typed), !isCadastralPrefix(typed),
              typed.allSatisfy({ $0 == "." || ($0.isASCII && $0.isNumber) }) else { return false }
        return typed.filter { $0 == "." }.count >= 2
    }

    /// The words the assistant's `fold` drops before a name — «имот 12»,
    /// «блок Север». Here a space separates numbers, so they arrive alone; one
    /// that finds nothing is passed over in silence rather than called an
    /// invalid number. It still finds a parcel the farmer NAMED «Нивата».
    static func isFillerWord(_ typed: String) -> Bool {
        fillers.contains(fold(typed))
    }

    private static let fillers: Set<String> = ["блок", "блока", "парцел", "парцела", "имот", "имота", "нива", "нивата"]

    // MARK: - Folding, as `place.ts` folds

    /// Lower case, inner spaces collapsed, a leading «блок», «парцел», «имот»
    /// or «нива» dropped, and the quotes taken out: agri-saas `fold`.
    ///
    /// WITHOUT regular expressions, the same steps by hand: a search folds
    /// every parcel of the farm, and three regex replacements a parcel were
    /// most of what a search cost.
    static func fold(_ word: String) -> String {
        // Every run of whitespace one space, none at either end.
        var folded = word.lowercased().split(whereSeparator: \.isWhitespace).joined(separator: " ")
        // `^(блок|…|нивата)\s+`: the first word, when it is one of these
        // and something follows it.
        if let space = folded.firstIndex(of: " "), fillers.contains(String(folded[..<space])) {
            folded.removeSubrange(...space)
        }
        folded.removeAll { quotes.contains($0) }
        return folded.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// The quotes the assistant's `fold` takes out: «, », ", „ and “.
    private static let quotes: Set<Character> = ["«", "»", "\"", "„", "“"]

    /// A cadastral number compared without spaces: agri-saas `compact`.
    static func compact(_ word: String) -> String {
        word.filter { !$0.isWhitespace }.lowercased()
    }

    // MARK: - Matching the farm

    /// The farm's parcels each typed number names (`FarmMatcher`), keyed by
    /// the number as typed. Every parcel is folded ONCE for all the numbers.
    static func farmHits(for typed: [String], in candidates: [FarmCandidate]) -> [String: [FarmCandidate]] {
        let matcher = FarmMatcher(candidates)
        var hits: [String: [FarmCandidate]] = [:]
        for number in typed { hits[number] = matcher.hits(for: number) }
        return hits
    }

    /// The parcels one typed number names.
    static func farmHits(for typed: String, in candidates: [FarmCandidate]) -> [FarmCandidate] {
        FarmMatcher(candidates).hits(for: typed)
    }
}

/// The farm's parcels, folded once for a search, and the rule each typed
/// number is matched by.
///
/// FOLDED ONCE. Folding per number and per parcel ran the folds numbers ×
/// parcels times: twenty pasted numbers on a farm of 5 000 parcels — the
/// size `CachedResource` plans «Нов запис» for — came to hundreds of
/// thousands of regex replacements in one search, on the main actor.
struct FarmMatcher: Sendable {
    private struct Entry: Sendable {
        let candidate: FarmCandidate
        /// The cadastral number without spaces; nil when there is none.
        let cadastral: String?
        /// The «Поле №», folded.
        let name: String
        /// The farmer's own name, folded; nil when there is none.
        let nickname: String?
    }

    private let entries: [Entry]

    init(_ candidates: [FarmCandidate]) {
        entries = candidates.map {
            // Dashes and dots alike (#731): «68134-8360-729» names the
            // parcel recorded as «68134.8360.729», and the other way round.
            Entry(candidate: $0,
                  cadastral: $0.parcel.cadastralId.map { CadastreQuery.dotted(CadastreQuery.compact($0)) },
                  name: CadastreQuery.dotted(CadastreQuery.fold($0.parcel.name)), nickname: $0.foldedNickname)
        }
    }

    /// The farm's parcels one typed number names, in the order the assistant
    /// would weigh them: the cadastral number, then the «Поле №», then the
    /// nickname, all exact; and only when none of those hits, a part of the
    /// «Поле №» or of the nickname. Within each, in the order given — the
    /// open block's parcels first, then the other blocks'.
    ///
    /// A PART OF THE CADASTRAL NUMBER IS NOT A MATCH, as it is not for the
    /// assistant: «12» would otherwise find every parcel whose масив holds a
    /// 12.
    ///
    /// NOR IS A PART EVER A MATCH FOR A TYPED WHOLE NUMBER. «00000.8360.72»
    /// is another parcel than «00000.8360.729», though it is a part of that
    /// «Поле №» where an import took the number for the name. Found in part,
    /// the search showed the wrong parcel, and never asked the national
    /// cadastre, which has the right one. The assistant, with no cadastre to
    /// ask, does take the part. Both recorded in PARITY.md.
    func hits(for typed: String) -> [FarmCandidate] {
        let said = CadastreQuery.dotted(CadastreQuery.fold(typed))
        guard !said.isEmpty else { return [] }
        let key = CadastreQuery.compact(said)
        var cadastral: [FarmCandidate] = [], named: [FarmCandidate] = [], nicknamed: [FarmCandidate] = []
        for entry in entries {
            if entry.cadastral == key {
                cadastral.append(entry.candidate)
            } else if entry.name == said {
                named.append(entry.candidate)
            } else if entry.nickname == said {
                nicknamed.append(entry.candidate)
            }
        }
        let exact = cadastral + named + nicknamed
        guard exact.isEmpty, !CadastreQuery.isWholeNumber(said) else { return exact }
        return entries
            .filter { $0.name.contains(said) || ($0.nickname?.contains(said) ?? false) }
            .map(\.candidate)
    }
}

/// One of the farm's parcels, with the block it is in, for the search.
struct FarmCandidate: Equatable, Sendable {
    let parcel: Parcel
    let blockID: String
    let blockName: String

    /// The farmer's own name, folded; nil when there is none. The server
    /// folds `displayName` as stored, so this does too, not `nickname`.
    var foldedNickname: String? {
        guard let name = parcel.displayName.map(CadastreQuery.fold), !name.isEmpty else { return nil }
        return name
    }
}
