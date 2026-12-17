import XCTest
@testable import Agrent

/// A parcel's water and no-fertiliser strips (agri-saas #3521): the route,
/// the decode, and what the card says — never a width, never "no water"
/// without saying what was checked.
final class WaterStripsTests: XCTestCase {

    private func strips(_ json: String) async throws -> WaterStrips {
        try await WaterStripsAPI.decode(from: Data(json.utf8))
    }

    private func body(
        status: String = "measured", reason: String = "null", nearest: String = "[]",
        strips: String = #"[{"metres":5,"areaHa":0.0444},{"metres":10,"areaHa":0.1554},{"metres":50,"areaHa":1.0434}]"#,
        cadastre: String = "checked", osm: String = "checked", attribution: Bool = false
    ) -> String {
        """
        {"parcelId":"p1","status":"\(status)","unknownReason":\(reason),"outlineRepaired":false,"parcelAreaHa":3.7,
         "nearest":\(nearest),"strips":\(strips),"widthPending":"slope",
         "sources":{"cadastre":"\(cadastre)","osm":"\(osm)","osmDataAsOf":null},"osmAttribution":\(attribution)}
        """
    }

    private let river = #"[{"source":"kkkr","kind":"river","name":null,"distanceM":3.2},{"source":"osm","kind":"stream","name":"Черна","distanceM":12.6}]"#

    func testTheParcelIsAPathSegment() {
        let path = WaterStripsAPI.path("par 1")
        XCTAssertTrue(path.hasSuffix("/agro/parcels/par%201/water-strips"), path)
        XCTAssertFalse(path.contains("?"), path)
    }

    func testNearestWaterAndTheThreeWidths() async throws {
        let card = WaterStripsCard(try await strips(body(nearest: river, attribution: true)))
        XCTAssertEqual(card.headline, "Най-близо: река, по кадастъра, на 3 м.")
        XCTAssertEqual(card.lines.first, "Също: поток «Черна», по OpenStreetMap, на 13 м.")
        XCTAssertTrue(card.lines.contains("Площ до 5 м от водата: 0,04 ха."), "\(card.lines)")
        XCTAssertTrue(card.lines.contains("Площ до 50 м от водата: 1,04 ха."), "\(card.lines)")
        XCTAssertEqual(card.attribution, "Данни: © OpenStreetMap contributors")
    }

    /// The width depends on the slope, which is not measured yet: the card says
    /// so and never names one.
    func testNoWidthIsNamedAsTheOneThatApplies() async throws {
        let card = WaterStripsCard(try await strips(body(nearest: river)))
        XCTAssertTrue(card.lines.contains { $0.contains("зависи от наклона") })
        XCTAssertFalse(card.lines.contains { $0.contains("важи") && $0.contains("м ивица") })
    }

    func testWaterCrossingTheParcel() async throws {
        let crossing = #"[{"source":"osm","kind":"irrigation-canal","name":null,"distanceM":0}]"#
        let card = WaterStripsCard(try await strips(body(nearest: crossing)))
        XCTAssertEqual(card.headline, "Най-близо: напоителен канал, по OpenStreetMap, пресича или допира парцела.")
    }

    /// "No water" only ever beside what was checked.
    func testNoWaterSaysWhatWasNotChecked() async throws {
        let card = WaterStripsCard(try await strips(body(cadastre: "not-indexed", osm: "not-loaded")))
        XCTAssertEqual(card.headline, "Няма водни обекти до 50 м от парцела.")
        XCTAssertEqual(card.caveats, ["Кадастърът за района на парцела още не е проверен.", "Данните от OpenStreetMap още не са заредени."])
        XCTAssertNil(card.attribution)
    }

    func testNoOutlineIsUnknown() async throws {
        let card = WaterStripsCard(try await strips(body(status: "unknown", reason: #""no-outline""#, strips: "[]")))
        XCTAssertEqual(card.headline, "Не знаем. Парцелът няма очертание.")
        XCTAssertTrue(card.caveats.isEmpty)
    }

    /// A kind or source this build does not know still reads.
    func testAnUnknownKindStillReads() async throws {
        let odd = #"[{"source":"somewhere","kind":"fjord","name":null,"distanceM":7}]"#
        let card = WaterStripsCard(try await strips(body(nearest: odd)))
        XCTAssertEqual(card.headline, "Най-близо: воден обект, по кадастъра, на 7 м.")
    }
}
