import XCTest
@testable import Agrent

/// A delivery note read into deliveries (agri-saas #3899). Nothing here
/// reaches a server.
@MainActor
final class DeliveryNoteTests: XCTestCase {
    private let answer = #"""
    {"lines":[
       {"productName":"Амониева селитра","category":"FERTILIZER","quantity":500,"unitLabel":"kg",
        "totalCostAmount":400,"supplier":"Тест ООД","receivedAt":"2026-12-20"},
       {"productName":"Тест препарат","quantity":20,"unitLabel":"l"}],
     "inCosts":[1],
     "warnings":[{"code":"DELIVERY_NOTE_LINES_UNREADABLE","params":{"count":2}}]}
    """#

    private func scan() async throws -> DeliveryNoteScan {
        try await APIClient.shared.decode(Data(answer.utf8), as: DeliveryNoteScan.self)
    }

    override func tearDown() async throws { DeliveryNote.reset() }

    func testTheNoteOpensOneFilledFormForEachProduct() async throws {
        let note = DeliveryNote(try await scan())
        XCTAssertEqual(note.lines.map(\.name), ["Амониева селитра", "Тест препарат"])
        XCTAssertTrue(note.lines[0].amount.hasPrefix("500"))
        XCTAssertTrue(note.lines[0].amount.hasSuffix("кг"))
        XCTAssertEqual(note.lines[0].form.draft.name, "Амониева селитра")
        XCTAssertFalse(note.allSaved)
        XCTAssertFalse(note.isPending)
    }

    /// The invoice was read first: the delivery does not record it again, and
    /// the person can still say it is another purchase.
    func testAPurchaseAlreadyInCostsStartsSwitchedOff() async throws {
        let note = DeliveryNote(try await scan())
        XCTAssertTrue(note.lines[0].form.draft.recordsPurchase)
        XCTAssertFalse(note.lines[1].form.draft.recordsPurchase)
        XCTAssertTrue(note.lines[1].form.draft.purchaseIsRecorded)
        note.lines[1].form.draft.recordsPurchase = true
        XCTAssertTrue(note.lines[1].form.draft.recordsPurchase)
        // A server from before this says nothing of it.
        let older = try await APIClient.shared.decode(Data(#"{"lines":[]}"#.utf8), as: DeliveryNoteScan.self)
        XCTAssertTrue(older.inCosts.isEmpty)
    }

    /// Shown before another paper is read, with the same form in it.
    func testANoteWithALostAnswerIsKept() async throws {
        let note = DeliveryNote(try await scan()) {
            StockReceiptForm(proposed: $0, delays: [], changed: {}, send: { _, _ in throw URLError(.timedOut) })
        }
        note.putAway()
        XCTAssertNil(DeliveryNote.unanswered, "nothing was sent")

        let line = note.lines[0]
        line.form.meet([], units: StockFixtures.units)
        await line.form.save(costsAvailable: false)
        XCTAssertTrue(line.isUnknown)
        note.putAway()
        XCTAssertTrue(DeliveryNote.unanswered === note)
        DeliveryNote.reset()
        XCTAssertNil(DeliveryNote.unanswered)
    }

    func testEveryWarningIsSaidInBulgarian() async throws {
        let codes = ["DELIVERY_NOTE_LINES_UNREADABLE", "DELIVERY_NOTE_LINES_TRUNCATED",
                     "DELIVERY_NOTE_PRICES_NOT_IN_EURO", "SOMETHING_NEW"]
        for code in codes {
            let text = DeliveryNoteScan.text(InvoiceWarning(code: code, params: ["count": 2, "found": 30, "proposed": 25]))
            XCTAssertTrue(UserMessage.isBulgarianSentence(text), text)
        }
    }
}
