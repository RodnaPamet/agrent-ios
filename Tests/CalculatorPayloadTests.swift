import XCTest
@testable import Agrent

/// Turns `Tests/Fixtures/calculator-sample.json` from a one-off reference into
/// a regression gate.
///
/// It is the only evidence that exists for this payload: production returns an
/// empty one (the tenant has zero Seasons, Plantings and CropPlans), so no row,
/// and no element type inside a row, is observable on the wire.
///
/// Decoding goes through `APIClient.decode` rather than a fresh `JSONDecoder`,
/// deliberately. The app's decoder carries a custom ISO 8601 date strategy, and
/// a fresh decoder would not — so a plain-decoder test would pass while the app
/// failed, which is the opposite of useful.
final class CalculatorPayloadTests: XCTestCase {

    private func loadFixture() throws -> Data {
        let bundle = Bundle(for: Self.self)
        guard let url = bundle.url(forResource: "calculator-sample", withExtension: "json")
            ?? bundle.url(forResource: "Fixtures/calculator-sample", withExtension: "json")
        else {
            XCTFail("calculator-sample.json missing from the test bundle")
            return Data()
        }
        return try Data(contentsOf: url)
    }

    private func decoded() async throws -> CalculatorPayload {
        try await APIClient.shared.decode(loadFixture(), as: CalculatorPayload.self)
    }

    func testPayloadDecodes() async throws {
        let payload = try await decoded()
        XCTAssertEqual(payload.rows.count, 2)
        XCTAssertEqual(payload.seasonId, "season_2026")
        XCTAssertFalse(payload.truncated)
    }

    // MARK: - Trap 1: two date spellings, neither a Date

    /// If either of these is ever typed as `Date`, the app's decoder rejects
    /// it and the WHOLE payload fails — not just the field. `priceObservedAt`
    /// is the dangerous one: yyyy-mm-dd is not ISO 8601 date-time in any
    /// spelling the decoder accepts.
    func testBothDateFieldsStayStrings() async throws {
        let payload = try await decoded()
        XCTAssertEqual(payload.generatedAt, "2026-09-21T15:04:09.618Z")
        XCTAssertEqual(payload.rows[0].priceObservedAt, "2026-09-18")
        XCTAssertNil(payload.rows[1].priceObservedAt)
    }

    // MARK: - Trap 2: areaDca comes from the payload

    /// The web recomputes this with an UNROUNDED `haToDca` while the payload
    /// rounds to 2dp, so the two disagree. Every per-dca figure was computed
    /// against the payload's value, so anything shown beside them must use it.
    ///
    /// The shipped fixture cannot show this: both its rows divide evenly, so
    /// recomputing from hectares happens to agree. The divergence is
    /// constructed here rather than borrowed from data that does not contain
    /// it.
    ///
    /// An earlier version asserted it using fixture row 1, which had
    /// `standingCropAreaHa` 12.34 against `areaDca` 45. That was a defect in
    /// the fixture's seed, not a rounding difference — the test passed for the
    /// wrong reason and would have kept passing if the rounding had been
    /// removed entirely.
    func testAreaDcaIsReadNotRecomputed() throws {
        // round2(12.3456 * 10) = 123.46, while the web's unrounded haToDca
        // gives 123.456.
        let json = Data("{\"areaDca\":123.46,\"standingValuePerDca\":210,\"attributableCostPerDca\":90.5,\"marginPerDca\":119.5,\"uncertainty\":\"exact\",\"refusalCode\":null}".utf8)
        let perArea = try JSONDecoder().decode(PerArea.self, from: json)

        let areaHa = 12.3456
        XCTAssertEqual(perArea.areaDca, 123.46, "must be the payload's rounded value")
        XCTAssertNotEqual(
            perArea.areaDca, areaHa * 10,
            "recomputing disagrees with the per-dca figures, which used 123.46"
        )
    }

    func testAreaDcaMatchesTheFixture() async throws {
        let payload = try await decoded()
        XCTAssertEqual(payload.rows[0].perArea.areaDca, 123.4)
        XCTAssertEqual(payload.rows[1].perArea.areaDca, 45)
    }

    // MARK: - The cost per decare's own currency (agri-saas #1614)

    /// A crop with land but no yield forecast: value and margin refused, the
    /// cost rate given (or refused for its own reason).
    private func perArea(_ cost: String) throws -> PerArea {
        let json = #"{"areaDca":0,"costAreaDca":120,"standingValuePerDca":null,"marginPerDca":null,"uncertainty":"exact","refusalCode":"NO_STANDING_CROP_AREA","#
            + cost + "}"
        return try JSONDecoder().decode(PerArea.self, from: Data(json.utf8))
    }

    /// The rate in ITS currency, never the market price's: the two need not
    /// share one, which is why the field exists.
    func testTheCostRateCarriesItsOwnCurrency() throws {
        let euro = try perArea(#""attributableCostPerDca":12.5,"costCurrency":"EUR","costRefusalCode":null"#)
        XCTAssertEqual(euro.costText, "12,50 EUR")
        XCTAssertNil(euro.costRefusalText)

        // No cost row recorded a currency: the farm's display currency, which
        // this app cannot name, so the figure stays bare.
        let bare = try perArea(#""attributableCostPerDca":12.5,"costCurrency":null,"costRefusalCode":null"#)
        XCTAssertEqual(bare.costText, "12,50")

        // A server before #1614 sends neither field, and nothing changes.
        XCTAssertEqual(try perArea(#""attributableCostPerDca":12.5"#).costText, "12,50")
    }

    /// A missing rate says why, in the web's words, rather than the row
    /// silently vanishing.
    func testAMissingCostRateSaysWhy() throws {
        let reasons = [
            ("NO_OCCUPIED_AREA", "Няма парцел, записан с тази култура"),
            ("COST_CURRENCY_MIXED", "Разходите за тази култура са записани в повече от една валута"),
            ("COST_CURRENCY_UNRECORDED", "Валутата на арендата не е записана"),
        ]
        for (code, words) in reasons {
            let refused = try perArea(
                #""attributableCostPerDca":null,"costCurrency":null,"costRefusalCode":""# + code + #"""#)
            XCTAssertNil(refused.costText, code)
            XCTAssertTrue(refused.costRefusalText?.hasPrefix(words) == true,
                          "\(code): \(refused.costRefusalText ?? "nil")")
        }
        let unknown = try perArea(#""attributableCostPerDca":null,"costCurrency":null,"costRefusalCode":"SOMETHING_NEW""#)
        XCTAssertEqual(unknown.costRefusalText, "Разходът на декар не може да се изчисли.")
    }

    // MARK: - Uncertainty: two casings, and an unknown that must not be fatal

    /// The server's whole vocabulary, written out literally rather than
    /// derived from `allCases` — a test generated from the thing it checks
    /// cannot detect a change to it. Source: `uncertainty.ts:31-44`.
    func testEveryServerUncertaintyValueDecodes() throws {
        let expected: [(String, Uncertainty)] = [
            ("exact", .exact), ("atLeast", .atLeast), ("atMost", .atMost),
            ("allocated", .allocated), ("partial", .partial), ("refused", .refused),
        ]
        for (raw, value) in expected {
            let data = Data("\"\(raw)\"".utf8)
            let decoded = try JSONDecoder().decode(Uncertainty.self, from: data)
            XCTAssertEqual(decoded, value, "\(raw) decoded to \(decoded)")
        }
    }

    func testUncertaintyOnTheFixture() async throws {
        let payload = try await decoded()
        XCTAssertEqual(payload.rows[0].netUncertainty, .exact)
        XCTAssertEqual(payload.rows[0].costUncertainty, .allocated)
        XCTAssertEqual(payload.rows[0].perArea.uncertainty, .allocated)
        XCTAssertEqual(payload.rows[1].netUncertainty, .refused)
        XCTAssertEqual(payload.rows[1].costUncertainty, .atLeast)
        XCTAssertEqual(payload.rows[1].perArea.uncertainty, .refused)
    }

    /// Case-insensitivity is kept as cheap defence. It is NOT a workaround for
    /// observed behaviour: the earlier claim that the payload mixed casings
    /// was a fixture defect, and the server uses one convention.
    func testCasingToleranceIsDefenceNotWorkaround() throws {
        for raw in ["EXACT", "Exact", "exact"] {
            let data = Data("\"\(raw)\"".utf8)
            XCTAssertEqual(try JSONDecoder().decode(Uncertainty.self, from: data), .exact)
        }
    }

    /// The `LogEntryType` lesson applied: an uncertainty level the app has
    /// never heard of costs a vague label on one figure, not the screen.
    func testUnknownUncertaintyDegradesInsteadOfThrowing() throws {
        let json = Data("\"SOMETHING_NEW\"".utf8)
        let value = try JSONDecoder().decode(Uncertainty.self, from: json)
        XCTAssertEqual(value, .unknown)
    }

    // MARK: - The refused row reaches what the exact row cannot

    func testRefusedRowCarriesReasonAndNilFigures() async throws {
        let row = try await decoded().rows[1]
        XCTAssertNil(row.netWorth)
        XCTAssertNil(row.pricePerTonne)
        XCTAssertEqual(row.netWorthUnavailableReason, "No market price for SUNFLOWER")
        // Read off the wire, never shown: what the row SAYS is Bulgarian
        // whatever the reason's language (owner, 2026-10-13).
        let said = try XCTUnwrap(row.refusalText, "a refused row said nothing")
        XCTAssertTrue(UserMessage.isBulgarianSentence(said), said)
        XCTAssertTrue(row.showProduceRent)
        XCTAssertTrue(row.rentCurrencyUnknown)
        XCTAssertNil(row.breakEven.breakEvenPricePerTonne)
        XCTAssertEqual(row.perArea.refusalCode, "NO_STANDING_CROP_VALUE")
    }

    func testExactRowCarriesFigures() async throws {
        let payload = try await decoded()
        let row = payload.rows[0]
        XCTAssertEqual(row.netWorth, 29306.31)
        XCTAssertEqual(payload.farm.totals.first?.supportValue, 2752.31)
        XCTAssertEqual(row.costBreakdown.count, 3)
        XCTAssertEqual(row.costCurrencyCodes, ["EUR"])
        XCTAssertEqual(row.expectedTonnes, 61.7, accuracy: 0.001)
    }

    // MARK: - Containers

    func testFarmAndExclusions() async throws {
        let payload = try await decoded()
        XCTAssertEqual(payload.farm.totals.first?.currency, "EUR")
        XCTAssertEqual(payload.farm.totals.first?.refusedCommodities, ["SUNFLOWER"])
        XCTAssertEqual(payload.exclusions.commoditiesWithNoPrice.first?.id, "SUNFLOWER")
        XCTAssertEqual(payload.exclusions.all.count, 2)
        XCTAssertFalse(payload.exclusions.isEmpty)
        XCTAssertEqual(payload.unvalued.noUnitCost, 2)
        XCTAssertFalse(payload.unvalued.isClean)
        XCTAssertEqual(payload.cashOut.first?.categories, ["SEED", "FUEL"])
        XCTAssertEqual(payload.unallocatedToCrop.parcelIds, ["pa_7"])
        XCTAssertEqual(payload.imputedLandCharge.perHa, 480)
    }

    /// A malformed element in a footnote list must not take the calculator
    /// down with it — seven of the nine exclusion arrays have never been
    /// observed with anything in them.
    func testMalformedExclusionElementIsDroppedNotFatal() throws {
        let json = Data("""
        {"plantingsMissingYieldEstimate":[{"id":"ok","label":"fine"},{"nope":1}],
         "plantingsUnknownCommodity":[],"lotsUnresolvedUnit":[],
         "lotsUnknownCommodity":[],"commoditiesWithNoPrice":[],
         "leasesUnresolvedRent":[],"leasesUnattributed":[],
         "leasesProduceRentUnpriced":[],"payrollUnattributable":[]}
        """.utf8)
        let exclusions = try JSONDecoder().decode(Exclusions.self, from: json)
        XCTAssertEqual(exclusions.plantingsMissingYieldEstimate.count, 1)
        XCTAssertEqual(exclusions.plantingsMissingYieldEstimate.first?.id, "ok")
    }

    /// The empty payload production actually returns must decode too.
    func testProductionEmptyPayloadDecodes() async throws {
        let json = Data("""
        {"generatedAt":"2026-09-21T15:04:09.618Z","seasonId":null,"rows":[],
         "farm":{"totals":[],"refusedWithoutCurrency":[]},
         "exclusions":{"plantingsMissingYieldEstimate":[],"plantingsUnknownCommodity":[],
          "lotsUnresolvedUnit":[],"lotsUnknownCommodity":[],"commoditiesWithNoPrice":[],
          "leasesUnresolvedRent":[],"leasesUnattributed":[],"leasesProduceRentUnpriced":[],
          "payrollUnattributable":[]},
         "unvalued":{"noUnitCost":0,"unitMismatch":0},"cashOut":[],
         "unallocatedToCrop":{"amount":0,"areaHa":0,"parcelIds":[],"currencies":[]},
         "imputedLandCharge":{"perHa":null,"areaHa":0,"totalAmount":0,"refusalCode":null},
         "truncated":false}
        """.utf8)
        let payload = try await APIClient.shared.decode(json, as: CalculatorPayload.self)
        XCTAssertTrue(payload.rows.isEmpty)
        XCTAssertNil(payload.seasonId)
        XCTAssertTrue(payload.exclusions.isEmpty)
        XCTAssertTrue(payload.unvalued.isClean)
    }
    // MARK: - The slice field the fixture always had

    /// A COST SLICE WITH NO `variant` MUST DECODE.
    ///
    /// `CalculatorCostSlice` requires `id`, `labelKey` and `value` and not
    /// `variant` — it is a colour hint typed `variant?: …`, and `undefined`
    /// does not survive `JSON.stringify`, so the key is absent for any slice
    /// built without one.
    ///
    /// Non-optional, that threw. And `costBreakdown` is an array inside `rows`
    /// inside the payload, so ONE such slice failed the whole calculator —
    /// every cost, every crop, the net worth — on a money screen, over a
    /// colour this app does not render.
    ///
    /// `calculator-sample.json` carries `variant` on all six of its slices, so
    /// the suite had no way to see it. Same as every operation fixture being a
    /// SPRAY, and the milestone test injecting exactly one unknown key.
    func testACostSliceWithoutAVariantDecodes() async throws {
        let slice = try await APIClient.shared.decode(Data(#"""
        {"id":"s1","labelKey":"costRentLabel","value":1234.5}
        """#.utf8), as: CostSlice.self)
        XCTAssertNil(slice.variant)
        XCTAssertEqual(slice.value, 1234.5)

        let coloured = try await APIClient.shared.decode(Data(#"""
        {"id":"s2","labelKey":"costRentLabel","value":1,"variant":"warning"}
        """#.utf8), as: CostSlice.self)
        XCTAssertEqual(coloured.variant, "warning")
    }

    /// And one bare slice inside a whole array does not take the array down —
    /// which is the blast radius, and the only reason this matters.
    func testOneBareSliceDoesNotFailTheArray() async throws {
        let slices = try await APIClient.shared.decode(Data(#"""
        [{"id":"a","labelKey":"costFieldLabel","value":10,"variant":"brand"},
         {"id":"b","labelKey":"costRentLabel","value":20}]
        """#.utf8), as: [CostSlice].self)
        XCTAssertEqual(slices.count, 2)
        XCTAssertNil(slices.last?.variant)
    }

    /// A seventh colour added server-side must not become a decode failure
    /// either. `String?` rather than a six-case enum: the app renders none of
    /// them, so pinning the set would be inventing work that could only break.
    func testAnUnknownVariantIsCarriedRatherThanRefused() async throws {
        let slice = try await APIClient.shared.decode(Data(#"""
        {"id":"s3","labelKey":"x","value":0,"variant":"critical"}
        """#.utf8), as: CostSlice.self)
        XCTAssertEqual(slice.variant, "critical")
    }

}

/// The per-decare block's words, the web's (`grain.calculator.perArea…`,
/// `uncertaintyAtMost`): why the figures are missing when they are, and
/// what kind of figure the margin is when it is one.
final class PerAreaWordingTests: XCTestCase {

    private func perArea(margin: Double? = nil, uncertainty: Uncertainty = .exact,
                         refusal: String? = nil, areaDca: Double = 0,
                         costAreaDca: Double? = nil) -> PerArea {
        PerArea(areaDca: areaDca, costAreaDca: costAreaDca, standingValuePerDca: nil,
                attributableCostPerDca: nil, marginPerDca: margin, uncertainty: uncertainty,
                refusalCode: refusal, costCurrency: nil, costRefusalCode: nil,
                marginRefusalCode: nil)
    }

    /// «Площ» is the land the cost per dca divides (agri-saas #1606). On a
    /// farm with no yield forecasts the forecast area is 0 while the cost
    /// rate is real; 0 above that rate was the contradiction (#262).
    func testTheLandShownIsTheCostRatesOwnArea() {
        let noForecasts = perArea(uncertainty: .refused, refusal: "NO_STANDING_CROP_AREA",
                                  areaDca: 0, costAreaDca: 6910)
        XCTAssertEqual(noForecasts.landDca, 6910)
        XCTAssertNil(noForecasts.forecastAreaDca, "a 0 forecast area is the refusal note's to say")
        let partial = perArea(areaDca: 500, costAreaDca: 2000)
        XCTAssertEqual(partial.landDca, 2000)
        XCTAssertEqual(partial.forecastAreaDca, 500, "value and margin are per the forecast area, said apart")
        XCTAssertNil(perArea(areaDca: 500, costAreaDca: 500).forecastAreaDca, "one area, one line")
        // A server before #1606: one area for every figure, as before.
        XCTAssertEqual(perArea(areaDca: 450).landDca, 450)
        XCTAssertNil(perArea(areaDca: 450).forecastAreaDca)
    }

    /// They used to vanish without a word — on a farm whose crop area is on
    /// its parcels, every row (agri-saas #1512).
    func testARefusalIsSaidInTheWebsWords() {
        // Since agri-saas #1606: value and margin are refused, the cost per
        // dca is not, and the words say only what is missing.
        XCTAssertEqual(perArea(uncertainty: .refused, refusal: "NO_STANDING_CROP_AREA").refusalText,
                       "Няма площ с прогноза за добив, затова стойността и маржът на декар не се изчисляват.")
        XCTAssertEqual(perArea(uncertainty: .refused, refusal: "NO_STANDING_CROP_VALUE").refusalText,
                       "Няма пазарна цена за реколтата на корен, затова стойността и маржът на декар не се изчисляват.")
        XCTAssertEqual(perArea(uncertainty: .refused, refusal: "SOME_FUTURE_CODE").refusalText,
                       "Стойностите на декар не могат да се изчислят.",
                       "a code this build does not know still says something")
        XCTAssertNil(perArea(margin: 12).refusalText, "positive control: figures, no refusal")
    }

    /// An upper bound shown bare reads as measured.
    func testAnUpperBoundMarginSaysSo() {
        XCTAssertEqual(perArea(margin: 12.5, uncertainty: .atMost).marginText(priceCurrency: "EUR"), "най-много 12,50 EUR")
        XCTAssertEqual(perArea(margin: 12.5).marginText(priceCurrency: nil), "12,50")
        XCTAssertNil(perArea().marginText(priceCurrency: nil))
    }

    /// «Why only 120 dca?» (owner, 2026-12-28): land with no yield is named,
    /// with the place to enter one (agri-saas #4082).
    func testLandWithoutAYieldSaysWhereToEnterOne() throws {
        let none = perArea(uncertainty: .refused, refusal: "NO_STANDING_CROP_AREA", areaDca: 0, costAreaDca: 324.78)
        XCTAssertTrue(none.hasNoForecast)
        XCTAssertEqual(none.yieldNote(entersHere: false), "Очакваният добив се въвежда на сайта, в „Планиране“.")
        XCTAssertNil(none.yieldNote(entersHere: true), "the row above asks for it")
        let part = try XCTUnwrap(perArea(areaDca: 120, costAreaDca: 444.78).yieldNote(entersHere: false))
        XCTAssertTrue(part.hasPrefix("Реколтата и приходът са само за тях."), part)
        XCTAssertEqual(perArea(areaDca: 120, costAreaDca: 444.78).yieldNote(entersHere: true), "Реколтата и приходът са само за тях.")
        XCTAssertNil(perArea(areaDca: 450, costAreaDca: 450).yieldNote(entersHere: false))
        XCTAssertNil(perArea(uncertainty: .refused, refusal: "NO_STANDING_CROP_VALUE", areaDca: 450, costAreaDca: 450).yieldNote(entersHere: false))
    }

    func testAPartialMarginIsCalledUnderstated() {
        XCTAssertEqual(perArea(margin: 3, uncertainty: .partial).partialNote,
                       "Разходът тук включва насаждения без прогноза за добив, затова маржът е занижен.")
        XCTAssertNil(perArea(margin: 3).partialNote)
    }
}
