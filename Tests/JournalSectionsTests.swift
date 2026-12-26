import SwiftUI
import XCTest
@testable import Agrent

/// An entry's facts fall into «Какво», «Кога» and «Къде», with the two dates
/// to keep set apart.
@MainActor
final class JournalSectionsTests: XCTestCase {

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
}
