import XCTest
@testable import Agrent

/// «Калкулатор»'s boxes are a farm budget's (owner, 2026-12-21, #844:
/// financial sections, not «Какво · Колко · Кога»): what the crops bring in,
/// what they cost, what is left.
final class CalculatorBoxesTests: XCTestCase {
    func testTheBoxesAreIncomeCostsAndResult() throws {
        XCTAssertEqual([CalculatorWords.income, CalculatorWords.costs, CalculatorWords.result],
                       ["Приходи", "Разходи", "Резултат"])
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        let source = try String(contentsOf: root.appendingPathComponent("Agrent/Calculator/CalculatorView.swift"),
                                encoding: .utf8)
        XCTAssertFalse(source.contains("JournalSections."), "a box is still named for the journal's questions")
        XCTAssertFalse(source.contains("\"Колко\""), "«Колко» is still a box")
        // Positive control: the three boxes are on the page.
        for word in ["CalculatorWords.income", "CalculatorWords.costs", "CalculatorWords.result"] {
            XCTAssertTrue(source.contains("FormListSection(\(word))"), "no «\(word)» box")
        }
    }
}
