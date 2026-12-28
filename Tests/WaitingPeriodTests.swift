import XCTest
@testable import Agrent

/// A harvest inside a spray's waiting period (agri-saas #4036). Every product
/// here is invented.
@MainActor
final class WaitingPeriodTests: XCTestCase {
    private func periods(_ json: String) async throws -> WaitingPeriods {
        try await APIClient.shared.decode(Data(json.utf8), as: WaitingPeriods.self)
    }

    private let waiting = #"{"day":"2026-06-10","harvestFrom":"2026-06-22","waiting":[{"product":"Препарат А","sprayedOn":"2026-06-01","periodDays":21,"harvestFrom":"2026-06-22","parcels":[{"id":"p1","name":"Юг 1"},{"id":"p2","name":"Юг 2"}]}],"unknown":[]}"#
    private let unknown = #"{"day":"2026-06-10","harvestFrom":null,"waiting":[],"unknown":[{"product":"Препарат Б","sprayedOn":"2026-06-01","periodDays":null,"harvestFrom":null,"parcels":[{"id":"p1","name":"Юг 1"}]}]}"#

    func testItNamesTheSprayAndTheFirstAllowedDay() async throws {
        let said = try await periods(waiting)
        XCTAssertTrue(said.saysSomething)
        XCTAssertEqual(said.title, "Карантинният срок не е изтекъл. Прибиране от \(BgDate.fullEndingSentence(BgDate.parseISODay("2026-06-22")!))")
        XCTAssertFalse((said.lines + [said.title]).contains { $0.contains("..") }, "the year's «г.» is the full stop")
        let line = try XCTUnwrap(said.lines.first)
        XCTAssertTrue(line.hasPrefix("Препарат А, пръскано на "), line)
        XCTAssertTrue(line.contains("карантинен срок, може да се прибира от "), line)
        XCTAssertTrue(line.hasSuffix("Парцели: Юг 1, Юг 2."), line)
    }

    /// Said, and never read as permission.
    func testASprayWithoutAPeriodIsSaid() async throws {
        let said = try await periods(unknown)
        XCTAssertTrue(said.saysSomething)
        XCTAssertEqual(said.title, "Няма записан карантинен срок")
        XCTAssertTrue(said.lines[0].contains("Проверете етикета."))
        let nothing = try await periods(#"{"day":"2026-06-10","harvestFrom":null,"waiting":[],"unknown":[]}"#)
        XCTAssertFalse(nothing.saysSomething)
    }

    /// The server takes so many parcels at a time: the rest are asked too, and
    /// the latest day of all of them stands.
    func testAFarmOfManyParcelsIsAskedInParts() async throws {
        let day = BgDate.parseISODay("2026-06-10")!
        XCTAssertNil(PlannedHarvest(parcels: [String](), day: day))
        let harvest = try XCTUnwrap(PlannedHarvest(parcels: (0..<301).map { "p\($0)" }, day: day))
        XCTAssertEqual(harvest.paths.count, 3)
        XCTAssertTrue(harvest.paths.allSatisfy { $0.hasSuffix("&day=2026-06-10") })
        let joined = WaitingPeriods(joining: [try await periods(unknown), try await periods(waiting)])
        XCTAssertEqual(joined.harvestFrom, "2026-06-22")
        XCTAssertEqual(joined.lines.count, 2)
    }

    /// A planned harvest is told by the library's type, and one with no day is for today.
    func testOnlyAHarvestTaskIsAskedAbout() {
        var draft = NewTaskDraft(seed: TaskSeed(title: "Жътва", details: "", farmTaskType: NewTaskDraft.harvesting))
        XCTAssertNotNil(draft.harvestDay)
        draft.hasDue = true
        draft.due = BgDate.parseISODay("2026-07-01")!
        XCTAssertEqual(draft.harvestDay, draft.due)
        XCTAssertNil(NewTaskDraft(seed: TaskSeed(title: "Оран", details: "", farmTaskType: "TILLAGE")).harvestDay)
        XCTAssertNil(NewTaskDraft(seed: .blank).harvestDay)
    }
}
