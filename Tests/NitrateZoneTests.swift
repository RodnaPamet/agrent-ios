import XCTest
@testable import Agrent

/// A parcel's nitrate-zone answer (agri-saas #3525): the route, the body the
/// statement sends, the decode, and what the card says for each answer.
final class NitrateZoneTests: XCTestCase {

    private func coverage(_ json: String) async throws -> NitrateZoneCoverage {
        try await NitrateZoneAPI.decode(from: Data(json.utf8))
    }

    private func body(
        status: String, reason: String = "null", near: Bool = false, share: String = "1",
        ha: String = "3.7", zones: String = #"["Северна Зона"]"#, declaration: String = "null", expired: Bool = false,
        inside: String = "null"
    ) -> String {
        """
        {"parcelId":"p1","status":"\(status)","unknownReason":\(reason),"nearBoundary":\(near),
         "outlineRepaired":false,"parcelAreaHa":3.7,"insideAreaHa":\(ha),"insideShare":\(share),
         "zoneNames":\(zones),"insideGeometry":\(inside),
         "designation":{"orderRef":"РД-900/21.10.2024","sourceUrl":"https://example.test","validFrom":"2024-10-21T00:00:00.000Z",
                        "validUntil":"2028-10-21T00:00:00.000Z","expired":\(expired)},
         "declaration":\(declaration)}
        """
    }

    func testTheParcelIsAPathSegment() {
        let path = NitrateZoneAPI.path("par 1")
        XCTAssertTrue(path.hasSuffix("/agro/parcels/par%201/nitrate-zone"), path)
        XCTAssertTrue(path.hasPrefix(FarmPath.root), path)
        XCTAssertFalse(path.contains("?"), path)
    }

    /// The server requires the key, null included; the synthesised encoder
    /// would drop it and the withdrawal would be refused.
    func testWithdrawingSendsAnExplicitNull() throws {
        let cleared = String(decoding: try JSONEncoder().encode(NitrateZoneAPI.DeclareBody(inZone: nil)), as: UTF8.self)
        XCTAssertEqual(cleared, #"{"inZone":null}"#)
        let said = String(decoding: try JSONEncoder().encode(NitrateZoneAPI.DeclareBody(inZone: true)), as: UTF8.self)
        XCTAssertEqual(said, #"{"inZone":true}"#)
    }

    func testInsideSaysSoAndCitesTheOrder() async throws {
        let card = NitrateZoneCard(try await coverage(body(status: "inside")))
        XCTAssertEqual(card.headline, "Парцелът е в нитратно уязвима зона.")
        XCTAssertTrue(card.inZone)
        XCTAssertFalse(card.offersStatement)
        XCTAssertTrue(card.explains.contains("Зона: Северна Зона"))
        XCTAssertTrue(card.explains.contains { $0.contains("РД-900/21.10.2024") }, "\(card.explains)")
        // Nothing of it stands under the title: the zone's rules are there.
        XCTAssertEqual(card.notes, [])
        XCTAssertTrue(card.impliedByRules)
        XCTAssertEqual(card.spoken(headline: true), "Парцелът е в нитратно уязвима зона.")
    }

    /// Outside is not a pass: plain words and the ДЗЕС reminder.
    func testOutsideIsNotAPass() async throws {
        let card = NitrateZoneCard(try await coverage(body(status: "outside", share: "0", zones: "[]")))
        XCTAssertEqual(card.headline, "Парцелът е извън нитратно уязвимите зони.")
        XCTAssertTrue(card.explains.contains("Правилата на ДЗЕС важат и извън зоните."))
        XCTAssertFalse(card.inZone)
        XCTAssertFalse(card.impliedByRules, "«outside» is an answer and stays in sight")
    }

    /// The share as a whole percent and the area with a decimal COMMA.
    func testPartialGivesTheShareAndTheArea() async throws {
        let card = NitrateZoneCard(try await coverage(body(status: "partial", share: "0.4", ha: "1.48")))
        XCTAssertEqual(card.headline, "40% от парцела е в нитратно уязвима зона (1,48 ха).")
        XCTAssertTrue(card.inZone)
    }

    func testASliverSaysTheParcelTouchesTheZone() async throws {
        let card = NitrateZoneCard(try await coverage(body(status: "outside", near: true, share: "0.001")))
        XCTAssertTrue(card.notes.contains { $0.hasPrefix("Парцелът граничи със зоната.") })
    }

    /// Unknown says why, is never outside, and offers the statement.
    func testUnknownSaysWhyAndOffersTheStatement() async throws {
        let card = NitrateZoneCard(try await coverage(body(status: "unknown", reason: #""no-outline""#, share: "null", ha: "null", zones: "[]")))
        XCTAssertEqual(card.headline, "Не знаем. Парцелът няма очертание.")
        XCTAssertTrue(card.offersStatement)
        XCTAssertNil(card.statement)
        XCTAssertNil(card.declared)
    }

    func testTheFarmersStatementIsShownAsTheirsOnlyUnderUnknown() async throws {
        let said = #"{"inZone":true,"declaredAt":"2026-12-17T00:00:00.000Z"}"#
        let unknown = NitrateZoneCard(try await coverage(body(status: "unknown", reason: #""no-zone-data""#, share: "null", declaration: said)))
        XCTAssertEqual(unknown.headline, "Не знаем. Картата на зоните още не е заредена.")
        XCTAssertEqual(unknown.statement, "По Ваши думи парцелът е в зона.")
        XCTAssertEqual(unknown.declared, true)
        let mapped = NitrateZoneCard(try await coverage(body(status: "outside", share: "0", declaration: said)))
        XCTAssertNil(mapped.statement)
        XCTAssertFalse(mapped.offersStatement)
    }

    func testAnExpiredDesignationIsCalledOut() async throws {
        let card = NitrateZoneCard(try await coverage(body(status: "inside", expired: true)))
        // Something to do, so in sight and not behind «ⓘ».
        XCTAssertTrue(card.notes.contains { $0.contains("Проверете дали има нова заповед.") }, "\(card.notes)")
        XCTAssertTrue(card.notes.contains { $0.contains("2028") && $0.contains("г. Проверете") && !$0.contains("г..") }, "\(card.notes)")
    }

    /// The year's «г.» ends the sentence: the phone once showed «2028 г..».
    func testTheValidityDateEndsTheSentenceOnce() async throws {
        let card = NitrateZoneCard(try await coverage(body(status: "inside")))
        XCTAssertTrue(card.explains.contains { $0.contains("валидна до 21 октомври 2028") && $0.hasSuffix("г.") }, "\(card.explains)")
        XCTAssertFalse(card.explains.contains { $0.contains("г..") }, "\(card.explains)")
    }

    private let square = #"{"type":"Polygon","coordinates":[[[25,42],[25.001,42],[25.001,42.001],[25,42.001],[25,42]]]}"#

    /// A partial parcel's inside part is drawn; a Polygon is wrapped as a
    /// MultiPolygon of one so the map's geometry reads it.
    func testAPartialParcelDrawsItsInsidePart() async throws {
        let c = try await coverage(body(status: "partial", share: "0.4", inside: square))
        let overlay = try XCTUnwrap(c.overlay)
        XCTAssertTrue(overlay.isMultiPolygon)
        XCTAssertEqual(overlay.coordinates.count, 1)
        XCTAssertEqual(overlay.mapPolygons.count, 1)
    }

    /// A sliver at the line is drawn too, so the farmer sees why.
    func testASliverIsDrawn() async throws {
        let c = try await coverage(body(status: "outside", near: true, share: "0.001", inside: square))
        XCTAssertNotNil(c.overlay)
    }

    /// Wholly inside is drawn too, so every zone parcel looks the same.
    func testAWhollyInsideParcelIsDrawn() async throws {
        let c = try await coverage(body(status: "inside", inside: square))
        XCTAssertNotNil(c.overlay)
        // An older server sends no shape for `inside`: nothing to draw.
        let old = try await coverage(body(status: "inside"))
        XCTAssertNil(old.overlay)
    }

    func testOutsideDrawsNothing() async throws {
        let c = try await coverage(body(status: "outside", share: "0", inside: square))
        XCTAssertNil(c.overlay)
    }

    /// A shape this build cannot read draws nothing and costs the answer nothing.
    func testAnUnreadableShapeStillReads() async throws {
        let c = try await coverage(body(status: "partial", share: "0.4", inside: #"{"type":"LineString","coordinates":[[25,42],[26,43]]}"#))
        XCTAssertEqual(c.status, .partial)
        XCTAssertNil(c.overlay)
    }

    /// A value this build does not know still reads, as unknown.
    func testAnUnknownStatusOrReasonStillReads() async throws {
        let c = try await coverage(body(status: "somewhere-new", reason: #""brand-new""#, share: "null"))
        XCTAssertEqual(c.status, .unknown)
        XCTAssertEqual(c.unknownReason, .other)
        XCTAssertEqual(NitrateZoneCard(c).headline, "Не знаем. Парцелът няма очертание.")
    }
}
