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
        ha: String = "3.7", zones: String = #"["Северна Зона"]"#, declaration: String = "null", expired: Bool = false
    ) -> String {
        """
        {"parcelId":"p1","status":"\(status)","unknownReason":\(reason),"nearBoundary":\(near),
         "outlineRepaired":false,"parcelAreaHa":3.7,"insideAreaHa":\(ha),"insideShare":\(share),
         "zoneNames":\(zones),"insideGeometry":null,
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
        XCTAssertTrue(card.source.contains("Зона: Северна Зона"))
        XCTAssertTrue(card.source.contains { $0.contains("РД-900/21.10.2024") }, "\(card.source)")
    }

    /// Outside is not a pass: plain words and the ДЗЕС reminder.
    func testOutsideIsNotAPass() async throws {
        let card = NitrateZoneCard(try await coverage(body(status: "outside", share: "0", zones: "[]")))
        XCTAssertEqual(card.headline, "Парцелът е извън нитратно уязвимите зони.")
        XCTAssertTrue(card.notes.contains("Правилата на ДЗЕС важат и извън зоните."))
        XCTAssertFalse(card.inZone)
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
        XCTAssertTrue(card.source.contains { $0.contains("Проверете дали има нова заповед.") }, "\(card.source)")
    }

    /// A value this build does not know still reads, as unknown.
    func testAnUnknownStatusOrReasonStillReads() async throws {
        let c = try await coverage(body(status: "somewhere-new", reason: #""brand-new""#, share: "null"))
        XCTAssertEqual(c.status, .unknown)
        XCTAssertEqual(c.unknownReason, .other)
        XCTAssertEqual(NitrateZoneCard(c).headline, "Не знаем. Парцелът няма очертание.")
    }
}
