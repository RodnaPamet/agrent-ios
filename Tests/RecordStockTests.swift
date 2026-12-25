import XCTest
@testable import Agrent

/// What the store did for a diary record (#906), as the treatment's own read
/// sends it.
final class RecordStockTests: XCTestCase {
    private func progress(_ stock: String) async throws -> TreatmentProgress {
        let json = #"{"treatmentGroupId":"g","parcelCount":1,"completedCount":1,"taskIds":[],"occurredOn":null,"complete":true,"stock":"#
        return try await APIClient.shared.decode(Data((json + stock + "}").utf8), as: TreatmentProgress.self)
    }

    private func stock(_ status: String, shortBy: String = "null", lots: String = "[]") async throws -> RecordStock {
        let unit = #"{"key":"l","symbol":"L"}"#
        let json = #"{"status":"\#(status)","used":{"quantity":4,"unit":\#(unit)},"lots":\#(lots),"shortBy":\#(shortBy)}"#
        let read = try await progress(json)
        return try XCTUnwrap(read.stock)
    }

    func testItSaysWhatCameOffWhichLot() async throws {
        let stock = try await stock("DEDUCTED", lots: #"""
        [{"lotId":"a","lotCode":"2026-05-04 · 1","quantity":3.5,"unit":{"key":"l","symbol":"L"},"priced":false}]
        """#)
        XCTAssertEqual(stock.taken, ["3,5\(StockText.space)л от партида 2026-05-04 · 1"])
        XCTAssertNil(stock.problem)
        XCTAssertTrue(stock.hasUnpricedLot)
    }

    func testEveryReasonIsSaidInBulgarian() async throws {
        for status in ["SHORT", "NO_STOCK", "UNIT_MISMATCH", "NO_QUANTITY", "FAILED", "BEFORE_START"] {
            let problem = try await stock(status, shortBy: "2").problem
            XCTAssertTrue(UserMessage.isBulgarianSentence(try XCTUnwrap(problem)), status)
        }
        let short = try await stock("SHORT", shortBy: "2").problem
        XCTAssertTrue(try XCTUnwrap(short).contains("2\(StockText.space)л"))
    }

    /// Nothing for a farm that does not deduct, a word from a newer server, or
    /// a record the store has no part in.
    func testThereIsNoSectionWithNothingToSay() async throws {
        for status in ["DIARY_OFF", "MODULE_OFF", "SOMETHING_NEW"] {
            let quiet = try await stock(status)
            XCTAssertFalse(quiet.saysSomething, status)
        }
        let none = try await progress("null")
        XCTAssertNil(none.stock)
    }
}
