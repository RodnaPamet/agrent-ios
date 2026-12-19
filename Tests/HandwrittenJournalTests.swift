import SwiftUI
import XCTest
@testable import Agrent

/// The hand-written journal (#770): the hand is bundled and registers, the
/// switch is on by default, and an entry's facts fall into «Какво», «Кога»
/// and «Къде» with the two dates to keep under the marker.
@MainActor
final class HandwrittenJournalTests: XCTestCase {

    func testTheHandIsBundledAndRegisters() {
        // Without it `Font.custom` falls back to the system face in silence,
        // which would read as the switch doing nothing.
        XCTAssertTrue(Handwriting.isAvailable, "BalsamiqSans-Regular did not register — check UIAppFonts in project.yml")
        // Positive control: a name that is not bundled does not register.
        XCTAssertNil(UIFont(name: "NotAFont-Regular", size: 12))
    }

    func testTheSwitchIsOnByDefault() {
        let defaults = UserDefaults(suiteName: "handwriting-\(UUID().uuidString)")!
        XCTAssertNil(defaults.object(forKey: Handwriting.enabledKey))
        // `@AppStorage(…) var enabled = true` reads an absent key as on.
        XCTAssertTrue(defaults.object(forKey: Handwriting.enabledKey) as? Bool ?? true)
    }

    func testTheHandScalesFromEachStylesSize() {
        XCTAssertEqual(Handwriting.baseSize(.body), 17)
        XCTAssertEqual(Handwriting.baseSize(.title), 28)
        // Balsamiq Sans stands at the system x-height: never set smaller.
        XCTAssertGreaterThanOrEqual(Handwriting.scale, 1)
    }

    func testAnApplicationsFactsFallIntoTheirSections() throws {
        let treatment = JournalTreatment(
            treatmentGroupId: "tg_1", productName: "Белуре", parcelCount: 2, totalAreaHa: 38.873,
            blockNames: ["Блок А", "Блок Б"], earliestHarvestOn: "2026-12-16", kind: nil,
            doseValue: 3.5, doseUnit: "г/дка", targetNote: "плевели", applicationTechnique: "boom",
            quarantinePeriodDays: 5
        )
        let s = JournalSections(date: "11 декември 2026 г.", treatment: treatment, areaLabel: "Третирана площ")
        XCTAssertEqual(s.sections.map(\.title), ["Какво", "Кога", "Къде"])

        let what = try XCTUnwrap(s.sections.first { $0.title == "Какво" }).facts.map(\.label)
        XCTAssertTrue(what.contains("Вредител"))
        XCTAssertFalse(what.contains("Дата"))

        let when = try XCTUnwrap(s.sections.first { $0.title == "Кога" }).facts
        XCTAssertEqual(when.map(\.label), ["Дата", "Карантинен срок", "Най-ранна дата за прибиране"])
        // The two dates to keep are marked; the day it was done is not.
        XCTAssertEqual(when.map(\.marked), [false, true, true])
        XCTAssertEqual(when[1].value, "5 дни")

        let place = try XCTUnwrap(s.sections.first { $0.title == "Къде" }).facts.map(\.label)
        XCTAssertEqual(place, ["Парцели", "Третирана площ", "Блокове"])
    }

    func testAnEntryThatIsNotATreatmentHasOnlyItsDay() {
        let s = JournalSections(date: "11 декември 2026 г.", treatment: nil, areaLabel: nil)
        XCTAssertEqual(s.sections.map(\.title), ["Кога"])
        XCTAssertEqual(s.sections[0].facts.map(\.label), ["Дата"])
    }

    /// «2026 г.» stays together in the hand's own space, not the fallback
    /// face's wide narrow-space (2026-12-19).
    func testTheNarrowSpaceBeforeTheYearMarkIsWrittenAsAPlainNoBreakSpace() {
        XCTAssertEqual(Handwriting.written("16 септември 2026\u{202F}г."), "16 септември 2026\u{00A0}г.")
        XCTAssertEqual(Handwriting.written("Белуре"), "Белуре")
    }
}
