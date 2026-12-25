import XCTest
@testable import Agrent

/// The daily forms the assistant fills and the several it may fill at once
/// (#907).
@MainActor
final class PreparedFormTests: XCTestCase {
    private func answer(_ json: String) throws -> AssistantEvent {
        try JSONDecoder().decode(AssistantEvent.self, from: Data(json.utf8))
    }

    private func proposal(_ kind: String, _ draft: String) throws -> AssistantProposal {
        try JSONDecoder().decode(AssistantProposal.self, from: Data(#"{"kind":"\#(kind)","draft":\#(draft)}"#.utf8))
    }

    private func store(_ event: AssistantEvent) async -> AssistantStore {
        let store = AssistantStore { _ in
            AsyncThrowingStream { continuation in
                continuation.yield(event)
                continuation.finish()
            }
        }
        store.draft = "Запиши"
        store.send(context: nil)
        await store.settled()
        return store
    }

    private let task = "11111111-1111-4111-8111-111111111111"
    private let note = "22222222-2222-4222-8222-222222222222"

    private func two() throws -> AssistantEvent {
        try answer(#"""
        {"type":"answer","text":"Подготвих две неща.",
         "proposal":{"kind":"field_note","draft":{"body":"Мокро","chosenParcel":{"id":"p1","label":"Нива 1"}}},
         "proposals":[
           {"id":"\#(task)","kind":"task","draft":{"title":"Оран"}},
           {"id":"\#(note)","kind":"field_note","draft":{"body":"Мокро","chosenParcel":{"id":"p1","label":"Нива 1"}}},
           {"id":"не е номер","kind":"task","draft":{"title":"Без номер"}}]}
        """#)
    }

    // MARK: - Several forms in one answer

    /// Each under its own id, in order; the single `proposal` beside them is
    /// the last of them, not a third.
    func testAnAnswerShowsEveryFormItPrepared() async throws {
        let answered = try await store(two())
        let turn = try XCTUnwrap(answered.turns.last)
        XCTAssertEqual(turn.prepared.map(\.id.uuidString), [task, note])
        XCTAssertEqual(turn.prepared.map(\.proposal.kind), ["task", "field_note"])
    }

    /// Saving one leaves the other to be saved.
    func testEachFormIsSavedOnItsOwn() async throws {
        let store = try await store(two())
        let forms = try XCTUnwrap(store.turns.last?.prepared)
        store.markSaved(forms[0].id)
        XCTAssertTrue(store.saved.contains(forms[0].id))
        XCTAssertFalse(store.saved.contains(forms[1].id))
    }

    /// A server from before the list names one form, under the turn's id.
    func testAnOlderServersOneFormStillOpens() async throws {
        let store = try await store(answer(#"""
        {"type":"answer","text":"Готово.","proposal":{"kind":"task","draft":{"title":"Оран"}}}
        """#))
        let turn = try XCTUnwrap(store.turns.last)
        XCTAssertEqual(turn.prepared.map(\.id), [turn.id])
    }

    // MARK: - What can be opened, and what the button says

    /// A form with nothing to be opened on is no button. Each is followed by
    /// the same one with its field or task: the positive control.
    func testAFormWithoutItsFieldOrTaskIsNotOffered() throws {
        let parcel = #""chosenParcel":{"id":"p1","label":"Нива 1"}"#
        let pairs = [
            ("task", "{}", #"{"title":"Оран"}"#),
            ("field_note", #"{"body":"Мокро"}"#, "{\(parcel)}"),
            ("weeds", #"{"weeds":["Амброзия"]}"#, "{\(parcel)}"),
            ("crop_season", #"{"year":2026}"#, "{\(parcel)}"),
            ("task_close", #"{"completed":true}"#, #"{"chosenTask":{"id":"t1","title":"Пръскане"}}"#),
        ]
        for (kind, without, with) in pairs {
            XCTAssertNil(try PreparedFormCard(proposal(kind, without)), "\(kind) opens nothing")
            XCTAssertNotNil(try PreparedFormCard(proposal(kind, with)), "\(kind) has a form")
        }
    }

    /// The field or the task is said before the tap: the assistant chose it.
    func testTheButtonSaysWhichFieldOrTask() throws {
        for kind in ["field_note", "weeds", "crop_season"] {
            let card = try XCTUnwrap(PreparedFormCard(proposal(kind, #"{"chosenParcel":{"id":"p1","label":"Нива 1"}}"#)))
            XCTAssertTrue(card.note.contains("„Нива 1“"), card.note)
        }
        let close = try XCTUnwrap(PreparedFormCard(
            proposal("task_close", #"{"chosenTask":{"id":"t1","title":"Пръскане"}}"#)))
        XCTAssertTrue(close.note.contains("„Пръскане“"), close.note)
        XCTAssertEqual(PreparedFormCard.name(try proposal("cost", "{}")), "разход")
    }

    // MARK: - What the forms open with

    func testTheCropSeasonOpensWithWhatWasSaid() throws {
        guard case .cropSeason(let fields)? = try proposal("crop_season", #"""
        {"year":2025,"cropType":"wheat","yieldKgPerDca":"512.5","sownOn":"2024-10-15",
         "chosenParcel":{"id":"p1","label":"Нива 1"}}
        """#).draft else { return XCTFail("not a crop season") }
        let starting = fields.starting
        XCTAssertEqual(starting.year, 2025)
        XCTAssertEqual(starting.crop, "wheat")
        XCTAssertEqual(starting.yieldKgPerDca, Decimal(string: "512.5"))
        XCTAssertEqual(starting.sownOn, BgDate.parseISODay("2024-10-15"))
        XCTAssertNil(starting.harvestedOn, "a day nobody said")
        XCTAssertEqual(starting.parcelName, "Нива 1")
    }

    /// Nobody said whether the work was done: the question stays open.
    func testAClosingLeavesUnsaidAnswersEmpty() throws {
        guard case .taskClose(let fields)? = try proposal("task_close", #"""
        {"weeds":["Амброзия"],"noWeeds":true,"chosenTask":{"id":"t1","title":"Пръскане"}}
        """#).draft else { return XCTFail("not a closing") }
        XCTAssertNil(fields.answers.completed)
        XCTAssertFalse(fields.answers.noWeeds, "weeds were named, so «няма плевели» is not sent")
    }
}
