import XCTest
@testable import Agrent

/// What the records of a field mean, with the reasons (agri-saas #4041). Invented.
@MainActor
final class FieldConclusionsTests: XCTestCase {
    private func read(_ conclusions: String, cut: Bool = false) async throws -> FieldConclusions {
        let json = #"{"day":"2026-06-10","cut":\#(cut),"registerOf":"2026-12-27","conclusions":[\#(conclusions)]}"#
        return try await APIClient.shared.decode(Data(json.utf8), as: FieldConclusions.self)
    }

    private let spray = #"{"kind":"SPRAY","entryId":"e1","product":"Препарат А","day":"2026-06-01","periodDays":21,"parcels":["Юг 1","Юг 2"]}"#

    func testAPlanTooEarlyNamesBothDaysAndOpensItsRecords() async throws {
        let answer = try await read(#"{"code":"PLAN_TOO_EARLY","planned":"2026-06-15","from":"2026-06-22","because":[{"kind":"TASK","taskId":"t1","title":"Жътва","day":"2026-06-15"},\#(spray)]}"#)
        let line = try XCTUnwrap(answer.lines.first)
        XCTAssertTrue(line.text.hasPrefix("Планираното за \(BgDate.full(BgDate.parseISODay("2026-06-15")!)) прибиране"), line.text)
        XCTAssertTrue(line.text.contains(BgDate.full(BgDate.parseISODay("2026-06-22")!)))
        XCTAssertFalse(([line.text] + line.because.compactMap(\.text)).contains { $0.contains("..") }, "the year's «г.» is the full stop")
        XCTAssertEqual(line.because.map(\.route), [.taskID("t1"), .journalEntryID("e1")])
        XCTAssertTrue(try XCTUnwrap(line.because[1].text).hasSuffix("карантинен срок. Парцели: Юг 1, Юг 2."))
    }

    /// With a period missing the day is a «not before» (agri-saas #4060).
    func testAMissingPeriodAllowsNoDay() async throws {
        let day = BgDate.full(BgDate.parseISODay("2026-06-22")!)
        let answer = try await read(#"{"code":"HARVEST_WAITS","from":"2026-06-22","periodUnknown":true,"because":[\#(spray)]},{"code":"PLAN_TOO_EARLY","planned":"2026-06-15","from":"2026-06-22","periodUnknown":true,"because":[\#(spray)]}"#)
        XCTAssertEqual(answer.lines.count, 2)
        for line in answer.lines {
            XCTAssertTrue(line.text.lowercased().contains("не по-рано от \(day), и то след проверка на етикета".lowercased()), line.text)
            XCTAssertFalse(line.text.contains("Възможно е от") || line.text.contains("Прибиране от"), line.text)
            XCTAssertTrue(UserMessage.isBulgarianSentence(line.text), line.text)
        }
        let known = try await read(#"{"code":"HARVEST_WAITS","from":"2026-06-22","periodUnknown":false,"because":[\#(spray)]}"#)
        XCTAssertTrue(known.lines[0].text.hasPrefix("Прибиране от \(day)"))
    }

    func testTheRegistersFindingIsSaidInItsOwnUnit() async throws {
        let answer = try await read(#"{"code":"NOT_IN_REGISTER","findings":[{"code":"DOSE_ABOVE","limit":50,"unit":"ml-per-dca"}],"because":[\#(spray)]}"#)
        XCTAssertEqual(answer.lines[0].more, ["Най-високата разрешена доза за културата е 50 мл/дка."])
    }

    /// A newer server's code or reason is left out, never shown as a word of ours.
    func testWhatThisBuildDoesNotKnowIsLeftOut() async throws {
        let answer = try await read(#"{"code":"SOMETHING_NEW","because":[]},{"code":"PERIOD_NOT_RECORDED","because":[{"kind":"NEW","day":"2026-06-01"}]}"#)
        XCTAssertEqual(answer.lines.map(\.id), [1])
        XCTAssertNil(answer.lines[0].because[0].text)
        for sentence in answer.lines.map(\.text) + [FieldConclusions.checked, FieldConclusions.notAll] {
            XCTAssertTrue(UserMessage.isBulgarianSentence(sentence), sentence)
        }
    }
}
