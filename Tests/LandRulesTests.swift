import XCTest
@testable import Agrent

/// «Какво важи» (agri-saas #3521): the route, the decode, and the wording —
/// unknown never reads as "does not apply", an assumed zone says so, over 12°
/// is a scheme, and the farmer's statement is theirs.
final class LandRulesTests: XCTestCase {

    private func rules(_ json: String) async throws -> LandRules {
        try await LandRulesAPI.decode(from: Data(json.utf8))
    }

    private func body(
        inZone: String = "yes", basis: String = "map",
        strip: String = #"{"applies":"yes","metres":10,"areaHa":0.16,"noSprayMetres":10,"setBy":["dzes4","nvz"],"assumedInZone":false,"pending":[],"lowConfidenceSlope":false}"#,
        tillage: String = "no", nRule: String = #""anti-erosion""#, nApplies: String = "yes",
        slope: String = #"{"status":"measured","medianDeg":4.6,"medianPct":8,"lowConfidence":false}"#,
        copernicus: String = #""© DLR … COPERNICUS""#,
        winter: String = "null"
    ) -> String {
        """
        {"parcelId":"p1","inZone":"\(inZone)","zoneBasis":"\(basis)","waterStrip":\(strip),
         "slopeTillage":{"applies":"\(tillage)","lowConfidenceSlope":false},
         "nitrogenSlope":{"applies":"\(nApplies)","rule":\(nRule)},
         "nitrogenCeiling":{"applies":"\(inZone)","kgPerDecare":17},"nitrogenWinterBan":\(winter),"rulesAsOf":"2026-05-26",
         "inputs":{"zone":{"status":"inside","zoneNames":[]},"slope":\(slope),"water":{"status":"measured","nearest":null}},
         "attribution":{"osm":false,"copernicus":\(copernicus)}}
        """
    }

    func testTheParcelIsAPathSegment() {
        let path = LandRulesAPI.path("par 1")
        XCTAssertTrue(path.hasSuffix("/agro/parcels/par%201/land-rules"), path)
        XCTAssertFalse(path.contains("?"), path)
    }

    func testTheStripTheSprayBanTheZoneAndTheCeiling() async throws {
        let card = LandRulesCard(try await rules(body()))
        let texts = card.lines.map(\.text)
        // The number is on the map now, not in this card.
        XCTAssertFalse(texts.contains { $0.hasPrefix("Наклон: ") }, "\(texts)")
        XCTAssertTrue(texts.contains("Ивица без торене до водата: 10 м (0,16 ха от парцела)."), "\(texts)")
        XCTAssertTrue(texts.contains("В тези 10 м и без препарати за растителна защита (ДЗЕС 4)."))
        XCTAssertTrue(texts.contains("Парцелът е в нитратно уязвима зона."))
        XCTAssertTrue(texts.contains("Наклон 3–6°: задължителни противоерозионни мерки."))
        XCTAssertTrue(texts.contains("До 17 кг азот на декар годишно."))
        // BgDate puts a non-breaking space before «г.», so match around it.
        XCTAssertTrue(card.footnotes.contains { $0.hasPrefix("По заповедите, действащи към 26 май 2026") && $0.hasSuffix("г.") }, "\(card.footnotes)")
        XCTAssertFalse(card.footnotes.contains { $0.hasSuffix("..") }, "\(card.footnotes)")
        XCTAssertTrue(card.footnotes.contains { $0.contains("Copernicus GLO-30") })
    }

    func testOverTwelveDegreesIsASchemeNotABan() async throws {
        let card = LandRulesCard(try await rules(body(nRule: #""specialist-scheme""#)))
        XCTAssertTrue(card.lines.contains { $0.text.hasPrefix("Наклон над 12°: торене само по схема") })
    }

    /// An unknown slope: the strip and ДЗЕС 5 wait on it, never "does not apply".
    func testUnknownIsNeverDoesNotApply() async throws {
        let strip = #"{"applies":"unknown","metres":null,"areaHa":null,"noSprayMetres":null,"setBy":[],"assumedInZone":false,"pending":["slope"],"lowConfidenceSlope":false}"#
        let slope = #"{"status":"unknown","medianDeg":null,"medianPct":null,"lowConfidence":false}"#
        let card = LandRulesCard(try await rules(body(strip: strip, tillage: "unknown", slope: slope, copernicus: "null")))
        let texts = card.lines.map(\.text)
        XCTAssertTrue(texts.contains("Ширината на ивицата до водата зависи от наклона, а той още не е изчислен."))
        XCTAssertTrue(texts.contains("Наклонът още не е изчислен."))
        XCTAssertFalse(texts.contains { $0.contains("не се прилага") || $0.contains("не се изисква") })
        XCTAssertFalse(card.footnotes.contains { $0.contains("Copernicus") })
    }

    func testAnAssumedZoneSaysSo() async throws {
        let strip = #"{"applies":"yes","metres":50,"areaHa":1.04,"noSprayMetres":50,"setBy":["dzes4","nvz"],"assumedInZone":true,"pending":[],"lowConfidenceSlope":false}"#
        let card = LandRulesCard(try await rules(body(inZone: "unknown", basis: "unknown", strip: strip, nRule: "null", nApplies: "unknown")))
        let texts = card.lines.map(\.text)
        XCTAssertTrue(texts.contains("Не знаем дали парцелът е в нитратно уязвима зона, затова приехме, че е."))
        XCTAssertTrue(texts.contains("Не знаем дали парцелът е в нитратно уязвима зона."))
        XCTAssertFalse(texts.contains { $0.contains("кг азот") })
    }

    func testTheFarmersStatementIsTheirs() async throws {
        let card = LandRulesCard(try await rules(body(inZone: "no", basis: "statement", nRule: "null", nApplies: "no")))
        XCTAssertTrue(card.lines.map(\.text).contains("По Ваши думи парцелът не е в нитратно уязвима зона."))
    }

    private func winter(half: String) -> String {
        #"{"applies":"yes","half":"# + half + #","south":{"from":"11-01","to":"02-20"},"north":{"from":"11-01","to":"02-25"},"exceptions":[{"id":"autumn-crops","from":"11-01","to":"02-05"},{"id":"bare-for-sowing","from":"11-01","to":"02-25"},{"id":"new-orchards","from":"11-15","to":"02-25"},{"id":"something-new","from":"01-01","to":"01-02"}]}"#
    }

    /// Flat ground: the liquid-manure width as a condition (agri-saas #3548).
    func testTheLiquidFractionIsACondition() async throws {
        let strip = #"{"applies":"yes","metres":5,"areaHa":0.04,"noSprayMetres":5,"setBy":["dzes4"],"assumedInZone":false,"pending":[],"lowConfidenceSlope":false,"liquidFraction":{"metres":10,"areaHa":0.16}}"#
        let card = LandRulesCard(try await rules(body(strip: strip)))
        XCTAssertTrue(card.lines.map(\.text).contains("Ако торите с течна фракция на оборски тор: 10 м (0,16 ха), и в тях без препарати за растителна защита."), "\(card.lines.map(\.text))")
    }

    /// The half's dates and the three exceptions (agri-saas #3547); an
    /// exception this build does not know is left out, not misworded.
    func testTheWinterBanForTheSouth() async throws {
        let card = LandRulesCard(try await rules(body(winter: winter(half: #""south""#))))
        let texts = card.lines.map(\.text)
        XCTAssertTrue(texts.contains("Без азотни торове от 1 ноември до 20 февруари (Южна България)."), "\(texts)")
        XCTAssertTrue(texts.contains("За есенници: от 1 ноември до 5 февруари."))
        XCTAssertTrue(texts.contains("За свободни площи, подготвени за засяване: от 1 ноември до 25 февруари."))
        XCTAssertTrue(texts.contains("При създаване на нови овощни насаждения: от 15 ноември до 25 февруари."))
        XCTAssertFalse(texts.contains { $0.contains("1 януари") })
    }

    func testAnUnknownHalfGivesBothDates() async throws {
        let card = LandRulesCard(try await rules(body(winter: winter(half: "null"))))
        XCTAssertTrue(card.lines.map(\.text).contains("Без азотни торове от 1 ноември до 20 февруари в Южна България и до 25 февруари в Северна."))
    }

    /// Outside a zone nothing about the winter ban is said, even if sent.
    func testNoWinterBanOutsideAZone() async throws {
        let card = LandRulesCard(try await rules(body(inZone: "no", nRule: "null", nApplies: "no", winter: winter(half: #""north""#))))
        XCTAssertFalse(card.lines.contains { $0.text.hasPrefix("Без азотни торове") })
    }

    func testAPendingElevationTileSaysTheSlopeIsComing() async throws {
        let strip = #"{"applies":"unknown","metres":null,"areaHa":null,"noSprayMetres":null,"setBy":[],"assumedInZone":false,"pending":["slope"],"lowConfidenceSlope":false}"#
        let slope = #"{"status":"unknown","unknownReason":"elevation-pending","medianDeg":null,"medianPct":null,"lowConfidence":false}"#
        let card = LandRulesCard(try await rules(body(strip: strip, tillage: "unknown", slope: slope, copernicus: "null")))
        let texts = card.lines.map(\.text)
        XCTAssertTrue(texts.contains("Релефът под този парцел още се зарежда — наклонът ще се появи до ден."), "\(texts)")
        XCTAssertFalse(texts.contains("Наклонът още не е изчислен."))
    }

    /// A value this build does not know still reads.
    func testUnknownValuesStillRead() async throws {
        let r = try await rules(body(basis: "satellite", nRule: #""new-rule""#))
        XCTAssertEqual(r.zoneBasis, .unknown)
        XCTAssertEqual(r.nitrogenSlope.rule, .other)
    }

    /// «Какво важи за парцела» lives in the slope sheet behind the map
    /// label's «i», not on the parcel's page (owner, 2026-12-19).
    func testTheRulesCardIsInTheSlopeSheetNotOnTheParcelPage() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        let read = { (path: String) in try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8) }
        XCTAssertFalse(try read("Agrent/Locations/ParcelHistoryView.swift").contains("LandRulesSection("))
        XCTAssertTrue(try read("Agrent/Locations/SlopeDetailsSheet.swift").contains("LandRulesSection(store: landRules)"))
        XCTAssertTrue(try read("Agrent/Locations/ParcelHistoryView.swift").contains("landRules: landRules"))
    }
}
