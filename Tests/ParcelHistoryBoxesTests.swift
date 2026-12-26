import XCTest
@testable import Agrent

/// «История»'s boxes are named in the owner's words (2026-12-22): «Земя ·
/// Грижа · Добив», not the journal's «Къде · Какво · Кога».
final class ParcelHistoryBoxesTests: XCTestCase {
    func testTheBoxesAreLandCareAndYield() throws {
        XCTAssertEqual([ParcelHistoryCopy.land, ParcelHistoryCopy.care, ParcelHistoryCopy.yield],
                       ["Земя", "Грижа", "Добив"])
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        let source = try String(contentsOf: root.appendingPathComponent("Agrent/Locations/ParcelHistoryView.swift"),
                                encoding: .utf8)
        XCTAssertFalse(source.contains("JournalSections."), "a box is still named for the journal's questions")
        // In this order down the page.
        let places = try ["land", "care", "yield"].map { name in
            try XCTUnwrap(source.range(of: "FormListSection(ParcelHistoryCopy.\(name))"), "no «\(name)» box").lowerBound
        }
        XCTAssertEqual(places, places.sorted())
    }

    /// «Риск» is folded until its title is pressed (owner, 2026-12-26), whether
    /// or not its reading came.
    func testTheRiskStartsFolded() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        let source = try String(contentsOf: root.appendingPathComponent("Agrent/Locations/ParcelHistoryView.swift"),
                                encoding: .utf8)
        XCTAssertTrue(source.contains("@State private var riskOpen = false"))
        XCTAssertEqual(source.components(separatedBy: "FoldingTitle(\"Риск\"").count - 1, 2)
        XCTAssertFalse(source.contains("SectionTitle(\"Риск\""), "a title that does not fold")
        XCTAssertTrue(source.contains("if riskOpen { riskDetails(reading, freshness) }"))
    }
}
