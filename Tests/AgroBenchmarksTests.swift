import XCTest
@testable import Agrent

/// National yields and support rates (#638): the server's answer reads, a
/// crop finds its figures by its canonical commodity, and only euro the
/// server converted is shown.
final class AgroBenchmarksTests: XCTestCase {

    /// `GET /api/agro-benchmarks` as the server sends it
    /// (`Tests/Fixtures/agro-benchmarks.json`, dumped from agri-saas#3157 and
    /// moved to the Campaign 2025 euro order by agri-saas#3166).
    private func figures() throws -> AgroBenchmarks {
        let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "agro-benchmarks", withExtension: "json"))
        return try JSONDecoder().decode(AgroBenchmarks.self, from: Data(contentsOf: url))
    }

    func testTheServersAnswerReads() throws {
        let figures = try figures()
        XCTAssertEqual(figures.yields.count, 13)
        XCTAssertEqual(figures.supportRates.count, 10)
        XCTAssertEqual(figures.shownRates.count, 10, "every rate carries the server's euro figure")
        XCTAssertEqual(figures.campaign, 2025)
    }

    /// agri-saas#3166: the 2025 order is in euro, so its rates are divided,
    /// not converted, and must not carry «превалутирано»; the protein rate is
    /// still the 2024 leva one, and says so.
    func testOnlyARateConvertedFromLevaIsMarkedConverted() throws {
        let figures = try figures()
        let pepper = try XCTUnwrap(figures.shownRates.first { $0.scheme == "veg-pepper" })
        XCTAssertFalse(pepper.isConverted)
        XCTAssertEqual(BenchmarkWords.rateNote(pepper), "по МЗХ (2025)")
        let protein = try XCTUnwrap(figures.rates(for: "peas").first)
        XCTAssertTrue(protein.isConverted)
        XCTAssertTrue(BenchmarkWords.rateNote(protein).hasPrefix("по МЗХ (2024), превалутирано. "))
        XCTAssertTrue(BenchmarkWords.rateNote(protein).contains("2025"))
        // An older server sent no currency: every rate then was in leva.
        let json = #"{"supportRates":[{"scheme":"a","campaign":2024,"perDaEurCents":500}]}"#
        let old = try XCTUnwrap(try JSONDecoder().decode(AgroBenchmarks.self, from: Data(json.utf8)).shownRates.first)
        XCTAssertTrue(old.isConverted)
    }

    func testAYieldIsShownPerDecareAsTheHectareFigureOverTen() throws {
        let wheat = try XCTUnwrap(try figures().yield(for: "wheat"))
        XCTAssertEqual(wheat.kgPerHa, 5731)
        XCTAssertEqual(BenchmarkWords.yieldValue(wheat), "573,1 кг/дка")
        XCTAssertEqual(BenchmarkWords.yieldLabel(wheat), "Среден добив за страната (2024)")
    }

    func testRapeseedIsFoundByItsCanonicalSlug() throws {
        // The calculator and the calendar join on `rapeseed`; the first
        // compile wrote `canola`, which nothing would have found.
        XCTAssertNotNil(try figures().yield(for: "rapeseed"))
        XCTAssertNil(try figures().yield(for: "canola"))
    }

    func testProteinCropsEarnTheProteinRateInEuro() throws {
        let figures = try figures()
        for crop in ["peas", "lentils", "soybean"] {
            XCTAssertEqual(figures.rates(for: crop).map(\.scheme), ["protein"], crop)
        }
        let protein = try XCTUnwrap(figures.rates(for: "peas").first)
        XCTAssertEqual(protein.perDaEurCents, 1302)
        XCTAssertEqual(BenchmarkWords.perDa(1302), "13,02 EUR на дка")
        // Control: a crop with no coupled scheme has none.
        // No area payment in this fixture, so wheat has nothing here.
        XCTAssertTrue(figures.rates(for: "wheat").isEmpty)
        XCTAssertTrue(figures.rates(for: nil).isEmpty)
    }

    func testTheOverThirtyHectareRateIsSaidInDecares() throws {
        let fruit = try XCTUnwrap(try figures().shownRates.first { $0.scheme == "fruit" })
        // РД 09-470/2026: 1 126,54 / 751,03 евро/ха.
        XCTAssertEqual(fruit.perDaEurCents, 11265)
        XCTAssertEqual(BenchmarkWords.over300(try XCTUnwrap(fruit.perDaOver30EurCents)), "Над 300 дка: 75,10 EUR на дка")
    }

    func testARateWithoutTheServersEuroIsNotShown() throws {
        // EUR only: the lev figure is never on screen, so a rate the server
        // did not convert is left out rather than shown in leva.
        let json = #"""
        {"supportRates":[
          {"scheme":"a","label":{"bg":"А"},"campaign":2024,"perDaEurCents":null,"commodities":["peas"]},
          {"scheme":"b","label":{"bg":"Б"},"campaign":2024,"perDaEurCents":500,"commodities":["peas"]},
          {"scheme":"broken"}
        ],"yields":[{"commodity":"wheat","harvest":2024,"kgPerHa":"много"}]}
        """#
        let figures = try JSONDecoder().decode(AgroBenchmarks.self, from: Data(json.utf8))
        XCTAssertEqual(figures.supportRates.map(\.scheme), ["a", "b"], "an entry that does not read is left out")
        XCTAssertEqual(figures.rates(for: "peas").map(\.scheme), ["b"])
        XCTAssertTrue(figures.yields.isEmpty)
    }

    /// Every crop gets the area payments (owner, 2026-12-21, agri-saas #3724):
    /// wheat showed nothing, because it has no coupled scheme.
    func testEveryCropGetsTheAreaPaymentsFirst() throws {
        let json = #"""
        {"supportRates":[
          {"scheme":"protein","label":{"bg":"Протеинови"},"campaign":2024,"perDaEurCents":1302,"commodities":["peas"]},
          {"scheme":"opdu","kind":"area","label":{"bg":"Основно подпомагане на доходите (ОПДУ)"},"campaign":2025,"currency":"EUR","perDaEurCents":1023},
          {"scheme":"dp-opdu","kind":"area","label":{"bg":"Допълнително преразпределително подпомагане"},"campaign":2025,"currency":"EUR","perDaEurCents":1207}
        ]}
        """#
        let figures = try JSONDecoder().decode(AgroBenchmarks.self, from: Data(json.utf8))
        XCTAssertEqual(figures.rates(for: "wheat").map(\.scheme), ["opdu", "dp-opdu"])
        XCTAssertEqual(figures.rates(for: "peas").map(\.scheme), ["opdu", "dp-opdu", "protein"])
        XCTAssertTrue(figures.rates(for: nil).isEmpty)
        // An area payment is named for itself, never «Обвързана подкрепа».
        let opdu = try XCTUnwrap(figures.shownRates.first { $0.scheme == "opdu" })
        XCTAssertEqual(BenchmarkWords.rateLabel(opdu), "Основно подпомагане на доходите (ОПДУ) (2025)")
        let protein = try XCTUnwrap(figures.shownRates.first { $0.scheme == "protein" })
        XCTAssertEqual(BenchmarkWords.rateLabel(protein), "Обвързана подкрепа (2024)")
    }

    func testTheCalendarCropCarriesItsCommodity() throws {
        let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "agro-calendar-north", withExtension: "json"))
        let calendar = try JSONDecoder().decode(AgroCalendar.self, from: Data(contentsOf: url))
        let joined = Set(calendar.crops.compactMap(\.commodityCanonical))
        XCTAssertTrue(joined.isSuperset(of: ["wheat", "rapeseed", "sunflower"]), "\(joined)")
        // Every crop the calendar joins finds a national yield.
        let figures = try figures()
        for commodity in joined { XCTAssertNotNil(figures.yield(for: commodity), commodity) }
    }

    func testThePathAndThePlainWords() {
        XCTAssertEqual(AgroBenchmarksAPI.path, "/api/agro-benchmarks")
        let words = [BenchmarkWords.supportTitle, BenchmarkWords.supportIntro, BenchmarkWords.nationalTitle]
        for word in words {
            XCTAssertNil(word.range(of: "[ыэё]|ь(?!о)", options: .regularExpression), word)
        }
    }
}
