import XCTest
@testable import Agrent

/// ЕПОРД in «Земеделски дневник» (owner, 2026-12-19): БАБХ's portal, over
/// https, opened in Safari's view — which takes nothing else.
final class EpordTests: XCTestCase {
    func testThePortalIsBabhsOwnOverHttps() {
        XCTAssertEqual(Epord.url.absoluteString, "https://epord.bfsa.bg/")
        XCTAssertTrue(InAppBrowser.opens(Epord.url))
    }

    func testItSaysWhenAndWhoIsTold() {
        XCTAssertEqual(Epord.title, "Пчелари (ЕПОРД)")
        XCTAssertTrue(Epord.hint.contains("3 км"))
        XCTAssertTrue(Epord.hint.contains("пръскане"))
    }

    /// МЗХ can answer for one field and not for another (agri-saas #4021):
    /// one box then looks like the whole notice, and must not be kept.
    func testAnIncompletePreviewCannotBeSaved() async throws {
        func preview(unavailable: Bool, extra: String = "") async throws -> EpordAPI.Preview {
            let json = #"""
            {"window":{"state":"open","opensAt":"2026-10-04T07:00:00.000Z","closesAt":"2026-10-07T04:00:00.000Z"},
             "timeProblem":null,
             "blocks":[{"blockId":"00000-11","areaDka":42.0,"crops":[],"parcels":[{"id":"p1","name":"SYNTH-1"}],"submittedAt":null}],
             "unplaced":[],\#(extra)"blocksUnavailable":\#(unavailable),"products":[]}
            """#
            return try await APIClient.shared.decode(Data(json.utf8), as: EpordAPI.Preview.self)
        }
        let whole = try await preview(unavailable: false)
        XCTAssertTrue(whole.canSave, "positive control")
        XCTAssertNil(whole.outsideBlocks, "a server from before the field")
        let part = try await preview(unavailable: true)
        XCTAssertFalse(part.canSave)
        let outside = try await preview(unavailable: false, extra: #""outsideBlocks":[{"id":"p2","name":"SYNTH-2"}],"#)
        XCTAssertEqual(outside.outsideBlocks?.map(\.name), ["SYNTH-2"])
        XCTAssertTrue(outside.canSave)
        // The hours for insecticides (agri-saas #4120): said, and nothing blocked.
        XCTAssertNil(whole.insecticideHours, "a server from before the field")
        let noon = try await preview(unavailable: false, extra: #""insecticideHours":{"sunset":"16:52"},"#)
        XCTAssertTrue(noon.canSave)
        let said = EpordWords.insecticides(try XCTUnwrap(noon.insecticideHours))
        XCTAssertTrue(said.contains("между 10:00 и залез (16:52)"), said)
        XCTAssertTrue(UserMessage.isBulgarianSentence(said), said)
        let bare = try await preview(unavailable: false, extra: #""insecticideHours":{"sunset":"17:22","unverified":true},"#)
        XCTAssertTrue(bare.canSave)
        let unknown = EpordWords.insecticides(try XCTUnwrap(bare.insecticideHours))
        XCTAssertTrue(unknown.contains("не е проверен; в страната той е най-късно в 17:22."), unknown)
        XCTAssertFalse(unknown.contains("залез ("), "the country's latest is not the field's")
        let evening = try await preview(unavailable: false, extra: #""insecticideHours":null,"#)
        XCTAssertNil(evening.insecticideHours)
    }

    /// The note about a crop in flower (agri-saas #4110) is for the crops bees
    /// go to, each named once, and for no other.
    func testTheFloweringNoteIsForCropsBeesGoTo() {
        for crop in ["Рапица", "Слънчоглед", "sunflower", "Череши", "Люцерна", "Кориандър", "Бадеми", "Дюли"] {
            XCTAssertEqual(BeeCrops.visited(among: [crop]), [crop])
        }
        XCTAssertEqual(BeeCrops.visited(among: ["Пшеница", "Wheat", "Царевица", "Орехи", "Градина", "Нещо друго", ""]), [])
        XCTAssertEqual(BeeCrops.visited(among: ["Рапица", "Пшеница", "Рапица", "Соя"]), ["Рапица", "Соя"])
        XCTAssertTrue(EpordWords.flowering(["Рапица", "Соя"]).hasPrefix("Ако цъфти в този ден (Рапица, Соя), пръскането е забранено"))
    }
}
