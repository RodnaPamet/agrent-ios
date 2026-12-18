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
        copernicus: String = #""© DLR … COPERNICUS""#
    ) -> String {
        """
        {"parcelId":"p1","inZone":"\(inZone)","zoneBasis":"\(basis)","waterStrip":\(strip),
         "slopeTillage":{"applies":"\(tillage)","lowConfidenceSlope":false},
         "nitrogenSlope":{"applies":"\(nApplies)","rule":\(nRule)},
         "nitrogenCeiling":{"applies":"\(inZone)","kgPerDecare":17},"rulesAsOf":"2026-05-26",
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
        XCTAssertTrue(texts.contains("Наклон: 8% (4,6°)."), "\(texts)")
        XCTAssertTrue(texts.contains("Ивица без торене до водата: 10 м (0,16 ха от парцела)."), "\(texts)")
        XCTAssertTrue(texts.contains("В тези 10 м и без препарати за растителна защита (ДЗЕС 4)."))
        XCTAssertTrue(texts.contains("Парцелът е в нитратно уязвима зона."))
        XCTAssertTrue(texts.contains("Наклон 3–6°: задължителни противоерозионни мерки."))
        XCTAssertTrue(texts.contains("До 17 кг азот на декар годишно."))
        XCTAssertTrue(card.footnotes.contains { $0.hasPrefix("По заповедите, действащи към 26 май 2026") }, "\(card.footnotes)")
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

    /// A value this build does not know still reads.
    func testUnknownValuesStillRead() async throws {
        let r = try await rules(body(basis: "satellite", nRule: #""new-rule""#))
        XCTAssertEqual(r.zoneBasis, .unknown)
        XCTAssertEqual(r.nitrogenSlope.rule, .other)
    }
}
