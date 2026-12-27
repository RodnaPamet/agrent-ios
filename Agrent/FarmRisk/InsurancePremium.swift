import Foundation

/// The premium arithmetic, in integer cents, matching the server's engine.
///
/// ── Why this exists at all, when the server is authoritative ──
///
/// `POST /insurance/leads` carries NO price field and the schema strips one if
/// it is sent. The server recomputes from the four inputs and ITS figure is
/// what gets stored and emailed. So nothing here decides anything — it exists
/// so a farmer standing in a field can see what an ask will cost before
/// committing to a write that cannot be taken back, and so that they can work
/// it out with no connection.
///
/// Which means the one rule that matters is about disagreement: when the
/// server's `quote` differs from this, the SERVER's number is shown. A local
/// figure that quietly wins would be the farmer reading one price while the
/// operator receives another.
///
/// ── Integers throughout, and why a Double would pass the easy cases ──
///
/// Cents and basis points, never a floating-point currency value. The
/// reference case that separates the two implementations is 250 dca at
/// 37 500,55 over four instalments: it lands exactly on a half-cent, so
/// round-half-up matters, and it leaves two leftover cents, so which
/// instalment absorbs them matters. A `Double` implementation gets the first
/// two reference cases right and this one wrong, which is the worst way for it
/// to be wrong.
enum InsurancePremium {

    // `provisionalTariffBp = 1000` WAS HERE, and it is deleted rather than
    // defaulted.
    //
    // It was a second description of one thing, and the asymmetry made it
    // worse than ordinary duplication: the server recomputes and its figure is
    // what gets stored and emailed, so a stale local tariff showed the farmer
    // one number while the operator received another. agri-saas#1138 serves
    // the tariff per product, so the value now comes from
    // `InsuranceCatalogue.Product.tariffBp`.
    //
    // NO DEFAULT ARGUMENT REPLACES IT. A default would mean a call site that
    // forgets to pass the fetched tariff silently prices at whatever this file
    // last believed — which is the defect with an extra step. `tariffBp` is
    // required, so forgetting it does not compile.

    /// What an ask will cost, and how it splits.
    ///
    /// `premiumCents = floor((sumInsuredCents * tariffBp + 5_000) / 10_000)`
    /// — round-half-up on a basis-point rate. The `+ 5_000` is half of the
    /// 10 000 divisor, which is what makes it half-UP rather than truncation:
    /// at exactly x.5 cents it goes to x+1.
    ///
    /// The split gives the LEFTOVER CENTS TO THE FIRST instalment, so the
    /// parts sum back to the total exactly. A farmer paying in four sees
    /// 937.53 then 937.51 three times, not four times 937.51 and a missing
    /// two cents.
    static func quote(sumInsuredCents: Int, tariffBp: Int,
                      instalments: Int) -> Quote? {
        guard sumInsuredCents > 0, tariffBp > 0, (1...4).contains(instalments)
        else { return nil }

        // Checked arithmetic (#682): a plain `*` TRAPS on overflow in Swift,
        // so a long enough sum crashed the form while it previewed the
        // premium. `moneyCents` caps the sum at the server's own ceiling,
        // which keeps the product in range for any real tariff; this is the
        // backstop for the tariff, which arrives from the server.
        let (product, overflowed) = sumInsuredCents.multipliedReportingOverflow(by: tariffBp)
        guard !overflowed, product <= Int.max - 5_000 else { return nil }
        let premiumCents = (product + 5_000) / 10_000
        guard premiumCents > 0 else { return nil }

        let base = premiumCents / instalments
        let first = premiumCents - base * (instalments - 1)
        let parts = [first] + Array(repeating: base, count: instalments - 1)

        return Quote(premiumCents: premiumCents, instalmentsCents: parts,
                     tariffBp: tariffBp)
    }

    struct Quote: Equatable, Sendable {
        let premiumCents: Int
        let instalmentsCents: [Int]
        let tariffBp: Int

        /// DISPLAY ONLY, and the server's note about it is worth keeping: never
        /// multiply a per-decare figure back up to reach a total. It is the
        /// premium divided by an area that may itself be fractional, so it
        /// rounds, and rounding it twice is how a total drifts by cents.
        func perDecareCents(areaDca: Double) -> Int? {
            guard areaDca > 0 else { return nil }
            return Int((Double(premiumCents) / areaDca).rounded())
        }
    }

    /// What the state gives back of a premium, at most, as the server's
    /// `stateAid` (agri-saas `state-aid.ts`): the smaller of the rate and the
    /// ceiling for the area, each rounded DOWN, so «до» is never too much.
    static func stateAid(premiumCents: Int, areaDca: Double,
                         rules: InsuranceCatalogue.StateAid) -> Aid? {
        guard (1...maxSumInsuredCents).contains(premiumCents), areaDca > 0, areaDca <= 2_000_000,
              (0...10_000).contains(rules.rateBp), (0...1_000_000).contains(rules.capCentsPerHa),
              (1...2_000_000).contains(rules.firstDca) else { return nil }
        // Three decimals of a decare are square metres, so the area is whole.
        let squareMetres = Int((areaDca * 1_000).rounded())
        guard squareMetres > 0 else { return nil }
        let first = rules.firstDca * 1_000
        let overFirst = squareMetres > first
        let counted = overFirst
            ? Int((Double(premiumCents) * (Double(first) / Double(squareMetres))).rounded(.down))
            : premiumCents
        return Aid(byRateCents: counted * rules.rateBp / 10_000,
                   capCents: rules.capCentsPerHa * min(squareMetres, first) / 10_000,
                   overFirst: overFirst)
    }

    struct Aid: Equatable, Sendable {
        let byRateCents: Int
        let capCents: Int
        /// Only the first 1000 ha of a farm are paid for.
        let overFirst: Bool
        var cents: Int { min(byRateCents, capCents) }
    }

    /// Cents as «10 000,00 EUR».
    ///
    /// ALWAYS TWO DECIMALS, unlike `Num.text`, which drops trailing zeros. A
    /// premium of «3 750,6» reads as an unfinished number where «3 750,60»
    /// reads as money, and this figure is the one a farmer decides on.
    ///
    /// FORCED TO bg_BG, for the reason `Num` records: a formatter with no
    /// locale reads the PROCESS's, and this phone reports en_BG — so «10
    /// 000,00» became «10,000.00» the moment the region was not European,
    /// while the `Text` two lines above it stayed Bulgarian.
    ///
    /// The ISO code rather than «€»: `RefusalText` already established that
    /// currency codes are substituted as-is here, and the server talks in EUR.
    static func eur(_ cents: Int) -> String {
        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: "bg_BG")
        formatter.numberStyle = .decimal
        formatter.minimumFractionDigits = 2
        formatter.maximumFractionDigits = 2
        let text = formatter.string(from: NSNumber(value: Double(cents) / 100))
            ?? String(format: "%.2f", Double(cents) / 100)
        return "\(text) EUR"
    }

    // MARK: - Reading what a farmer typed

    /// MONEY AND AREA PARSE DIFFERENTLY, deliberately, and the asymmetry is
    /// the server's.
    ///
    /// For MONEY a single separator followed by exactly three digits means
    /// THOUSANDS — «100 000» and «100.000» are both one hundred thousand,
    /// because that is how the sum insured on a field gets typed and nobody
    /// means a tenth of a cent. For AREA both «,» and «.» are ALWAYS decimal:
    /// «12,345» is 12.345 dca, because parcels are fractional and no farm has
    /// twelve thousand decares in one parcel.
    ///
    /// The cost of the money rule, stated rather than discovered: «0,123» reads
    /// as 123. A sum insured below one currency unit is not a thing this form
    /// can express, and the alternative — making three digits sometimes
    /// decimal — would make «100 000» ambiguous, which is the case that
    /// actually occurs.
    /// The server's ceiling on a sum insured (agri-saas `MAX_SUM_INSURED_CENTS`,
    /// 1e11 — one billion in currency units). Above it the server refuses the
    /// request anyway, and below it `cents * tariffBp` cannot overflow.
    static let maxSumInsuredCents = 100_000_000_000

    static func moneyCents(_ text: String) -> Int? {
        guard let cents = uncheckedMoneyCents(text), cents <= maxSumInsuredCents else { return nil }
        return cents
    }

    private static func uncheckedMoneyCents(_ text: String) -> Int? {
        let groups = separatedGroups(text)
        guard let groups, let last = groups.last else { return nil }

        // Exactly three digits after the final separator: the whole thing is
        // an integer amount and every separator was a thousands mark.
        if groups.count > 1, last.count == 3 {
            guard let whole = Int(groups.joined()) else { return nil }
            return cents(whole: whole, fraction: 0)
        }

        let wholeDigits = groups.count > 1 ? groups.dropLast().joined() : last
        let fraction = groups.count > 1 ? last : ""

        // More than two fractional digits is REFUSED rather than truncated.
        // Silently dropping a digit from a sum insured is the kind of wrong
        // that reaches an operator as a real number.
        guard fraction.count <= 2, let whole = Int(wholeDigits) else { return nil }

        let fractionCents = fraction.isEmpty ? 0 : Int(fraction.padding(
            toLength: 2, withPad: "0", startingAt: 0)) ?? 0
        return cents(whole: whole, fraction: fractionCents)
    }

    /// `whole * 100 + fraction`, or nil where that does not fit in an `Int`
    /// rather than the trap a plain `*` would be (#682).
    private static func cents(whole: Int, fraction: Int) -> Int? {
        let (hundreds, overflowed) = whole.multipliedReportingOverflow(by: 100)
        guard !overflowed else { return nil }
        let (total, overflowedAgain) = hundreds.addingReportingOverflow(fraction)
        return overflowedAgain ? nil : total
    }

    /// Decares. Both separators are decimal here — see `moneyCents`.
    static func areaDecares(_ text: String) -> Double? {
        let groups = separatedGroups(text)
        guard let groups, let last = groups.last else { return nil }
        if groups.count == 1 { return Double(last) }
        // Only «,» or «.» opens a decimal tail; a SPACE is always grouping
        // (#682). This treated every final separator as decimal, so «1 250»
        // was read as 1.25 decares and sent on the wire a thousand times too
        // small — `separatedGroups` already refuses a space anywhere but
        // before a three-digit group, so all that was missing was which kind
        // of separator came last.
        let lastSeparator = text.trimmingCharacters(in: .whitespacesAndNewlines)
            .last(where: { !$0.isNumber })
        if let lastSeparator, lastSeparator == "," || lastSeparator == "." {
            return Double(groups.dropLast().joined() + "." + last)
        }
        return Double(groups.joined())
    }

    /// Digits split on every separator a keyboard might produce, or nil when
    /// the text is not a number at all. A non-breaking space is included
    /// because that is what an iOS number pad's grouping inserts.
    ///
    /// A SPACE IS NEVER A DECIMAL SEPARATOR, which is the distinction this
    /// originally missed. Every separator was treated alike, so a space could
    /// introduce a decimal tail and «1 23» read as 1.23 — money or decares.
    /// Nonsense producing a plausible number, which on this form reaches an
    /// operator as a real one.
    ///
    /// Only «,» and «.» may open the tail. After a space the group that
    /// follows has to be exactly three digits, because that is the only thing
    /// a space can mean between digits.
    ///
    /// Found by the server session checking its own parsers after I sent it
    /// the «1,2,3,4» case, finding the same hole behind SPACES in both of
    /// theirs, and saying so. My grouping check already refused «1 2 3 4»; it
    /// never looked at a TWO-group input, because the shape I had in mind for
    /// the bug was the shape I had already fixed.
    private static func separatedGroups(_ text: String) -> [String]? {
        let decimalSeparators: Set<Character> = [",", "."]
        let spaceSeparators: Set<Character> = [" ", "\u{00A0}", "\u{202F}", "'"]
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        var groups: [String] = []
        var separators: [Character] = []
        var current = ""
        for character in trimmed {
            if character.isNumber {
                current.append(character)
            } else if decimalSeparators.contains(character)
                        || spaceSeparators.contains(character) {
                guard !current.isEmpty else { return nil }
                groups.append(current)
                separators.append(character)
                current = ""
            } else {
                return nil
            }
        }
        guard !current.isEmpty else { return nil }
        groups.append(current)

        // A group that FOLLOWS A SPACE is a thousands group and nothing else.
        for (index, separator) in separators.enumerated()
        where spaceSeparators.contains(separator) {
            guard groups[index + 1].count == 3 else { return nil }
        }

        // EVERY GROUP BETWEEN THE FIRST AND THE LAST MUST BE EXACTLY THREE
        // DIGITS, because that is what a thousands separator means.
        //
        // Without this, «1,2,3,4» read as 123.40 — the first three groups
        // concatenated into an integer part and the last taken as cents. Not a
        // rounding question: a farmer typing nonsense got a plausible sum
        // insured, and a plausible sum insured on this form reaches an
        // operator as a real number.
        //
        // Found by a test written to assert that nonsense is refused, which is
        // the direction this repo keeps having to be reminded to test in — the
        // parser's happy path was right from the first draft.
        //
        // The FIRST group is deliberately unconstrained: «12345,67» has no
        // thousands separator at all and 12345.67 is a perfectly ordinary
        // amount, so requiring 1–3 there would reject it.
        guard groups.count < 3 || groups.dropFirst().dropLast().allSatisfy({ $0.count == 3 })
        else { return nil }

        return groups
    }
}

// `InsuranceProduct`, the eight-case enum, WAS HERE.
//
// Deleted with the tariff and for the same reason: the catalogue is the
// server's, and a copy of it here is a copy that goes stale silently. The
// fetched `InsuranceCatalogue.Product` replaces it, `kind` carries what
// `isCrop` did, and `name` arrives localised — so `CommodityName` no longer
// resolves the five crops and the equality between the two is asserted rather
// than produced.
//
//     git show a917bf3:Agrent/FarmRisk/InsurancePremium.swift
