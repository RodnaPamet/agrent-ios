import XCTest
@testable import Agrent

/// The parcel's rules (agri-saas #3521): the route, the decode, and the lines
/// each section shows — split up, only what binds (owner, 2026-12-19).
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

    /// Each rule in its section: the strip by the water, the zone's slope
    /// rule, the ceiling; the zone's headline is its section's, not repeated.
    func testEachRuleGoesToItsSection() async throws {
        let parts = LandRuleLines(try await rules(body()))
        XCTAssertEqual(parts.water.map(\.text), ["Ивица без торене до водата: 10 м (0,16 ха от парцела).",
                                                "В тези 10 м и без препарати за растителна защита (ДЗЕС 4)."])
        XCTAssertNil(parts.tillage, "under 10%: nothing to say")
        XCTAssertEqual(parts.nitrateSlope?.text, "Наклон 3–6°: задължителни противоерозионни мерки.")
        XCTAssertEqual(parts.nitrate.map(\.text), ["До 17 кг азот на декар годишно."])
        XCTAssertFalse(parts.nitrate.contains { $0.text.contains("в нитратно уязвима зона") })
        // BgDate puts a non-breaking space before «г.», so match around it.
        XCTAssertTrue(parts.asOf?.hasPrefix("По заповедите, действащи към 26 май 2026") == true, "\(String(describing: parts.asOf))")
    }

    func testOverTenPercentIsTheTillageRule() async throws {
        let parts = LandRuleLines(try await rules(body(tillage: "yes")))
        XCTAssertEqual(parts.tillage?.text, "Над 10%: обработвайте напречно на склона, по хоризонталите или без обръщане на пласта (ДЗЕС 5).")
    }

    func testOverTwelveDegreesIsASchemeNotABan() async throws {
        let parts = LandRuleLines(try await rules(body(nRule: #""specialist-scheme""#)))
        XCTAssertTrue(parts.nitrateSlope?.text.hasPrefix("Наклон над 12°: торене само по схема") == true)
    }

    /// What does not bind is not said: no strip, an unknown one (its section
    /// says why), outside the zone.
    func testWhatDoesNotApplyIsLeftOut() async throws {
        let none = #"{"applies":"no","metres":null,"areaHa":null,"noSprayMetres":null,"setBy":[],"assumedInZone":false,"pending":[],"lowConfidenceSlope":false}"#
        let noStrip = LandRuleLines(try await rules(body(strip: none)))
        XCTAssertTrue(noStrip.water.isEmpty)
        let unknown = #"{"applies":"unknown","metres":null,"areaHa":null,"noSprayMetres":null,"setBy":[],"assumedInZone":false,"pending":["slope"],"lowConfidenceSlope":false}"#
        let pending = LandRuleLines(try await rules(body(strip: unknown, tillage: "unknown")))
        XCTAssertTrue(pending.water.isEmpty)
        XCTAssertNil(pending.tillage)
        let outside = LandRuleLines(try await rules(body(inZone: "no", nRule: "null", nApplies: "no", winter: winter(half: #""north""#))))
        XCTAssertTrue(outside.nitrate.isEmpty)
        XCTAssertNil(outside.nitrateSlope)
        XCTAssertNil(outside.asOf)
    }

    func testAnAssumedZoneSaysSoUnderTheStrip() async throws {
        let strip = #"{"applies":"yes","metres":50,"areaHa":1.04,"noSprayMetres":50,"setBy":["dzes4","nvz"],"assumedInZone":true,"pending":[],"lowConfidenceSlope":false}"#
        let parts = LandRuleLines(try await rules(body(inZone: "unknown", basis: "unknown", strip: strip, nRule: "null", nApplies: "unknown")))
        XCTAssertTrue(parts.water.map(\.text).contains("Не знаем дали парцелът е в нитратно уязвима зона, затова приехме, че е."))
        XCTAssertTrue(parts.nitrate.isEmpty)
    }

    private func winter(half: String) -> String {
        #"{"applies":"yes","half":"# + half + #","south":{"from":"11-01","to":"02-20"},"north":{"from":"11-01","to":"02-25"},"exceptions":[{"id":"autumn-crops","from":"11-01","to":"02-05"},{"id":"bare-for-sowing","from":"11-01","to":"02-25"},{"id":"new-orchards","from":"11-15","to":"02-25"},{"id":"something-new","from":"01-01","to":"01-02"}]}"#
    }

    /// Flat ground: the liquid-manure width as a condition (agri-saas #3548).
    func testTheLiquidFractionIsACondition() async throws {
        let strip = #"{"applies":"yes","metres":5,"areaHa":0.04,"noSprayMetres":5,"setBy":["dzes4"],"assumedInZone":false,"pending":[],"lowConfidenceSlope":false,"liquidFraction":{"metres":10,"areaHa":0.16}}"#
        let parts = LandRuleLines(try await rules(body(strip: strip)))
        XCTAssertTrue(parts.water.map(\.text).contains("Ако торите с течна фракция на оборски тор: 10 м (0,16 ха), и в тях без препарати за растителна защита."))
    }

    /// The half's dates, and only the exceptions that differ from them; one
    /// this build does not know is left out, not misworded.
    func testTheWinterBanForTheSouth() async throws {
        let texts = LandRuleLines(try await rules(body(winter: winter(half: #""south""#)))).nitrate.map(\.text)
        XCTAssertTrue(texts.contains("Без азотни торове от 1 ноември до 20 февруари (Южна България)."), "\(texts)")
        XCTAssertTrue(texts.contains("За есенници: от 1 ноември до 5 февруари."))
        XCTAssertTrue(texts.contains("За свободни площи, подготвени за засяване: от 1 ноември до 25 февруари."))
        XCTAssertTrue(texts.contains("При създаване на нови овощни насаждения: от 15 ноември до 25 февруари."))
        XCTAssertFalse(texts.contains { $0.contains("1 януари") })
    }

    /// In the north the bare-land exception has the ban's own dates: dropped.
    func testAnExceptionWithTheBansOwnDatesIsDropped() async throws {
        let texts = LandRuleLines(try await rules(body(winter: winter(half: #""north""#)))).nitrate.map(\.text)
        XCTAssertTrue(texts.contains("Без азотни торове от 1 ноември до 25 февруари (Северна България)."))
        XCTAssertFalse(texts.contains { $0.hasPrefix("За свободни площи") }, "\(texts)")
        XCTAssertTrue(texts.contains("За есенници: от 1 ноември до 5 февруари."))
    }

    func testAnUnknownHalfGivesBothDates() async throws {
        let texts = LandRuleLines(try await rules(body(winter: winter(half: "null")))).nitrate.map(\.text)
        XCTAssertTrue(texts.contains("Без азотни торове от 1 ноември до 20 февруари в Южна България и до 25 февруари в Северна."))
    }

    /// A value this build does not know still reads.
    func testUnknownValuesStillRead() async throws {
        let r = try await rules(body(basis: "satellite", nRule: #""new-rule""#))
        XCTAssertEqual(r.zoneBasis, .unknown)
        XCTAssertEqual(r.nitrogenSlope.rule, .other)
    }

    /// No card of its own any more: the lines are in the sections they
    /// belong to (owner, 2026-12-19).
    func testTheRulesLiveInTheirSections() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        let read = { (path: String) in try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8) }
        let history = try read("Agrent/Locations/ParcelHistoryView.swift")
        XCTAssertFalse(history.contains("Какво важи"))
        XCTAssertTrue(history.contains("NitrateZoneSection(store: nitrateZone, rules: landRules)"))
        XCTAssertTrue(history.contains("WaterStripsSection(store: waterStrips, rules: landRules)"))
        let sheet = try read("Agrent/Locations/SlopeDetailsSheet.swift")
        XCTAssertTrue(sheet.contains("rules?.tillage") && sheet.contains("rules?.nitrateSlope"))
        XCTAssertFalse(sheet.contains("LandRulesSection"))
    }

    // РД 09-792/2025 (agri-saas #3625): the grassed 5 m of a 50 m strip, and
    // the split nitrogen over 10% in a zone.
    func testTheGrassedFiveMetresAndTheSplitNitrogen() async throws {
        let strip = #"{"applies":"yes","metres":50,"areaHa":1.04,"noSprayMetres":50,"grassedMetres":5,"setBy":["dzes4"],"assumedInZone":false,"pending":[],"lowConfidenceSlope":false}"#
        var json = body(strip: strip)
        json = json.replacingOccurrences(of: #""nitrogenCeiling":"#, with: #""nitrogenSplit":{"applies":"yes","maxKgPerDecare":8,"preSowingShare":0.3333},"nitrogenCeiling":"#)
        let parts = LandRuleLines(try await rules(json))
        XCTAssertTrue(parts.water.map(\.text).contains("Затревени са първите 5 м; в останалите 45 м може да се оре и сее, но без торене и препарати."), "\(parts.water)")
        XCTAssertTrue(parts.nitrate.map(\.text).contains("Над 10% наклон: азот от минерален тор над 8 кг/дка се внася на два пъти. Преди сеитбата — до 1/3. Всеки път — до 8 кг/дка."), "\(parts.nitrate)")
    }

    /// A server from before: neither field, neither line, and still decodes.
    func testAnOlderServerStillReads() async throws {
        let parts = LandRuleLines(try await rules(body()))
        XCTAssertFalse(parts.water.contains { $0.text.hasPrefix("Затревени") })
        XCTAssertFalse(parts.nitrate.contains { $0.text.hasPrefix("Над 10% наклон") })
    }
}
