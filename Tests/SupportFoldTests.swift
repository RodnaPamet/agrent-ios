import XCTest
@testable import Agrent

/// «Субсидии» in the calculator (owner, 2026-12-26): the server's sums, folded
/// at first, and why the second payment is for less land than the crop has.
final class SupportFoldTests: XCTestCase {
    private func payload() async throws -> CalculatorPayload {
        let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "calculator-sample", withExtension: "json"))
        return try await APIClient.shared.decode(Data(contentsOf: url), as: CalculatorPayload.self)
    }

    func testEachCropFindsItsOwnSum() async throws {
        let answer = try await payload()
        let support = try XCTUnwrap(answer.support)
        let wheat = try XCTUnwrap(support.crop("WHEAT"))
        XCTAssertEqual(wheat.lines.map(\.scheme), ["opdu", "dp-opdu"])
        XCTAssertEqual(wheat.amount, 2752.31, accuracy: 0.001)
        XCTAssertEqual(wheat.lines.reduce(0) { $0 + $1.amount }, wheat.amount, accuracy: 0.001)
        XCTAssertEqual(support.crops.reduce(0) { $0 + $1.amount }, support.amount, accuracy: 0.001)
        XCTAssertNil(support.crop("barley"))
    }

    /// A server from before agri-saas #3996 sends none, and the page still reads.
    func testAnOlderServersAnswerStillReads() async throws {
        let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "calculator-sample", withExtension: "json"))
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        XCTAssertNotNil(json.removeValue(forKey: "support"))
        let old = try await APIClient.shared.decode(JSONSerialization.data(withJSONObject: json), as: CalculatorPayload.self)
        XCTAssertNil(old.support)
        XCTAssertEqual(old.rows.count, 2)
    }

    func testAShareOfTheFirstThreeHundredDecaresIsExplained() throws {
        let line = FarmSupport.Line(scheme: "dp-opdu", label: .init(bg: "Преразпределително"), campaign: 2025,
                                    amount: 1114.92, areaDca: 92.36, perDaEurCents: 1207, converted: false,
                                    note: .init(bg: "Само за първите 30 ха (300 дка)."))
        let shared = SupportWords.explained(line, landDca: 444.78)
        XCTAssertEqual(shared, "92,36 дка по 12,07 EUR на дка, по МЗХ (2025). Само за първите 30 ха (300 дка). \(SupportWords.sharedByArea)")
        XCTAssertFalse(SupportWords.explained(line, landDca: 92.36).contains(SupportWords.sharedByArea))
    }

    /// A parcel under 1 дка is left out by the server: the 300 дка have
    /// nothing to do with it, and the sentence about them would be untrue.
    func testLandLeftOutForSmallParcelsIsNotCalledShared() throws {
        let json = """
        {"scheme":"protein","label":{"bg":"Протеинови култури"},"campaign":2025,"amount":131.9,"areaDca":10,
         "shared":false,"smallParcelsDca":0.5,"perDaEurCents":1319,"converted":false,"note":null}
        """
        let line = try JSONDecoder().decode(FarmSupport.Line.self, from: Data(json.utf8))
        XCTAssertEqual(SupportWords.explained(line, landDca: 10.5),
                       "10 дка по 13,19 EUR на дка, по МЗХ (2025). Без 0,5 дка в парцели под 1 дка.")
    }

    func testTheRowStartsFoldedAndMultipliesNothing() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        let fold = try String(contentsOf: root.appendingPathComponent("Agrent/Calculator/SupportFold.swift"), encoding: .utf8)
        XCTAssertTrue(fold.contains("@State private var open = false"))
        XCTAssertFalse(fold.contains("Cents) *") || fold.contains("areaDca *"), "the sums are the server's")
        let page = try String(contentsOf: root.appendingPathComponent("Agrent/Calculator/CalculatorView.swift"), encoding: .utf8)
        XCTAssertTrue(page.contains("SupportFold(crop: crop"))
    }

    /// The farm's own line about them is behind «ⓘ» (owner, 2026-12-31).
    func testTheFarmsSubsidiesAreBehindTheMark() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        let page = try String(contentsOf: root.appendingPathComponent("Agrent/Calculator/CalculatorView.swift"), encoding: .utf8)
        XCTAssertTrue(page.contains("NetWorthRow(title:"))
        XCTAssertFalse(page.contains("SupportWords.inTotal("), "the sentence stands open on the page")
        let row = try String(contentsOf: root.appendingPathComponent("Agrent/Calculator/SupportFold.swift"), encoding: .utf8)
        XCTAssertTrue(row.contains("if open, let support { Explanation(lines: [SupportWords.inTotal(support)]) }"))
    }
}
