import XCTest
@testable import Agrent

/// The task library on the phone (#824; owner, 2026-12-21): the server's
/// library decoded, a choice filling «Нова задача» with its name,
/// description and type — never a day, an assignee or parcels — the type
/// riding the create as `metadataJson`, and «Запази като шаблон» typing a
/// task the server will accept.
final class TaskLibraryTests: XCTestCase {
    private func fixture(_ name: String) throws -> Data {
        let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: name, withExtension: "json"))
        return try Data(contentsOf: url)
    }

    private func library() async throws -> TaskLibraryAPI.Library {
        try await APIClient.shared.decode(try fixture("task-templates"), as: TaskLibraryAPI.Library.self)
    }

    func testTheLibraryDecodesWithTheFarmsOwnAndTheRankedStandardTasks() async throws {
        let library = try await library()
        XCTAssertEqual(library.standard.map(\.key), ["SPRAY", "SPRAYER_WASH", "CROP_SCOUTING"])
        XCTAssertEqual(library.standard.map(\.rank), [1, 2, 3])
        XCTAssertEqual(library.own.map(\.title), ["Синтетичен шаблон"])
    }

    func testAChoiceFillsTheFormButNotTheDayTheAssigneeOrTheParcels() async throws {
        let library = try await library()
        let draft = NewTaskDraft(seed: TaskSeed(library.standard[0]))
        XCTAssertEqual(draft.title, "Пръскане")
        XCTAssertEqual(draft.details, "Препарат, доза на декар, парцели.")
        XCTAssertEqual(draft.farmTaskType, "PEST_CONTROL")
        XCTAssertFalse(draft.hasDue, "the day is the farmer's")
        XCTAssertNil(draft.assigneeID, "the assignee is the farmer's")
        XCTAssertNil(draft.problem, "a library task can go straight to «Напред»")

        let own = NewTaskDraft(seed: TaskSeed(library.own[0]))
        XCTAssertEqual(own.title, "Синтетичен шаблон")
        XCTAssertEqual(own.farmTaskType, "EQUIPMENT_MAINTENANCE")

        let blank = NewTaskDraft(seed: .blank)
        XCTAssertEqual(blank.title, "")
        XCTAssertNil(blank.farmTaskType)
        XCTAssertNotNil(blank.problem, "positive control: an empty form still needs a title")
    }

    func testTheTypeRidesTheCreateAndAPlainTaskSendsNoMetadata() throws {
        func json(_ draft: NewTaskDraft) throws -> [String: Any] {
            let data = try JSONEncoder().encode(draft.body)
            return try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        }
        var typed = NewTaskDraft(seed: TaskSeed(title: "Пръскане", farmTaskType: "PEST_CONTROL"))
        typed.details = ""
        let sent = try json(typed)
        XCTAssertEqual((sent["metadataJson"] as? [String: Any])?["farmTaskType"] as? String, "PEST_CONTROL")
        XCTAssertNil(sent["description"], "a blank description stays absent, as before")

        var plain = NewTaskDraft()
        plain.title = "Задача"
        let bare = try json(plain)
        XCTAssertNil(bare["metadataJson"], "a task not from the library carries no metadata")
        XCTAssertNil(bare["assigneeUserId"], "nil fields stay absent — the wire format is unchanged")
        XCTAssertEqual(bare["type"] as? String, "TASK")
    }

    func testTheTasksMetadataCannotFailTheTask() throws {
        struct Holder: Decodable { let metadataJson: TaskMetadata? }
        func read(_ raw: String) throws -> String? {
            let payload = Data("{\"metadataJson\":\(raw)}".utf8)
            let holder = try JSONDecoder().decode(Holder.self, from: payload)
            return holder.metadataJson?.farmTaskType
        }
        XCTAssertEqual(try read(#"{"farmTaskType":"TILLAGE","farmTaskCategory":"SOIL","n":3}"#), "TILLAGE")
        XCTAssertNil(try read(#"{"farmTaskType":7}"#), "a number where the type should be")
        XCTAssertNil(try read(#""a string""#), "not an object")
        XCTAssertNil(try read("[1,2]"), "an array")
        XCTAssertNil(try read("null"))
        XCTAssertNil(try read("{}"))
    }

    func testSavingATaskAsATemplateGivesItATypeTheServerAccepts() throws {
        func body(_ metadata: String?, operation: String?) throws -> TaskLibraryAPI.SaveBody {
            var fields = [#""id":"t1","tenantId":"f1","type":"TASK","title":"Синтетична","status":"OPEN","description":"  Бележка  ""#]
            if let metadata { fields.append(#""metadataJson":\#(metadata)"#) }
            if let operation { fields.append(#""operationType":"\#(operation)""#) }
            let item = try JSONDecoder().decode(WorkItem.self, from: Data("{\(fields.joined(separator: ","))}".utf8))
            return TaskLibraryAPI.saveBody(for: item)
        }
        XCTAssertEqual(try body(#"{"farmTaskType":"IRRIGATION"}"#, operation: nil).farmTaskType, "IRRIGATION")
        XCTAssertEqual(try body(nil, operation: "SPRAY").farmTaskType, "PEST_CONTROL")
        XCTAssertEqual(try body(nil, operation: "FERTILIZE").farmTaskType, "FERTILIZING")
        XCTAssertEqual(try body(nil, operation: "SEED").farmTaskType, "SEEDING")
        let plain = try body(nil, operation: nil)
        XCTAssertEqual(plain.farmTaskType, "OTHER")
        XCTAssertEqual(plain.title, "Синтетична")
        XCTAssertEqual(plain.description, "Бележка", "trimmed")
    }

    func testTheSearchCoversBothListsByTitle() async throws {
        let library = try await library()
        XCTAssertEqual(TaskLibraryFilter.standard(library.standard, query: "ПРЪСК").map(\.key), ["SPRAY", "SPRAYER_WASH"])
        XCTAssertEqual(TaskLibraryFilter.standard(library.standard, query: "  ").count, 3, "a blank search hides nothing")
        XCTAssertEqual(TaskLibraryFilter.own(library.own, query: "шаблон").count, 1)
        XCTAssertEqual(TaskLibraryFilter.own(library.own, query: "пръскане").count, 0)
    }
}
