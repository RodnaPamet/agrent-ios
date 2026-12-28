import XCTest
@testable import Agrent

/// A crop's expected yield, entered in the calculator (agri-saas #4085).
@MainActor
final class ExpectedYieldTests: XCTestCase {
    func testWhatIsTyped() {
        XCTAssertEqual(ExpectedYield.typed("550"), .success(550))
        XCTAssertEqual(ExpectedYield.typed("550,5"), .success(550.5))
        XCTAssertEqual(ExpectedYield.typed(" 1 200 "), .success(1200))
        XCTAssertEqual(ExpectedYield.typed(""), .success(nil), "an empty field clears the number")
        for text in ["0", "-5", "много", "20001", "5,5,5", "inf", "nan"] {
            XCTAssertEqual(ExpectedYield.typed(text), .failure(ExpectedYield.Problem()), text)
        }
        XCTAssertTrue(UserMessage.isBulgarianSentence(ExpectedYield.Problem().text))
    }

    /// The number shown is one the field takes back as it is.
    func testTheSavedNumberComesBackUnchanged() {
        for value in [500, 550.5, 1234.25, 12_345] {
            XCTAssertEqual(ExpectedYield.typed(Num.text(value)), .success(value), Num.text(value))
        }
    }

    /// Clearing is said, never left out: the server refuses a missing field.
    func testClearingSendsNull() throws {
        let sent = try JSONEncoder().encode(ExpectedYieldAPI.Change(commodity: "wheat", kgPerDca: nil))
        let body = try XCTUnwrap(JSONSerialization.jsonObject(with: sent) as? [String: Any])
        XCTAssertEqual(body["commodity"] as? String, "wheat")
        XCTAssertTrue(body["kgPerDca"] is NSNull)
    }

    func testAServerBeforeItTakesNone() async throws {
        let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "calculator-sample", withExtension: "json"))
        let data = try Data(contentsOf: url)
        let now = try await CalculatorAPI.decode(from: data)
        XCTAssertEqual(now.harvestYear, 2026)
        XCTAssertEqual(now.rows.map(\.farmYieldKgPerDca), [500, nil])
        var older = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        older["harvestYear"] = nil
        older["rows"] = (older["rows"] as? [[String: Any]])?.map { $0.filter { $0.key != "farmYieldKgPerDca" } }
        let before = try await CalculatorAPI.decode(from: JSONSerialization.data(withJSONObject: older))
        XCTAssertNil(before.harvestYear)
        XCTAssertNil(before.rows[0].farmYieldKgPerDca)
    }
}
