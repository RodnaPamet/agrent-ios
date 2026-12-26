import UIKit
import XCTest
@testable import Agrent

/// Saving the simple ones from the conversation (owner, 2026-12-26). Nothing
/// here reaches the server.
@MainActor
final class OneTapTests: XCTestCase {
    private func proposal(_ kind: String, _ draft: String) throws -> AssistantProposal {
        try JSONDecoder().decode(AssistantProposal.self, from: Data(#"{"kind":"\#(kind)","draft":\#(draft)}"#.utf8))
    }

    private final class Sent {
        var all: [(OneTap, String)] = []
        var failure: Error?
        var farm: String? = "first"
    }

    private func saves(_ sent: Sent, window: Duration = .milliseconds(20)) -> OneTapSaves {
        OneTapSaves(window: window, farm: { sent.farm }, send: { action, key in
            sent.all.append((action, key))
            if let failure = sent.failure { throw failure }
        })
    }

    private let note = OneTap.note(parcelID: "p1", body: "Мокро")

    // MARK: - Which ones

    func testATaskSaysEverythingItWillSave() throws {
        let said = try proposal("task", #"""
        {"title":"Оран","description":"Дълбоко","farmTaskType":"TILLAGE","dueOn":"2026-12-30",
         "chosenParcels":[{"id":"p1","label":"Север 1"},{"id":"p2","label":"Север 2"}],"assignee":{"id":"u1","said":"Мария"}}
        """#)
        guard case .task(let body, let parcels)? = OneTap(said) else { return XCTFail("not one tap") }
        XCTAssertEqual(body.title, "Оран")
        XCTAssertEqual(body.assigneeUserId, "u1")
        XCTAssertNotNil(body.dueAt)
        XCTAssertEqual(parcels, ["p1", "p2"])
        XCTAssertEqual(OneTapWords.facts(said).map { "\($0.name): \($0.value)" },
                       ["Какво: Оран", "Описание: Дълбоко", "Срок: 30 декември 2026 г.", "Къде: Север 1, Север 2", "Кой: Мария"]
                           .map { $0.replacingOccurrences(of: "30 декември 2026 г.", with: BgDate.full(BgDate.parseISODay("2026-12-30")!)) })
        // Nobody and nowhere: the first is said, the second is not a field.
        XCTAssertEqual(OneTapWords.facts(try proposal("task", #"{"title":"Оран"}"#)).map(\.name), ["Какво", "Кой"])
    }

    func testANoteAndACommentToo() throws {
        XCTAssertEqual(OneTap(try proposal("field_note", #"{"body":" Мокро ","chosenParcel":{"id":"p1","label":"Нива 1"}}"#)), note)
        let comment = try proposal("task_comment", #"{"body":"Готово е","chosenTask":{"id":"w1","title":"Проверка на помпата"}}"#)
        XCTAssertEqual(OneTap(comment), .comment(taskID: "w1", body: "Готово е"))
        XCTAssertEqual(OneTapWords.facts(comment).map(\.value), ["Проверка на помпата", "Готово е"])
        XCTAssertNil(try proposal("task_comment", #"{"body":" ","chosenTask":{"id":"w1","title":"Помпа"}}"#).draft)
    }

    /// The rest keep their form, and so does one the form would refuse.
    func testEverythingElseKeepsItsForm() throws {
        for (kind, draft) in [
            ("treatment", #"{"productName":"Белуре"}"#), ("cost", #"{"amount":10}"#), ("stock_receipt", #"{"productName":"Карбамид"}"#),
            ("listing", #"{"side":"SELL"}"#), ("message", #"{"target":"thread","text":"Здравейте","recipient":{"id":"r1","said":"Иван"}}"#),
            ("weeds", #"{"weeds":["балур"],"chosenParcel":{"id":"p1","label":"Нива 1"}}"#),
            ("task", #"{"title":"\#(String(repeating: "а", count: NewTaskAPI.titleMaxLength + 1))"}"#),
            ("field_note", #"{"chosenParcel":{"id":"p1","label":"Нива 1"}}"#), ("field_note", #"{"body":"Мокро"}"#),
        ] { XCTAssertNil(OneTap(try proposal(kind, draft)), kind) }
    }

    // MARK: - The five seconds

    func testItIsSentOnlyAfterTheWindowAndOnce() async {
        let sent = Sent(), saves = saves(sent), form = UUID()
        saves.save(form, note)
        saves.save(form, note)
        XCTAssertEqual(saves.stages[form], .waiting)
        XCTAssertTrue(sent.all.isEmpty)
        await saves.settled()
        XCTAssertEqual(sent.all.map(\.0), [note])
        XCTAssertTrue(saves.saved.contains(form))
        XCTAssertNil(saves.stages[form])
        XCTAssertEqual(saves.feedback.outcome, .saved)
        saves.save(form, note)
        await saves.settled()
        XCTAssertEqual(sent.all.count, 1, "saved already")
    }

    func testUndoSendsNothing() async throws {
        let sent = Sent(), saves = saves(sent), form = UUID()
        saves.save(form, note)
        saves.undo(form)
        try await Task.sleep(for: .milliseconds(60))
        XCTAssertTrue(sent.all.isEmpty)
        XCTAssertNil(saves.stages[form], "the card is as it was")
        XCTAssertFalse(saves.saved.contains(form))
    }

    /// The answer was lost: the second try carries the first one's key, so the
    /// server gives back the same record.
    func testASecondTryIsTheSameRequest() async {
        let sent = Sent(), saves = saves(sent), form = UUID()
        sent.failure = URLError(.timedOut)
        saves.save(form, note)
        await saves.settled()
        XCTAssertEqual(saves.stages[form], .failed("Сървърът не отговори навреме."))
        sent.failure = nil
        saves.save(form, note)
        await saves.settled()
        XCTAssertEqual(sent.all.count, 2)
        XCTAssertEqual(Set(sent.all.map(\.1)).count, 1)
        XCTAssertTrue(saves.saved.contains(form))
    }

    /// The paths are built for the open farm.
    func testAnotherFarmOpenedMeanwhileGetsNothing() async {
        let sent = Sent(), saves = saves(sent), form = UUID()
        saves.save(form, note)
        sent.farm = "second"
        await saves.settled()
        XCTAssertTrue(sent.all.isEmpty)
        XCTAssertEqual(saves.stages[form], .failed(OneTapWords.otherFarm))
    }

    func testLeavingTheAppSendsItAtOnce() async throws {
        let sent = Sent(), saves = saves(sent, window: .seconds(60)), form = UUID()
        saves.save(form, note)
        NotificationCenter.default.post(name: UIApplication.didEnterBackgroundNotification, object: nil)
        for _ in 0..<50 where !saves.saved.contains(form) { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertEqual(sent.all.count, 1)
        XCTAssertTrue(saves.saved.contains(form))
    }

    /// Signed out inside the five seconds: never sent as the next person.
    func testTheNextPersonSendsNothingOfThis() async throws {
        let sent = Sent(), saves = saves(sent), form = UUID()
        saves.save(form, note)
        saves.reset()
        try await Task.sleep(for: .milliseconds(60))
        XCTAssertTrue(sent.all.isEmpty)
        XCTAssertTrue(saves.stages.isEmpty)
    }
}
