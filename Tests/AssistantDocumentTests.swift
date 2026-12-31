import XCTest
@testable import Agrent

/// A ДНЕВНИК offered by the assistant (#661, agri-saas#3158): the three
/// kinds read, anything else is no button and costs nothing else, and each
/// target reaches its own route.
@MainActor
final class AssistantDocumentTests: XCTestCase {

    private func answer(_ json: String) throws -> AssistantEvent {
        try JSONDecoder().decode(AssistantEvent.self, from: Data(json.utf8))
    }

    private func document(of event: AssistantEvent) -> AssistantDocument? {
        if case .answer(_, _, _, _, let documents, _, _, _, _) = event { return documents.first }
        return nil
    }

    func testTheThreeKindsRead() throws {
        let campaign = try answer(#"""
        {"type":"answer","text":"Ето дневника.","document":{"kind":"farm-campaign","label":"Дневник на стопанството 2025–2026","campaign":"2025-2026"}}
        """#)
        XCTAssertEqual(document(of: campaign),
                       AssistantDocument(label: "Дневник на стопанството 2025–2026",
                                         target: .campaign(FarmRecordAPI.Campaign(startYear: 2025))))

        let block = try answer(#"""
        {"type":"answer","text":"Ето.","document":{"kind":"block-register","label":"ДНЕВНИК за блок «Север», 01.03.2026 – 30.06.2026","locationId":"loc_1","from":"2026-03-01","to":"2026-06-30"}}
        """#)
        XCTAssertEqual(document(of: block)?.target, .block(locationID: "loc_1", from: "2026-03-01", to: "2026-06-30"))

        let treatment = try answer(#"""
        {"type":"answer","text":"Ето.","document":{"kind":"treatment","label":"ДНЕВНИК за третирането от 12.04.2026","treatmentGroupId":"tg_1"}}
        """#)
        XCTAssertEqual(document(of: treatment)?.target, .treatment(handle: "tg_1"))
    }

    func testAnOfferThePhoneCannotUseIsNoButtonButTheAnswerStays() throws {
        for broken in [
            #"{"kind":"everything","label":"Всичко"}"#,
            #"{"kind":"farm-campaign","label":"Х","campaign":"2025-2027"}"#,
            #"{"kind":"farm-campaign","label":"  ","campaign":"2025-2026"}"#,
            #"{"kind":"block-register","label":"Х","locationId":"loc_1","from":"вчера","to":"2026-06-30"}"#,
            #"{"kind":"treatment","label":"Х","treatmentGroupId":""}"#,
        ] {
            let event = try answer(#"{"type":"answer","text":"Да.","document":"# + broken + "}")
            guard case .answer(let text, _, _, _, let document, _, _, _, _) = event else { return XCTFail(broken) }
            XCTAssertEqual(text, "Да.", broken)
            XCTAssertTrue(document.isEmpty, broken)
        }
        // No document at all is none, as before.
        XCTAssertNil(document(of: try answer(#"{"type":"answer","text":"Да."}"#)))
    }

    func testTheOfferSurvivesToTheAnsweredTurn() async throws {
        let offer = AssistantDocument(label: "Дневник на стопанството 2026–2027",
                                      target: .campaign(FarmRecordAPI.Campaign(startYear: 2026)))
        let store = AssistantStore { _ in
            AsyncThrowingStream { c in
                c.yield(.answer(text: "Ето.", links: [], proposal: nil, documents: [offer]))
                c.yield(.done(truncatedAny: false))
                c.finish()
            }
        }
        store.draft = "Дай ми дневника"
        store.send(context: .surface(.tasks))
        await store.settled()
        guard case .answered(_, _, _, _, _, let kept) = store.turns[0].phase else { return XCTFail("not answered") }
        XCTAssertEqual(kept, [offer])
    }

    func testTheBlockRegisterGoesToItsOwnRouteWithTheBlockInThePath() {
        XCTAssertTrue(AssistantDocumentAPI.blockRegisterPath("loc_1").hasSuffix("/locations/loc_1/farm-record"))
        XCTAssertFalse(AssistantDocumentAPI.blockRegisterPath("loc_1").contains("?"))
    }

    func testAnEmptyPeriodSaysSoInTheDiarysWords() {
        let empty = APIClient.APIError.http(status: 404, code: FarmRecordAPI.emptyPeriodCode, message: nil)
        let campaign = AssistantDocument(label: "Х", target: .campaign(FarmRecordAPI.Campaign(startYear: 2026)))
        let block = AssistantDocument(label: "Х", target: .block(locationID: "l", from: "2026-01-01", to: "2026-02-01"))
        XCTAssertEqual(AssistantDocumentAPI.failure(empty, for: campaign), FarmRecordAPI.emptyCampaignText)
        XCTAssertEqual(AssistantDocumentAPI.failure(empty, for: block), FarmRecordAPI.emptyPeriodText)
    }

    /// Any file, and several under one answer (agri-saas #3900): one this
    /// build does not know, or whose path leaves the farm, is left out.
    func testEveryFileOfTheAnswerIsRead() throws {
        let event = try answer(#"""
        {"type":"answer","text":"Готови са.","document":{"kind":"farm-campaign","label":"Дневник 2026–2027","campaign":"2026-2027"},
         "documents":[
          {"kind":"farm-campaign","label":"Дневник 2025–2026","campaign":"2025-2026"},
          {"kind":"farm-campaign","label":"Дневник 2026–2027","campaign":"2026-2027"},
          {"kind":"file","label":"Файлове за СЕУ","method":"GET","path":"/agro/exports/seu","fileType":"zip"},
          {"kind":"file","label":"Годината","method":"POST","path":"/reports/year-on-farm","fileType":"pdf"},
          {"kind":"file","label":"Чужд","method":"GET","path":"//example.com/x","fileType":"pdf"},
          {"kind":"file","label":"Нагоре","method":"GET","path":"/../other/documents","fileType":"pdf"},
          {"kind":"hologram","label":"Ново"}]}
        """#)
        guard case .answer(_, _, _, _, let documents, _, _, _, _) = event else { return XCTFail("no answer") }
        XCTAssertEqual(documents.map(\.label), ["Дневник 2025–2026", "Дневник 2026–2027", "Файлове за СЕУ", "Годината"])
        XCTAssertEqual(documents[2].target, .file(path: "/agro/exports/seu", posts: false, type: "zip"))
        XCTAssertEqual(documents[3].target, .file(path: "/reports/year-on-farm", posts: true, type: "pdf"))
    }

    /// A document kept in «Документи» is no export; the packs are.
    func testOnlyAnExportAsksForTheExportRight() {
        func file(_ path: String) -> AssistantDocument { .init(label: "Х", target: .file(path: path, posts: false, type: "other")) }
        XCTAssertFalse(file("/documents/d1/content").isExport)
        XCTAssertTrue(file("/agro/exports/seu").isExport)
        XCTAssertTrue(AssistantDocument(label: "Х", target: .treatment(handle: "t")).isExport)
    }

    func testAFileWithNoNameIsNamedAfterItsButton() {
        XCTAssertEqual(AssistantDocumentAPI.fallbackName("Файлове за СЕУ: блок „Север“", "zip"), "Файлове за СЕУ- блок „Север“.zip")
        XCTAssertEqual(AssistantDocumentAPI.fallbackName("Договор.pdf", "pdf"), "Договор.pdf")
    }
}
