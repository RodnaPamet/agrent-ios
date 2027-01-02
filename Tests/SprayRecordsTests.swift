import XCTest
@testable import Agrent

/// «Дневник (Excel)» (agri-saas #4141). Nothing here asks the server for one.
final class SprayRecordsTests: XCTestCase {
    func testInJanuaryTheYearThatEndedComesFirst() {
        func years(_ instant: String) -> (offered: [Int], first: Int) {
            SprayRecordsAPI.years(now: BgDate.parseInstant(instant)!)
        }
        XCTAssertEqual(years("2027-01-15T10:00:00.000Z").offered, [2027, 2026, 2025])
        XCTAssertEqual(years("2027-01-15T10:00:00.000Z").first, 2026)
        XCTAssertEqual(years("2027-02-01T10:00:00.000Z").first, 2027)
        // Already the new year on the farm's clock.
        XCTAssertEqual(years("2026-12-31T22:30:00.000Z").offered.first, 2027)
    }

    func testTheFileIsTheSameYearInTheServersFormat() {
        XCTAssertTrue(SprayRecordsAPI.path(2026).hasSuffix("/reports/spray-records?year=2026"))
        XCTAssertTrue(SprayRecordsAPI.filePath(2026).hasSuffix("/reports/spray-records?year=2026&format=csv"))
    }

    func testAPageThatIsNotTheFileIsRefused() throws {
        let file = Data("\u{FEFF}Дата;Препарат".utf8)
        XCTAssertEqual(try SprayRecordsAPI.checked(file), file, "positive control")
        XCTAssertThrowsError(try SprayRecordsAPI.checked(Data("<html>".utf8)))
    }

    func testWhatIsMissingIsNamed() {
        let record = SprayRecordsAPI.Incomplete(day: "2026-12-11", productName: "Препарат", field: "Блок / 1",
                                                missing: ["registrationNo", "crop", "later"])
        XCTAssertEqual(SprayRecordsWords.missing(record), "Липсва: разрешение №, култура")
        let percent = SprayRecordsAPI.Incomplete(day: "2026-12-11", productName: "Препарат", field: nil, missing: ["dosePerHa"])
        XCTAssertEqual(SprayRecordsWords.missing(percent), "Липсва: доза на хектар")
        XCTAssertTrue(SprayRecordsWords.which(record).hasSuffix(", Препарат, Блок / 1"))
        XCTAssertFalse(SprayRecordsWords.which(record).contains("2026-12-11"), "the day is written in Bulgarian")
        let unknown = SprayRecordsAPI.Incomplete(day: "2026-12-11", productName: "Препарат", field: nil, missing: ["later"])
        XCTAssertEqual(SprayRecordsWords.missing(unknown), "Проверете записа.")
        XCTAssertEqual(SprayRecordsWords.count(0), "Няма записани пръскания за тази година.")
        XCTAssertEqual(SprayRecordsWords.count(1), "1 запис")
    }

    /// «Изтегли Excel» of one spraying: the file to share, or why there is none.
    @MainActor
    func testOneSprayingsFileIsSharedOrItsFailureSaid() async {
        XCTAssertTrue(SprayRecordsAPI.treatmentPath("tg 1").hasSuffix("/journal/treatments/tg%201/spray-record"))
        let url = URL(fileURLWithPath: "/tmp/dnevnik-2026-12-11.csv")
        let good = TreatmentSpreadsheet { _ in url }
        await good.download("tg")
        XCTAssertEqual(good.shared?.url, url)
        XCTAssertNil(good.failure)
        let bad = TreatmentSpreadsheet { _ in throw SprayRecordsAPI.Failure.notAFile }
        await bad.download("tg")
        XCTAssertNil(bad.shared)
        XCTAssertEqual(bad.failure, SprayRecordsWords.notAFile)
        XCTAssertFalse(bad.downloading)
    }
}
