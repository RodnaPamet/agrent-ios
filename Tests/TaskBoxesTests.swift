import XCTest
@testable import Agrent

/// A task's boxes, on its page and in its form (owner, 2026-12-22, #886:
/// «we need who as well for tasks» — «page and forms»).
final class TaskBoxesTests: XCTestCase {
    private func source(_ path: String) throws -> String {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        return try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
    }

    func testWhoIsAlwaysAnswered() {
        let named = WorkItemSummary.Assignee(id: "u1", name: "Примерен Механизатор", email: nil)
        let unnamed = WorkItemSummary.Assignee(id: "u2", name: nil, email: nil)
        XCTAssertEqual(TaskDetailWords.assigned(to: named, id: "u1"), "Примерен Механизатор")
        XCTAssertEqual(TaskDetailWords.assigned(to: nil, id: nil), "Без изпълнител")
        // Someone who can't be named is not nobody.
        XCTAssertEqual(TaskDetailWords.assigned(to: unnamed, id: "u2"), "Член без име")
        XCTAssertEqual(TaskDetailWords.assigned(to: nil, id: "u2"), "Член без име")
    }

    func testTheFormHasThePagesBoxesInOrder() throws {
        XCTAssertEqual([TaskDetailWords.what, TaskDetailWords.when, TaskDetailWords.whereTitle, TaskDetailWords.who],
                       ["Какво", "Кога", "Къде", "Кой"])
        let fields = try source("Agrent/Tasks/TaskFormFields.swift")
        let marks = ["FormListSection(TaskDetailWords.what)", "FormListSection(TaskDetailWords.when)",
                     "\n        place\n", "FormListSection(TaskDetailWords.who)"]
        let places = try marks.map { try XCTUnwrap(fields.range(of: $0), "no \($0)").lowerBound }
        XCTAssertEqual(places, places.sorted(), "the boxes are out of order")
        XCTAssertTrue(try source("Agrent/Tasks/NewTaskView.swift")
            .contains("FormListSection(TaskDetailWords.whereTitle)"), "a new task has no «Къде»")
    }

    func testTheParcelsRowCounts() {
        XCTAssertEqual(NewTaskSave.chosen(0), "Без парцели")
        XCTAssertEqual(NewTaskSave.chosen(1), "1 парцел")
        XCTAssertEqual(NewTaskSave.chosen(3), "3 парцела")
    }
}
