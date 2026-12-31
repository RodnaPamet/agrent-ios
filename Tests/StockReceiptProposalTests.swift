import XCTest
@testable import Agrent

/// «Можеш ли да добавиш в наличности 100 кг белите» (#905): the assistant
/// prepares the delivery, the form opens over the conversation, and the
/// person saves it. Nothing here posts.
@MainActor
final class StockReceiptProposalTests: XCTestCase {

    private func proposal(_ json: String) throws -> AssistantProposal {
        try JSONDecoder().decode(AssistantProposal.self, from: Data(json.utf8))
    }

    /// The missing behaviour, as the farmer met it: a prepared delivery was
    /// decoded to nothing, so there was nothing to open.
    func testAPreparedDeliveryIsUnderstood() throws {
        let prepared = try proposal(#"""
        {"kind":"stock_receipt","draft":{"productName":"белите","quantity":100,"unitLabel":"kg"}}
        """#)
        XCTAssertNotNil(prepared.draft, "the delivery the assistant prepared cannot be opened")
    }

    /// The step while it is being prepared, for both kinds that had none.
    func testPreparingARecordIsSaid() {
        XCTAssertEqual(AssistantText.reading("propose_stock_receipt"), "Подготвям записа…")
        XCTAssertEqual(AssistantText.reading("propose_cost_entry"), "Подготвям записа…")
        XCTAssertEqual(AssistantText.reading("propose_rent_form"), "Подготвям записа…", "a form this build has no name for")
        XCTAssertEqual(AssistantText.reading("list_stock"), "Гледам какво има в склада…")
        XCTAssertEqual(AssistantText.reading("propose_treatment"), "Подготвям записа…", "positive control")
    }

    /// The assistant prepares records now, and the person saves them.
    func testTheIntroSaysWhoSaves() {
        XCTAssertFalse(AssistantText.intro.contains("не променя нищо"))
        XCTAssertTrue(AssistantText.intro.contains("склад"))
    }

    /// The warehouse has a screen.
    func testTheWarehouseIsAScreen() {
        XCTAssertNotNil(AppSurface(rawValue: "/inventory"))
    }

    /// The server's refusals of a delivery, each in Bulgarian.
    func testEveryDeliveryRefusalIsReadInBulgarian() {
        for code in ["DELIVERY_UNIT_NOT_CONVERTIBLE", "DELIVERY_QUANTITY_OUT_OF_RANGE",
                     "DELIVERY_COST_OUT_OF_RANGE", "PURCHASE_NEEDS_PRICE", "LOT_CODE_ALREADY_EXISTS",
                     "LOT_NOT_FOUND", "IDEMPOTENCY_KEY_REUSED"] {
            let said = UserMessage.bulgarian[code]
            XCTAssertNotNil(said, code)
            XCTAssertTrue(said.map(UserMessage.isBulgarianSentence) ?? false, code)
        }
    }

    /// The server's names for its own pages' forms (#910).
    private static let webForms = PreparedWebForm.Form.allCases.map { "page_form.\($0.rawValue)" }.joined(separator: ", ")

    private static let promised = "several, files, replies, treatment, activity, cost, stock_receipt, task, field_note, weeds, "
        + "crop_season, task_close, task_comment, listing, insurance, offer_request, message, message.listing, message.thread, "
        + "message.conversation, message.channel, change.task, change.expense, change.product, change.listing, "
        + "change.stock_count, change.diary_record, page_form, " + webForms

    // MARK: - What the phone promises and what it reads

    /// ONE list: what the question tells the server this phone opens, and
    /// what the decoder draws. A kind in one and not the other is a button
    /// nobody sees, or a proposal nobody is sent.
    func testTheHeaderSaysExactlyWhatTheDecoderOpens() throws {
        let header = try XCTUnwrap(AssistantProposal.requestHeader["X-Agrent-Proposals"])
        XCTAssertEqual(header, Self.promised)
        // `several` is no kind: it promises every form of an answer is shown.
        // `files` promises every download is: `AssistantDocumentTests`; `replies`
        // the answers to tap: `GrowthStageTests`.
        // `change.…` names a record, not a kind: `PreparedChangeTests`. A web
        // form without its page is no form: `FarmWebTests`. Nor is a message
        // without its text or its reader: `PreparedMarketTests`, nor a comment
        // without its text: `OneTapTests`.
        for kind in header.components(separatedBy: ", ") where !["several", "files", "replies"].contains(kind) && !["page_form", "message", "task_comment"].contains(kind) && !kind.contains(".") {
            let read = try proposal(#"{"kind":"\#(kind)","draft":{}}"#)
            XCTAssertNotNil(read.draft, "\(kind) is promised and not opened")
        }
        XCTAssertNil(try proposal(#"{"kind":"crop_plan","draft":{}}"#).draft, "positive control: an unknown kind")
    }

    /// The header goes with the question, beside the token and the client's
    /// own; never as a field of the body, which an older server refuses.
    func testTheQuestionCarriesTheHeader() throws {
        let request = try APIClient.streamRequest(for: "/api/t/x/assistant/stream", body: Data("{}".utf8),
                                                  headers: AssistantProposal.requestHeader, accessToken: "a")
        XCTAssertEqual(request.value(forHTTPHeaderField: "X-Agrent-Proposals"),
                       Self.promised)
        XCTAssertEqual(request.value(forHTTPHeaderField: "Accept"), "text/event-stream")
        XCTAssertNotNil(request.value(forHTTPHeaderField: "Authorization"))
        let source = try String(contentsOf: URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("Agrent/Assistant/AssistantAPI.swift"), encoding: .utf8)
        XCTAssertTrue(source.contains("headers: AssistantProposal.requestHeader"), "the question is asked without it")
    }

    /// An odd field costs itself, never the delivery: «100 кг белите» with a
    /// date nobody can read is still 100 кг белите.
    func testAnOddFieldDoesNotLoseTheDelivery() throws {
        let read = try XCTUnwrap(try proposal(#"""
        {"kind":"stock_receipt","draft":{"productName":"белите","quantity":"100","unitLabel":"kg",
         "unitCostAmount":{"amount":3},"receivedAt":17,"supplier":null,"new":true}}
        """#).delivery)
        XCTAssertEqual(read.productName, "белите")
        XCTAssertEqual(read.quantity?.value, 100)
        XCTAssertEqual(read.unitLabel, "kg")
        XCTAssertNil(read.unitCostAmount)
        XCTAssertNil(read.receivedAt)
    }

    // MARK: - Saved is saved

    private func conversation() async -> AssistantStore {
        let fields = AssistantProposal.StockReceiptFields(productName: "белите")
        let store = AssistantStore { _ in
            AsyncThrowingStream { continuation in
                continuation.yield(.answer(text: "Подготвих доставка.", links: [],
                                           proposal: AssistantProposal(kind: "stock_receipt", draft: .stockReceipt(fields))))
                continuation.yield(.done(truncatedAny: false))
                continuation.finish()
            }
        }
        for _ in 0..<2 {
            store.draft = "Добави 100 кг белите"
            store.send(context: nil)
            await store.settled()
        }
        return store
    }

    /// A saved delivery stays saved for the conversation, and only that turn.
    func testOnlyTheSavedTurnIsMarked() async {
        let store = await conversation()
        XCTAssertEqual(store.turns.count, 2)
        store.markSaved(store.turns[0].id)
        XCTAssertTrue(store.saved.contains(store.turns[0].id))
        XCTAssertFalse(store.saved.contains(store.turns[1].id), "another turn's record was not saved")
        // Asking on does not forget it.
        store.draft = "А колко станаха?"
        store.send(context: nil)
        await store.settled()
        XCTAssertTrue(store.saved.contains(store.turns[0].id))
        store.newConversation()
        XCTAssertEqual(store.saved, [])
    }

    /// Every sheet that opens a prepared record marks it: an `onSaved` that
    /// does nothing is the button offered again after the save.
    func testEverySaveIsMarked() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        func source(_ name: String) throws -> String {
            try String(contentsOf: root.appendingPathComponent("Agrent/Assistant/\(name)"), encoding: .utf8)
        }
        XCTAssertTrue(try source("AssistantLauncher.swift").contains("store.markSaved(entry.id)"))
        let sheet = try source("AssistantSheet.swift")
        XCTAssertTrue(sheet.contains("store.markSaved("))
        XCTAssertFalse(sheet.contains("onSaved: {}"))
    }

    /// Waiting is not saved, and once it is saved it no longer waits.
    func testAWaitingTurnIsNotASavedOne() async {
        let store = await conversation()
        let turn = store.turns[0].id
        store.markWaiting(turn)
        XCTAssertFalse(store.saved.contains(turn))
        XCTAssertTrue(store.waiting.contains(turn))
        store.markSaved(turn)
        XCTAssertFalse(store.waiting.contains(turn))
    }

    /// A treatment kept on the phone with no signal is not in the diary yet,
    /// so its turn may not say «Записано».
    func testAQueuedTreatmentIsNotCalledSaved() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        let flow = try String(contentsOf: root.appendingPathComponent(
            "Agrent/Journal/Treatment/TreatmentEntryFlow.swift"), encoding: .utf8)
        let queued = try XCTUnwrap(flow.components(separatedBy: "case .queued(").last?.components(separatedBy: "case .failed(").first)
        XCTAssertTrue(queued.contains("waiting:"), "positive control")
        XCTAssertTrue(queued.contains("onWaiting"), "a queued treatment is reported as a saved one")
        let launcher = try String(contentsOf: root.appendingPathComponent(
            "Agrent/Assistant/AssistantLauncher.swift"), encoding: .utf8)
        XCTAssertTrue(launcher.contains("store.markWaiting(entry.id)"))
    }
}
