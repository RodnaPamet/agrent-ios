import XCTest
@testable import Agrent

/// «Продължи»'s check (#362): the amount of product a dose and an area add up
/// to, and the end of the quarantine period. Synthetic doses and areas.
final class TreatmentCheckTests: XCTestCase {
    private func area(decares: Double) -> Area { Area(hectares: decares / 10) }

    /// PRZ's own example: 0,4 л/дка over 176 дка.
    func testTheAmountIsTheDoseTimesTheArea() throws {
        let amount = try XCTUnwrap(TreatmentCheck.amount(dose: Decimal(string: "0.4")!, unitSymbol: "л/дка",
                                                         area: area(decares: 176)))
        XCTAssertEqual(amount.unit, "л")
        XCTAssertEqual(amount.value, 70.4, accuracy: 0.0001)
        XCTAssertEqual(amount.text, "70,4 л")
        XCTAssertEqual(amount.spoken, "70,4 литра")
    }

    /// Bought and measured out in the larger unit once it reaches one.
    func testAThousandOfTheSmallUnitIsTheLargeOne() throws {
        let ml = try XCTUnwrap(TreatmentCheck.amount(dose: 50, unitSymbol: "мл/дка", area: area(decares: 30)))
        XCTAssertEqual(ml.text, "1,5 л")
        let grams = try XCTUnwrap(TreatmentCheck.amount(dose: 25, unitSymbol: "г/дка", area: area(decares: 200)))
        XCTAssertEqual(grams.text, "5 кг")
        XCTAssertEqual(grams.spoken, "5 килограма")
        let small = try XCTUnwrap(TreatmentCheck.amount(dose: 20, unitSymbol: "мл/дка", area: area(decares: 12)))
        XCTAssertEqual(small.text, "240 мл", "under a thousand stays as it was entered")
        XCTAssertEqual(small.spoken, "240 милилитра")
    }

    func testOneIsSpokenInTheSingular() throws {
        let one = try XCTUnwrap(TreatmentCheck.amount(dose: Decimal(string: "0.1")!, unitSymbol: "кг/дка",
                                                      area: area(decares: 10)))
        XCTAssertEqual(one.spoken, "1 килограм")
    }

    /// No unit per area, or no area: no amount, never a guess.
    func testAnAmountThatCantBeWorkedOutIsNone() {
        XCTAssertNil(TreatmentCheck.amount(dose: 2, unitSymbol: "кг", area: area(decares: 10)), "not a rate")
        XCTAssertNil(TreatmentCheck.amount(dose: 2, unitSymbol: "л/т", area: area(decares: 10)), "not per area")
        XCTAssertNil(TreatmentCheck.amount(dose: 2, unitSymbol: "л/дка", area: area(decares: 0)), "no area")
        XCTAssertNil(TreatmentCheck.amount(dose: 2, unitSymbol: "/дка", area: area(decares: 10)), "no quantity")
    }

    /// A rate per hectare multiplies hectares, not decares.
    func testAPerHectareRateUsesHectares() throws {
        let amount = try XCTUnwrap(TreatmentCheck.amount(dose: 2, unitSymbol: "л/ха", area: area(decares: 50)))
        XCTAssertEqual(amount.text, "10 л")
    }

    /// The day plus the period, as the ДНЕВНИК prints it — and the form's
    /// own «Най-ранна дата за прибиране» agrees with the check.
    func testTheEarliestHarvestIsTheDayPlusThePeriod() throws {
        // The calendar the ДНЕВНИК's day arithmetic runs in, here as there.
        let calendar = Calendar(identifier: .gregorian)
        let day = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 5, day: 25)))
        let harvest = try XCTUnwrap(TreatmentCheck.earliestHarvest(after: day, days: 14))
        XCTAssertEqual(calendar.dateComponents([.year, .month, .day], from: harvest),
                       DateComponents(year: 2026, month: 6, day: 8))
        var draft = TreatmentDraft(date: day)
        draft.quarantineText = "14"
        XCTAssertEqual(draft.earliestHarvest, harvest)
    }

    /// Why there is no amount, said rather than left blank.
    func testTheScreenSaysWhyThereIsNoAmount() {
        XCTAssertEqual(TreatmentCheckView.noAmount(area: area(decares: 0)),
                       "Нужното количество не се изчислява: избраните парцели са без площ.")
        XCTAssertEqual(TreatmentCheckView.noAmount(area: area(decares: 5)),
                       "Нужното количество не се изчислява: дозата не е на декар.")
        XCTAssertEqual(TreatmentCheckView.withoutAreaNote(0), "")
        XCTAssertTrue(TreatmentCheckView.withoutAreaNote(2).hasPrefix("2 парцела са без площ"))
    }

    /// The website's review step says the same words (agri-saas #2174).
    /// "Can't be edited" went when the owner made treatments correctable
    /// (2026-10-24, #392).
    func testTheFinalNoteMatchesTheWebsite() {
        XCTAssertEqual(TreatmentCheckView.finalNote, "Проверете данните.")
    }
}

/// «От склада» and «Струва» on the check (agri-saas #4007).
final class StockUsePreviewTests: XCTestCase {
    private let gap = StockText.space

    private func preview(_ json: String) async throws -> StockUsePreview {
        try await APIClient.shared.decode(Data(json.utf8), as: StockUsePreview.self)
    }

    func testItSaysWhatIsThereBeforeAndAfterAndWhatItCosts() async throws {
        let taken = try await preview(#"{"status":"DEDUCTED","used":30,"before":112,"after":82,"unit":{"key":"l","symbol":"L"},"cost":78}"#)
        XCTAssertEqual(taken.change, "30\(gap)л. В склада: 112 → 82\(gap)л")
        XCTAssertEqual(taken.costText, "78,00\(gap)EUR")
        XCTAssertNil(taken.problem)
        XCTAssertFalse(try XCTUnwrap(taken.spokenChange).contains("→"))
    }

    /// A correction (agri-saas #4010) says what was taken so far beside what will be.
    func testACorrectionSaysWhatWasTakenSoFar() async throws {
        let more = try await preview(#"{"status":"DEDUCTED","used":40,"before":80,"after":60,"unit":{"key":"l","symbol":"L"},"cost":50,"earlier":{"used":20,"cost":null},"returned":[]}"#)
        XCTAssertEqual(more.change, "40\(gap)л, досега 20\(gap)л. В склада: 80 → 60\(gap)л")
        XCTAssertEqual(more.costText, "50,00\(gap)EUR, досега без цена")
        XCTAssertNil(more.givenBack)

        let other = try await preview(#"{"status":"SHORT","used":20,"before":10,"after":-10,"unit":{"key":"l","symbol":"L"},"cost":25,"earlier":null,"returned":[{"product":"Препарат А","quantity":20,"unit":{"key":"l","symbol":"L"}}]}"#)
        XCTAssertEqual(other.givenBack, "20\(gap)л Препарат А")
        XCTAssertEqual(other.costText, "25,00\(gap)EUR")

        let same = try await preview(#"{"status":"DEDUCTED","used":20,"before":80,"after":80,"unit":{"key":"l","symbol":"L"},"cost":25,"earlier":{"used":20,"cost":25},"returned":[]}"#)
        XCTAssertFalse(same.saysSomething, "the store and the cost stay as they are")
    }

    func testNotEnoughIsSaidAndAnUnknownPriceIsNoZero() async throws {
        let short = try await preview(#"{"status":"SHORT","used":20,"before":10,"after":-10,"unit":{"key":"l","symbol":"L"},"cost":null}"#)
        XCTAssertTrue(try XCTUnwrap(short.problem).contains("не достигат 10\(gap)л"))
        XCTAssertEqual(short.costText, StockText.noPrice)
    }

    func testNothingTakenSaysWhyAndHasNoCost() async throws {
        let none = #","used":null,"before":null,"after":null,"unit":null,"cost":null}"#
        let missing = try await preview(#"{"status":"NO_STOCK""# + none)
        XCTAssertNil(missing.change)
        XCTAssertNil(missing.costText)
        XCTAssertEqual(missing.problem, "Този продукт го няма в склада.")
        for status in ["DIARY_OFF", "MODULE_OFF", "SOMETHING_NEW"] {
            let silent = try await preview("{\"status\":\"\(status)\"" + none)
            XCTAssertFalse(silent.saysSomething, status)
        }
    }

    func testOnlyAUseKnownWholeIsAskedAbout() async throws {
        let items = try await APIClient.shared.decode(Data(#"""
        [{"id":"i1","name":"Тор","category":"FERTILIZER"}]
        """#.utf8), as: [InputItem].self)
        let unit = Unit(id: "u1", key: "kg-per-daa", name: nil, symbol: "кг/дка", measure: "RATE")
        let calendar = Calendar(identifier: .gregorian)
        let day = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 12, day: 27)))
        func use(_ item: InputItem?, hectares: Double = 1.1 + 2.2, without: Int = 0) -> PlannedStockUse? {
            let record = TreatmentRecord(
                kind: .fertilize, date: day, productName: "Тор", newProduct: nil, quarantineDays: nil, pest: nil,
                dose: Decimal(string: "0.4")!, doseUnitID: "u1", technique: nil, phenophase: nil, parcelIDs: ["p"],
                treatedAreas: [:], parcelAreas: [:], activity: nil, harvestKg: nil)
            return PlannedStockUse(record, item: item, doseUnit: unit,
                                   total: .init(area: Area(hectares: hectares), parcels: 1, withoutArea: without))
        }
        let path = try XCTUnwrap(use(items[0])).path
        XCTAssertTrue(path.hasSuffix("/items/i1/use-preview?dose=0.4&unit=kg-per-daa&areaHa=3.3&day=2026-12-27"), path)
        XCTAssertNil(use(nil), "a product the farm does not have yet")
        XCTAssertNil(use(items[0], without: 1), "a part would read as the whole")
        XCTAssertNil(use(items[0], hectares: 0))
    }
}
