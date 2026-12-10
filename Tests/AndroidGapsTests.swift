import XCTest
@testable import Agrent

// agrent-ios #758 (owner, 2026-12-10): what the Android plan found missing
// on iOS — keys on two creates, an operator's tasks warmed for the field, and
// «Отмени» on «Деактивирай».

@MainActor
final class AndroidGapsTests: XCTestCase {

    // MARK: - One key per unchanged create

    func testAnUnchangedRetryKeepsItsKeyAndAChangedOneGetsANewOne() {
        let first = KeyedAttempt.next(for: "Оран на Север 1", after: nil)
        XCTAssertEqual(KeyedAttempt.next(for: "Оран на Север 1", after: first), first)
        let edited = KeyedAttempt.next(for: "Оран на Север 2", after: first)
        XCTAssertNotEqual(edited.key, first.key)
        XCTAssertEqual(edited.body, "Оран на Север 2")
    }

    func testBothCreatesSendTheirKey() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        for (file, call) in [("Agrent/API/NewTaskAPI.swift", "postReturningData(path, body: body, idempotencyKey: idempotencyKey)"),
                             ("Agrent/API/ParcelHistoryAPI.swift", "body: observation, idempotencyKey: idempotencyKey")] {
            let source = try String(contentsOf: root.appendingPathComponent(file), encoding: .utf8)
            XCTAssertTrue(source.contains(call), file)
        }
    }

    // MARK: - An operator's tasks, warmed

    private func fixture(_ name: String) throws -> Data {
        let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: name, withExtension: "json"))
        return try Data(contentsOf: url)
    }

    func testOnlyOpenTasksAreWarmedInTheServersOrder() async throws {
        let rows = try await FarmTasksAPI.decodeQueue(from: try fixture("farm-tasks-mine"))
        XCTAssertEqual(rows.count, 3, "positive control: the closed row decoded too")
        XCTAssertEqual(OfflinePrefetch.tasksToWarm(rows).map(\.id), ["tsk_fixture_fieldop", "tsk_fixture_2"])
    }

    func testTheWarmIsBounded() async throws {
        let rows = try await FarmTasksAPI.decodeQueue(from: try fixture("farm-tasks-mine"))
        let open = rows.filter { !$0.status.isArchived }
        let many = Array(repeating: open, count: 30).flatMap { $0 }
        XCTAssertEqual(OfflinePrefetch.tasksToWarm(many).count, OfflinePrefetch.operatorTaskLimit)
    }

    // MARK: - «Деактивирай» waits for «Отмени»

    private final class Sends { var ids: [String] = [] }

    func testUndoSendsNothing() async {
        let sends = Sends()
        let deactivation = MemberDeactivation(window: .seconds(60))
        deactivation.deactivate(memberID: "m1", name: "Петър") { sends.ids.append("m1") }
        XCTAssertTrue(deactivation.isPending("m1"))
        deactivation.undo()
        await deactivation.commit()
        XCTAssertEqual(sends.ids, [])
        XCTAssertNil(deactivation.pending)
    }

    func testTheWindowEndingSendsItOnce() async {
        let sends = Sends()
        let deactivation = MemberDeactivation(window: .seconds(60))
        deactivation.deactivate(memberID: "m1", name: "Петър") { sends.ids.append("m1") }
        await deactivation.commit()
        await deactivation.commit()
        XCTAssertEqual(sends.ids, ["m1"])
    }

    func testASecondDeactivationSendsTheFirstNow() async throws {
        let sends = Sends()
        let deactivation = MemberDeactivation(window: .seconds(60))
        deactivation.deactivate(memberID: "m1", name: "Петър") { sends.ids.append("m1") }
        deactivation.deactivate(memberID: "m2", name: "Мария") { sends.ids.append("m2") }
        XCTAssertTrue(deactivation.isPending("m2"))
        for _ in 0..<50 where sends.ids.isEmpty { await Task.yield() }
        XCTAssertEqual(sends.ids, ["m1"])
    }
}
