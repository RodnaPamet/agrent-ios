import XCTest
@testable import Agrent

/// «Полета по землища» (agrent-ios #807; owner 2026-12-20/21): the report as
/// the server sends it, read leniently; the words; and a failed change of year
/// that keeps the year on screen. Synthetic names and codes only.
@MainActor
final class FieldsByDistrictTests: XCTestCase {

    private static let json = """
    {"year":2026,"currentYear":2026,"years":[2026,2025],"areaIsToday":true,"truncated":false,
     "districts":[
       {"ekatte":"99871","name":"Синтетично (99871)","areaHa":15,"fields":[
         {"id":"p1","locationId":"l1","name":"99871.1.1","displayName":null,"areaHa":10,
          "locality":"СИНТЕТИЧНА МЕСТНОСТ","crops":["Пшеница","Фуражен грах"],"cropSource":"season"},
         {"id":"p2","locationId":"l1","name":"99871.2.1","displayName":"Долната","areaHa":5,
          "locality":null,"crops":[],"cropSource":null},
         {"id":7}
       ]},
       {"ekatte":null,"name":null,"areaHa":2,"fields":[]}
     ],
     "areasByYear":[{"year":2026,"areaHa":17,"crops":[{"crop":"Пшеница","areaHa":10}]}]}
    """

    func testTheReportReadsAndAnOddFieldCostsOnlyItself() throws {
        let report = try JSONDecoder().decode(FieldsByDistrict.self, from: Data(Self.json.utf8))
        XCTAssertEqual(report.years, [2026, 2025])
        XCTAssertEqual(report.districts.map(\.title), ["Синтетично (99871)", "Без землище"])
        XCTAssertEqual(report.districts[0].fields.map(\.id), ["p1", "p2"], "the unreadable field is dropped, not the screen")
        XCTAssertEqual(report.districts[0].fields[1].title, "Долната", "the field's own name first")
        XCTAssertEqual(report.areasByYear.first?.areaHa, 17)
    }

    func testTheWords() throws {
        let report = try JSONDecoder().decode(FieldsByDistrict.self, from: Data(Self.json.utf8))
        let fields = report.districts[0].fields
        XCTAssertEqual(FieldsByDistrictWords.crops(fields[0]), "Пшеница и Фуражен грах")
        XCTAssertEqual(FieldsByDistrictWords.crops(fields[1]), "няма запис")
        XCTAssertEqual(FieldsByDistrict.District(ekatte: "99872", name: nil, areaHa: 0, fields: []).title, "Землище 99872")
        XCTAssertEqual(FieldsByDistrictWords.harvest(2026), "Реколта 2026")
    }

    func testThePathAsksForAYearOnlyWhenOneIsChosen() {
        XCTAssertTrue(FieldsReportAPI.path(year: nil).hasSuffix("/reports/fields-by-district"))
        XCTAssertTrue(FieldsReportAPI.path(year: 2025).hasSuffix("/reports/fields-by-district?year=2025"))
    }

    func testAFailedChangeOfYearKeepsTheYearOnScreen() async throws {
        let report = try JSONDecoder().decode(FieldsByDistrict.self, from: Data(Self.json.utf8))
        let store = FieldsByDistrictStore(read: { year in
            if year == 2025 { throw URLError(.notConnectedToInternet) }
            return report
        })
        await store.load(year: nil)
        XCTAssertEqual(store.state.value?.year, 2026)
        await store.load(year: 2025)
        XCTAssertEqual(store.state.value?.year, 2026, "the shown year stays rather than an error page")

        let first = FieldsByDistrictStore(read: { _ in throw URLError(.notConnectedToInternet) })
        await first.load(year: nil)
        if case .failed = first.state {} else { XCTFail("nothing to keep: the screen says it failed") }
    }
}
