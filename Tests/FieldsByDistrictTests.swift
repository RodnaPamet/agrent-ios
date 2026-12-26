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

    /// A parcel on the землище's map opens the history it has from «Карта»: in
    /// its own block, named as the farmer names it (owner, 2026-12-26).
    func testAParcelOnTheMapOpensItsHistoryInItsBlock() throws {
        let parcel = try JSONDecoder().decode(
            Parcel.self, from: Data(#"{"id":"p2","name":"99871.2.1","displayName":"Долната"}"#.utf8))
        let field = TreatmentPlace.Field(parcel: parcel, blockID: "l1", blockName: "Синтетичен блок")
        guard case .parcelHistory(let id, let name, let recordIn, _) = DistrictFieldsMap.history(of: field) else {
            return XCTFail("not the history")
        }
        XCTAssertEqual(id, "p2")
        XCTAssertEqual(name, "Долната")
        XCTAssertEqual(recordIn, ParcelInBlock(locationID: "l1", parcel: parcel))
    }

    /// A row of the list opens it too: the report names the field and its block,
    /// and the block's parcels give the outline.
    func testARowOfTheListOpensTheHistoryInItsBlock() throws {
        let report = try JSONDecoder().decode(FieldsByDistrict.self, from: Data(Self.json.utf8))
        guard case .parcelInBlockID(let id, let name, let blockID)
                = FieldsByDistrictView.history(of: report.districts[0].fields[1]) else { return XCTFail("not the history") }
        XCTAssertEqual([id, name, blockID], ["p2", "Долната", "l1"])

        let block = try JSONDecoder().decode(ParcelsResponse.self, from: Data(
            #"{"locationId":"l1","parcels":[{"id":"p1","name":"99871.1.1"},{"id":"p2","name":"99871.2.1"}]}"#.utf8))
        XCTAssertEqual(ParcelInBlockLinkView.place("p2", in: block, blockID: "l1"),
                       ParcelInBlock(locationID: "l1", parcel: block.parcels[1]))
        XCTAssertNil(ParcelInBlockLinkView.place("gone", in: block, blockID: "l1"), "its history still opens")
    }

    /// The row and the shape are both a way in, and the treated parcels' map,
    /// which is the same screen, still only shows.
    func testBothTheRowAndTheShapeOpenIt() throws {
        let app = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Agrent")
        func code(_ path: String) throws -> String {
            SignOutHygieneTests.code(try String(contentsOf: app.appendingPathComponent(path), encoding: .utf8))
        }
        let map = try code("Journal/TreatmentMapView.swift")
        XCTAssertTrue(map.contains("onToggle: tapped(fields)"), "the shape")
        XCTAssertTrue(map.contains("onOpen(field)\n            } else if let region"), "the row")
        XCTAssertTrue(try code("Locations/FieldsByDistrictView.swift").contains("pushRoute(Self.history(of: $0))"))
        XCTAssertFalse(try code("Journal/Treatment/TreatmentEntryFlow.swift").contains("onOpen"))
    }
}
