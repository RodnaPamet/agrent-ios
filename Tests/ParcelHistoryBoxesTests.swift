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
}
