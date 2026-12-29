import Foundation

/// The grain calculator payload.
///
/// Modelled from `Tests/Fixtures/calculator-sample.json` — the output of the
/// server's real `buildCalculatorPayload()` — rather than from a description
/// of it. Production returns an EMPTY payload for this tenant (zero Seasons,
/// zero Plantings, zero CropPlans), so the wire cannot exercise any of the
/// element types below and the fixture is the only evidence there is.
///
/// TWO DATE SPELLINGS IN ONE PAYLOAD, and neither is a `Date`:
///
///     generatedAt      "2026-09-21T15:04:09.618Z"   full ISO, fractional
///     priceObservedAt  "2026-09-18"                 DATE ONLY, yyyy-mm-dd
///
/// `APIClient`'s decoder accepts ISO 8601 with and without fractional seconds
/// and NOTHING else, so typing `priceObservedAt` as `Date` fails the WHOLE
/// payload — every row gone, not just that field. Both stay `String`. The
/// journal's `occurredAt` genuinely is a `Date` and keeps that treatment; this
/// payload only looks similar.
struct CalculatorPayload: Decodable, Equatable, Sendable {
    let generatedAt: String
    let seasonId: String?
    let rows: [CalculatorRow]
    let farm: FarmSummary
    let exclusions: Exclusions
    let unvalued: UnvaluedCounts
    let cashOut: [CashOutBucket]
    let unallocatedToCrop: UnallocatedToCrop
    let imputedLandCharge: ImputedLandCharge
    let truncated: Bool
    /// What the store gave (agri-saas #3888). nil from a server before it.
    var stockUse: StockUse? = nil
    /// What the support rates come to on each crop's land (agri-saas #3996).
    /// nil from a server before it.
    var support: FarmSupport? = nil
    /// The harvest the expected yields are for (agri-saas #4085). nil from a
    /// server before it, which takes none.
    var harvestYear: Int? = nil
}

/// The published support on the farm's land, in euro. An estimate, and in no
/// net worth: the server adds it to nothing.
///
/// Never the rate times the crop's area here: the redistributive payment is
/// for the first 300 дка of the whole FARM, which only the server knows, and
/// each crop has its share of them.
struct FarmSupport: Decodable, Equatable, Sendable {
    let currency: String
    let amount: Double
    let crops: [Crop]

    struct Crop: Decodable, Equatable, Sendable {
        let commodity: String
        let amount: Double
        let lines: [Line]
    }

    struct Line: Decodable, Equatable, Sendable, Identifiable {
        let scheme: String
        let label: AgroCalendar.Text
        let campaign: Int
        let amount: Double
        /// The land the sum is for: the crop's own, or its share.
        let areaDca: Double
        /// Why it is less than the crop's land: only a share of the farm's
        /// first hectares, or parcels too small for this payment. Absent in
        /// an answer kept from before the server said so (agri-saas #4014).
        var shared: Bool?
        var smallParcelsDca: Double?
        let perDaEurCents: Int
        let converted: Bool
        let note: AgroCalendar.Text?
        var id: String { scheme }
    }

    func crop(_ commodity: String) -> Crop? { crops.first { $0.commodity == commodity } }
}

/// How much to trust a figure.
///
/// The server's vocabulary, all lowercase, from `uncertainty.ts:31-44`:
///
///     exact  atLeast  atMost  allocated  partial  refused
///
/// A NOTE ON A RETRACTED CLAIM, because it was committed and pushed. An
/// earlier version of this file recorded that the payload used TWO casing
/// conventions — lowercase for `netUncertainty`/`costUncertainty` and
/// UPPERCASE for `perArea`/`breakEven` — and said it was "measured, not
/// assumed". That was wrong. It was measured, but against a fixture whose
/// seed had those values hand-written; the mapper passed them through
/// verbatim and the defect looked exactly like a server inconsistency. The
/// server has one vocabulary and there is nothing to fix on it.
///
/// Matching stays case-insensitive anyway, as cheap defence — but it is
/// defence against a hypothetical, NOT a workaround for observed behaviour,
/// and nobody should read it as evidence the server is inconsistent.
///
/// `.unknown` is the part that matters and is unaffected. `LogEntryType`
/// shipped six cases against the server's ten, and because that field is a
/// non-optional enum ONE unrecognised value would have failed the entire list
/// decode — every row vanishing, not just the odd one. A server that adds an
/// uncertainty level should cost us a vague label on one figure, not a blank
/// screen.
enum Uncertainty: String, CaseIterable, LenientDecodable, Sendable {
    static var unknownCase: Uncertainty { .unknown }

    case exact
    case atLeast
    case atMost
    case allocated
    case partial
    case refused
    /// Anything the server adds that this build has not heard of.
    case unknown

}

struct CalculatorRow: Decodable, Equatable, Sendable, Identifiable {
    let commodity: String
    let pricePerTonne: Double?
    let priceCurrency: String?
    /// yyyy-mm-dd. NOT a `Date` — see the type header.
    let priceObservedAt: String?
    let priceSource: String?

    let standingCropAreaHa: Double
    /// The land the crop OCCUPIES: every parcel it is on, by its plantings
    /// if it has any, else the parcel itself (agri-saas #1606). Not
    /// `standingCropAreaHa`, which counts only land with a yield forecast and
    /// is 0 on a farm with no real plantings. The «Култура» sheet multiplies
    /// a per-dca cost by THIS. Optional, so a server from before it reads.
    let occupiedAreaHa: Double?
    let standingCropExpectedKg: Double
    /// One number for all the farm's land with the crop. nil: not entered.
    var farmYieldKgPerDca: Double? = nil
    let standingCropValue: Double?

    let perArea: PerArea
    let breakEven: BreakEven

    let grainOnHandTonnes: Double
    let grainOnHandValue: Double?
    let rentCostProduceKg: Double
    let rentCostProduceValue: Double?

    let payrollAllocated: Bool
    let cashCostTotal: Double
    /// The part of `cashCostTotal` that is stock used on this crop, by kind.
    var stockUseByCategory: [StockUse.Part]? = nil
    let unvaluedNoUnitCost: Int
    let unvaluedUnitMismatch: Int

    let netWorth: Double?
    /// The server's English sentence. Kept as the FALLBACK, never as the
    /// first choice — see `netWorthUnavailableCode`.
    let netWorthUnavailableReason: String?

    /// The machine-readable reason, which is the one worth having.
    ///
    /// PARITY GAP 1. The app decoded only `…Reason` and rendered it, so a
    /// Bulgarian screen showed an English sentence every time net worth
    /// could not be computed — and that is an ORDINARY state on this
    /// payload, not an edge case.
    ///
    /// The web does not render the English either. `explainRefusal` in
    /// `uncertainty.ts` translates a recognised code and falls back to the
    /// English only for one it does not know:
    ///
    ///     if (isKnownRefusalCode(code)) return translate(`refusal.${code}`)
    ///     return fallbackEnglish
    ///
    /// `refusalText` below is that rule, in Swift, against the same code
    /// map every other server error goes through.
    let netWorthUnavailableCode: String?

    /// `Record<string, string> | null`, with keys set per-code on the same
    /// branch that sets the code:
    ///
    ///     NO_MARKET_PRICE               { commodity }   canonical SLUG
    ///     COST_PRICE_CURRENCY_MISMATCH  { costCurrency, priceCurrency }
    ///     the other two                 null
    ///
    /// Null on every row this tenant returns — because its data refuses on
    /// none of those branches, NOT because the field is vestigial. Two of
    /// the four populate it the moment a farm grows a crop with no price
    /// series, which is the commonest refusal of the four.
    ///
    /// `[String: String]` is safe here for a reason `Parcel.properties` is
    /// not: that one has mixed value types, so even this annotation would
    /// fail the whole payload on one Int. This is typed `string` on the
    /// server side.
    let netWorthUnavailableParams: [String: String]?

    /// What to actually show: Bulgarian when the code is known, the
    /// server's reason when it is Bulgarian, a generic line when it is
    /// English (owner, 2026-10-13), and nothing when there is no refusal at
    /// all.
    ///
    /// Never the code itself. An identifier is not a sentence in any
    /// language.
    var refusalText: String? {
        guard netWorthUnavailableCode != nil || netWorthUnavailableReason != nil else { return nil }
        return RefusalText.resolve(
            code: netWorthUnavailableCode,
            params: netWorthUnavailableParams,
            fallback: netWorthUnavailableReason
        ) ?? RefusalText.netWorthUnavailable
    }

    let netUncertainty: Uncertainty
    let costUncertainty: Uncertainty
    let costCurrencyCodes: [String]
    let rentCurrencyUnknown: Bool
    let showProduceRent: Bool
    let costBreakdown: [CostSlice]

    var id: String { commodity }

    /// Expected tonnage, derived rather than requested.
    ///
    /// The web computes this client-side too (`CalculatorClient.tsx:473`), so
    /// deriving it matches rather than diverges.
    var expectedTonnes: Double { standingCropExpectedKg / 1000 }

    /// No yield entered, no grain in store and no cost: the server's net
    /// worth is a true 0 that says nothing about the crop.
    var nothingToValue: Bool { perArea.hasNoForecast && netWorth == 0 }

    /// The margin per decare when it may be shown: the value is in
    /// `priceCurrency`, so that is what a cost must agree with to be
    /// subtracted. See `PerArea.marginRefusal`.
    var shownMarginPerDca: Double? { perArea.shownMargin(priceCurrency: priceCurrency) }
}

/// Per-decare figures.
///
/// USE THE AREAS FROM HERE. Do not recompute them from `standingCropAreaHa`:
/// the web does exactly that at `CalculatorClient.tsx:472` via an UNROUNDED
/// `haToDca`, while these are rounded to 2dp at `per-area.ts`. The web
/// therefore carries two values of the same name that differ, and every
/// per-dca figure here was computed against one of THESE, so anything shown
/// beside a figure has to be that figure's own area.
///
/// ── Two denominators since agri-saas #1606 ──
///
///     areaDca      yield-covered land: value and margin per dca
///     costAreaDca  the land the crop occupies: cost per dca
///
/// The cost rate needs only the cost and the land, so it is given even when
/// value and margin are refused. On a farm with no yield forecasts `areaDca`
/// is 0 while the cost rate is real; showing 0 as «Площ» above it was the
/// contradiction #262 fixes.
struct PerArea: Decodable, Equatable, Sendable {
    let areaDca: Double
    /// The denominator of `attributableCostPerDca`. nil from a server before
    /// #1606, which divided the cost by `areaDca` too.
    let costAreaDca: Double?
    let standingValuePerDca: Double?
    /// The harvest and the expected subsidies of one decare; with no expected
    /// yield the subsidies alone (owner, 2026-12-29, agri-saas #4088). nil from
    /// a server before it: see `shownIncome`.
    var incomePerDca: Double? = nil
    let attributableCostPerDca: Double?
    let marginPerDca: Double?
    let uncertainty: Uncertainty
    let refusalCode: String?
    /// The currency `attributableCostPerDca` is in (agri-saas #1614), which
    /// is NOT `priceCurrency`: a cost and a market price need not share one.
    ///
    /// nil means no cost row recorded a currency, which by the server's
    /// convention is the farm's display currency. This app has no such
    /// setting to name, so the rate is shown bare there, as before.
    let costCurrency: String?
    /// Why `attributableCostPerDca` is nil, and non-nil exactly when it is
    /// (#1614). A separate vocabulary from `refusalCode`, which explains
    /// value and margin: the cost rate can be refused while they stand.
    let costRefusalCode: String?
    /// Why `marginPerDca` is nil, and non-nil exactly when it is (agri-saas
    /// #2272). The value side's codes, the cost side's, and one of its own,
    /// `COST_PRICE_CURRENCY_MISMATCH`. nil from a server before it.
    let marginRefusalCode: String?
}

extension PerArea {
    /// The land shown as «Площ»: what the crop occupies, which the cost per
    /// dca beside it is divided by. Before #1606 there was one area for all.
    var landDca: Double { costAreaDca ?? areaDca }

    /// The yield-covered area, shown on its own line only where it differs
    /// from the land and is not 0. That is the area the value and margin are
    /// per; the refusal note covers a 0.
    var forecastAreaDca: Double? {
        guard let costAreaDca, areaDca > 0, abs(areaDca - costAreaDca) >= 0.005 else { return nil }
        return areaDca
    }

    var shownIncome: Double? { incomePerDca ?? standingValuePerDca }
    /// No harvest in it yet.
    var incomeIsSupportAlone: Bool { incomePerDca != nil && standingValuePerDca == nil }

    var hasNoForecast: Bool { refusalCode == "NO_STANDING_CROP_AREA" }

    /// What the figures stand on, when some of the land has no expected yield
    /// (agri-saas #4082). `entersHere`: the row above takes one (#4085); a
    /// server before that has it on the website alone.
    func yieldNote(entersHere: Bool) -> String? {
        if hasNoForecast { return entersHere ? nil : "Очакваният добив се въвежда на сайта, в „Планиране“." }
        guard forecastAreaDca != nil else { return nil }
        return entersHere
            ? "Реколтата и приходът са само за тях."
            : "Реколтата и приходът са само за тях. За другата земя добивът се въвежда на сайта, в „Планиране“."
    }

    /// Why there are no per-decare figures, in the web's words
    /// (`grain.calculator.perAreaNoArea` / `perAreaNoValue`); nil when there
    /// are some. They used to vanish without a word: «Площ» stood alone, and
    /// a farm whose crop area is on its parcels rather than on plantings
    /// (agri-saas #1512) read as a calculator with nothing to say. A code this
    /// build does not know still says something.
    var refusalText: String? {
        guard refusalCode != nil else { return nil }
        return RefusalText.resolve(code: refusalCode, params: nil,
                                   fallback: "Стойностите на декар не могат да се изчислят.")
    }

    /// The cost per decare in its own currency, as the web prints it: two
    /// decimals and the code.
    var costText: String? {
        attributableCostPerDca.map { Money.text($0, costCurrency) }
    }

    /// Why there is no cost per decare, in the web's words
    /// (`grain.calculator.costPerDca*`); nil when there is one. A code this
    /// build does not know still says something.
    var costRefusalText: String? {
        guard attributableCostPerDca == nil, costRefusalCode != nil else { return nil }
        return RefusalText.resolve(code: costRefusalCode, params: nil,
                                   fallback: "Разходът на декар не може да се изчисли.")
    }

    /// The margin as the web writes it: «най-много …» when it is an upper
    /// bound (`uncertaintyAtMost`). A bare figure there reads as measured.
    func marginText(priceCurrency: String?) -> String? {
        shownMargin(priceCurrency: priceCurrency)
            .map { uncertainty == .atMost ? "най-много \(Money.text($0, priceCurrency))" : Money.text($0, priceCurrency) }
    }

    /// The margin, unless the cost it subtracts cannot be subtracted.
    func shownMargin(priceCurrency: String?) -> Double? {
        marginRefusal(priceCurrency: priceCurrency) == nil ? marginPerDca : nil
    }

    /// Why there is no margin per decare, as a code; nil when there is one.
    ///
    /// agri-saas #2259: a server before #2272 published `marginPerDca`
    /// whenever the VALUE side could be computed, even when the cost could
    /// not be subtracted from it. Two cases, both a figure in no currency at
    /// all:
    ///
    /// - the cost rate refused — costs in two currencies
    ///   (`COST_CURRENCY_MIXED`), or one of the other cost-side reasons;
    /// - costs in ONE currency that is not the price's
    ///   (`COST_PRICE_CURRENCY_MISMATCH`). The cost rate stands there, since
    ///   «20,00 EUR» is a good figure (#1606); only the subtraction is wrong.
    ///   The server's own test: both currencies named, and different. A cost
    ///   with no currency is the farm's display currency and agrees, as net
    ///   worth assumes.
    ///
    /// From #2272 the server says so itself, and the checks here stay anyway:
    /// they make a server of either age read the same, and the margin is a
    /// figure that is wrong in units when it is wrong at all.
    func marginRefusal(priceCurrency: String?) -> String? {
        if let marginRefusalCode { return marginRefusalCode }
        guard marginPerDca != nil else { return refusalCode }
        if let costRefusalCode { return costRefusalCode }
        if let costCurrency, let priceCurrency, costCurrency != priceCurrency {
            return "COST_PRICE_CURRENCY_MISMATCH"
        }
        return nil
    }

    /// Why «Марж / дка» is missing, in the web's words
    /// (`grain.calculator.marginPerDca*`, agri-saas #2272); nil when it is
    /// shown, or when `refusalText` has said it already.
    ///
    /// The web says the reason once, on the margin line, for all six codes.
    /// This screen already shows the value side's reason above, as
    /// `refusalText`, and that sentence names the margin too («…стойността и
    /// маржът на декар не се изчисляват»). So the margin line adds a sentence
    /// only for the other reasons. The words are the web's; the place differs
    /// because this layout has a value line that explains itself and the
    /// web's has none. Don't "fix" it back to all six: it would print the
    /// same sentence twice.
    ///
    /// The cost-side codes have their own sentences here rather than the
    /// cost line's: those say the COST per decare is not computed, which is
    /// true but is not what this line is about.
    func marginRefusalText(priceCurrency: String?) -> String? {
        guard let code = marginRefusal(priceCurrency: priceCurrency), code != refusalCode else { return nil }
        return Self.marginRefusals[code] ?? "Маржът на декар не може да се изчисли."
    }

    /// `messages/bg/app.json` `grain.calculator`, word for word.
    private static let marginRefusals: [String: String] = [
        "COST_CURRENCY_MIXED":
            "Разходите за тази култура са в повече от една валута, затова маржът на декар не се изчислява — изваждането им би го изкривило.",
        "COST_CURRENCY_UNRECORDED":
            "Валутата на арендата не е записана в договора, затова маржът на декар не се изчислява.",
        "NO_OCCUPIED_AREA":
            "Няма парцел, записан с тази култура, затова разходът не може да бъде отнесен и маржът на декар не се изчислява.",
        "COST_PRICE_CURRENCY_MISMATCH":
            "Разходите за тази култура са в различна валута от пазарната цена, затова маржът на декар не се изчислява.",
    ]

    /// The web's `perAreaPartial`: the cost takes in plantings with no yield
    /// estimate, so the margin is understated.
    var partialNote: String? {
        uncertainty == .partial
            ? "Разходът тук включва насаждения без прогноза за добив, затова маржът е занижен."
            : nil
    }
}

struct BreakEven: Decodable, Equatable, Sendable {
    let breakEvenPricePerTonne: Double?
    let marketPricePerTonne: Double?
    let currency: String?
    let coverPercent: Double?
    let covered: Bool?
    let uncertainty: Uncertainty
    let refusalCode: String?
}

struct CostSlice: Decodable, Equatable, Sendable, Identifiable {
    let id: String
    let labelKey: String
    let value: Double

    /// OPTIONAL, and this was `String` until the calculator was documented.
    ///
    /// `CalculatorCostSlice` requires `id`, `labelKey` and `value` — and NOT
    /// this. It is a colour hint (`brand | success | warning | error | info |
    /// neutral`), typed `variant?: …` on the server, and `undefined` does not
    /// survive `JSON.stringify`: the key is simply ABSENT on the wire for any
    /// slice built without one.
    ///
    /// Non-optional, an absent key throws — and because `costBreakdown` is an
    /// array inside `rows` inside the payload, one such slice fails the WHOLE
    /// calculator. Every cost, every crop, the net worth, gone, on a money
    /// screen, over a colour nothing here even renders.
    ///
    /// ── Why the fixture could not catch it ──
    ///
    /// `calculator-sample.json` carries `variant` on all six of its slices, so
    /// the case does not exist in the suite. The same shape as every
    /// parcel-history operation fixture being a SPRAY, which is why a null
    /// dose survived review, and as the milestone test injecting exactly ONE
    /// unknown key, which is why two collapsing into one row survived.
    /// A fixture that only contains the easy case is not a check.
    ///
    /// ── Kept rather than deleted ──
    ///
    /// NOTHING IN THIS APP READS IT. `Location.createdAt` was the same
    /// yesterday and was made optional rather than removed, for the same
    /// reason: the field is real, the shape is worth documenting, and a
    /// future styling pass should not have to rediscover that the server
    /// already sends a severity for each slice. It is `String?` and not an
    /// enum because six colour names the app does not use would be inventing
    /// work, and a seventh added server-side must not become a decode failure.
    let variant: String?
}

/// The farm's totals, one per currency — and the crops in none of them.
struct FarmSummary: Decodable, Equatable, Sendable {
    let totals: [FarmTotal]

    /// Crops left out of every total because they have no market price at
    /// all — "no price currency either", so they belong to no currency's
    /// bucket and no row above can name them. The server reports them "so the
    /// omission is still visible" (`grain-net-worth.ts`), and the screen does.
    ///
    /// Not modelled until the spec typed it (`string[]`, agrent-ios#182): it
    /// was empty everywhere observed, and guessing an element type is the
    /// `LogEntryType` mistake. Read leniently — absent is "none" — because a
    /// server without it must still give the farmer their totals.
    let refusedWithoutCurrency: [String]

    init(totals: [FarmTotal], refusedWithoutCurrency: [String] = []) {
        self.totals = totals
        self.refusedWithoutCurrency = refusedWithoutCurrency
    }

    private enum CodingKeys: String, CodingKey { case totals, refusedWithoutCurrency }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        totals = try c.decode([FarmTotal].self, forKey: .totals)
        refusedWithoutCurrency = (try? c.decodeIfPresent([String].self, forKey: .refusedWithoutCurrency)) ?? []
    }
}

struct FarmTotal: Decodable, Equatable, Sendable, Identifiable {
    let currency: String
    let netWorth: Double
    let refusedCommodities: [String]
    /// Of `netWorth`, what is expected subsidies (agri-saas #4088).
    var supportValue: Double? = nil

    var id: String { currency }
}

struct ExclusionItem: Decodable, Equatable, Sendable, Identifiable {
    let id: String
    let label: String
}

/// Nine buckets of "what this figure could not account for".
///
/// Only two were ever populated in the fixture and none in production, so
/// seven element types rested on the two observed; the spec types all nine
/// now (agrent-ios#182). Still decoded LENIENTLY: an element that does not
/// match `ExclusionItem` is dropped rather than failing the payload, so a
/// surprise in a footnote cannot take the whole calculator down with it —
/// documented or not, that is the right trade for an explanation of a figure.
struct Exclusions: Decodable, Equatable, Sendable {
    let plantingsMissingYieldEstimate: [ExclusionItem]
    let plantingsUnknownCommodity: [ExclusionItem]
    let lotsUnresolvedUnit: [ExclusionItem]
    let lotsUnknownCommodity: [ExclusionItem]
    let commoditiesWithNoPrice: [ExclusionItem]
    let leasesUnresolvedRent: [ExclusionItem]
    let leasesUnattributed: [ExclusionItem]
    let leasesProduceRentUnpriced: [ExclusionItem]
    let payrollUnattributable: [ExclusionItem]

    var isEmpty: Bool { all.isEmpty }

    var all: [ExclusionItem] {
        plantingsMissingYieldEstimate + plantingsUnknownCommodity
            + lotsUnresolvedUnit + lotsUnknownCommodity + commoditiesWithNoPrice
            + leasesUnresolvedRent + leasesUnattributed
            + leasesProduceRentUnpriced + payrollUnattributable
    }

    /// Declared explicitly: writing `init(from:)` suppresses the synthesized
    /// `CodingKeys`, so without this the compiler reports
    /// "cannot find 'CodingKeys' in scope".
    private enum CodingKeys: String, CodingKey {
        case plantingsMissingYieldEstimate
        case plantingsUnknownCommodity
        case lotsUnresolvedUnit
        case lotsUnknownCommodity
        case commoditiesWithNoPrice
        case leasesUnresolvedRent
        case leasesUnattributed
        case leasesProduceRentUnpriced
        case payrollUnattributable
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func lenient(_ key: CodingKeys) -> [ExclusionItem] {
            guard var list = try? c.nestedUnkeyedContainer(forKey: key) else { return [] }
            var items: [ExclusionItem] = []
            while !list.isAtEnd {
                if let item = try? list.decode(ExclusionItem.self) {
                    items.append(item)
                } else {
                    // Skip the element without aborting: decoding a throwaway
                    // advances the container past it.
                    _ = try? list.decode(AnySkipped.self)
                }
            }
            return items
        }
        plantingsMissingYieldEstimate = lenient(.plantingsMissingYieldEstimate)
        plantingsUnknownCommodity = lenient(.plantingsUnknownCommodity)
        lotsUnresolvedUnit = lenient(.lotsUnresolvedUnit)
        lotsUnknownCommodity = lenient(.lotsUnknownCommodity)
        commoditiesWithNoPrice = lenient(.commoditiesWithNoPrice)
        leasesUnresolvedRent = lenient(.leasesUnresolvedRent)
        leasesUnattributed = lenient(.leasesUnattributed)
        leasesProduceRentUnpriced = lenient(.leasesProduceRentUnpriced)
        payrollUnattributable = lenient(.payrollUnattributable)
    }

    private struct AnySkipped: Decodable {}
}

struct UnvaluedCounts: Decodable, Equatable, Sendable {
    let noUnitCost: Int
    let unitMismatch: Int

    var isClean: Bool { noUnitCost == 0 && unitMismatch == 0 }
}

struct CashOutBucket: Decodable, Equatable, Sendable, Identifiable {
    let currency: String
    let amount: Double
    let categories: [String]

    var id: String { currency }
}

struct UnallocatedToCrop: Decodable, Equatable, Sendable {
    let amount: Double
    let areaHa: Double
    let parcelIds: [String]
    let currencies: [String]
}

/// The imputed charge for land the farm owns rather than rents.
///
/// `totalAmount` IS NULLABLE, and this was found the hard way: production
/// sends null for it, the field was modelled non-optional, and the whole
/// payload failed to decode. The screen showed a 21-hour-old cache instead
/// — `CachedResource` falls back on a decode failure exactly as it should,
/// which meant the bug was invisible for as long as the cache was warm and
/// would have surfaced as a broken screen on a fresh install.
///
/// A cache that hides a decode failure is the right behaviour and a bad
/// oracle. Nothing on the screen said "this did not decode"; it said
/// "последно обновено преди 21 часа", which reads as a network problem.
///
/// `perHa` was already optional and `areaHa` is not, which matches the
/// data: the two computed figures are refused together — `refusalCode`
/// says why — while the area is an input that is always known. That
/// reasoning is not measured, only consistent, so if `areaHa` ever arrives
/// null it is this comment that was wrong.
struct ImputedLandCharge: Decodable, Equatable, Sendable {
    let perHa: Double?
    let areaHa: Double
    let totalAmount: Double?
    let refusalCode: String?
}
