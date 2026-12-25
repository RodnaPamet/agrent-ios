import XCTest
@testable import Agrent

/// A task correction the assistant prepared (#907): decoded, and laid over
/// the edit form without overwriting what somebody changed in between.
final class PreparedChangeTests: XCTestCase {
    private typealias Change = AssistantProposal.FieldChange

    private func draft(title: String = "Оран") -> NewTaskDraft {
        var draft = NewTaskDraft()
        draft.title = title
        draft.hasDue = false
        return draft
    }

    private func proposal(_ draft: String) throws -> AssistantProposal {
        try JSONDecoder().decode(AssistantProposal.self, from: Data(#"{"kind":"change","draft":\#(draft)}"#.utf8))
    }

    func testDecodesATaskChangeAndTellsNullFromAbsent() throws {
        let proposal = try proposal(#"{"subject":"task","recordId":"t1","label":"Оран","changes":[{"field":"dueOn","from":"2026-12-20","to":null},{"field":"assignee","to":"u1","said":"Мария"}]}"#)
        guard case .change(let fields)? = proposal.draft else { return XCTFail("no change draft") }
        XCTAssertEqual(fields.recordID, "t1")
        XCTAssertEqual(fields.changes[0].to, .empty)
        XCTAssertNil(fields.changes[1].from)
        XCTAssertTrue(proposal.opensForm)
    }

    func testARecordWithoutAFormHereCostsTheButton() throws {
        let proposal = try proposal(#"{"subject":"machine","recordId":"e1","label":"Торове","changes":[{"field":"amount","from":1,"to":2}]}"#)
        XCTAssertNil(proposal.draft)
        XCTAssertFalse(proposal.opensForm)
    }

    func testFillsTheFormAndNamesEachChange() {
        let edit = ProposedTaskEdit([
            Change(field: "newName", from: .text("Оран"), to: .text("Дълбока оран")),
            Change(field: "dueOn", from: .empty, to: .text("2026-12-30")),
            Change(field: "assignee", to: .text("u1"), said: "Мария"),
        ], to: draft())
        XCTAssertEqual(edit.draft.title, "Дълбока оран")
        XCTAssertTrue(edit.draft.hasDue)
        XCTAssertEqual(BgDate.isoDay(edit.draft.due), "2026-12-30")
        XCTAssertEqual(edit.draft.assigneeID, "u1")
        XCTAssertEqual(edit.lines.map(\.id), ["newName", "dueOn", "assignee"])
        XCTAssertFalse(edit.lines.contains(where: \.isStale))
    }

    func testAValueChangedInBetweenIsKeptAndSaid() {
        let edit = ProposedTaskEdit([Change(field: "newName", from: .text("Оран"), to: .text("Сеитба"))],
                                    to: draft(title: "Дисковане"))
        XCTAssertEqual(edit.draft.title, "Дисковане")
        XCTAssertEqual(edit.lines.map(\.isStale), [true])
    }
}
