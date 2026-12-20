import CoreLocation
import XCTest
@testable import Agrent

/// Selecting МЗХ physical blocks on the «Ортофотокарта» for a СЕУ pack
/// (agrent-ios #796): add, toggle, the cap, the ФБ under a search result, and
/// the body the server takes.
final class FbSelectionTests: XCTestCase {
    private func block(_ id: String, x: Double = 24.4, y: Double = 43.2, d: Double = 0.01, hole: Bool = false) -> OrthoBlock {
        var rings = [[[x, y], [x + d, y], [x + d, y + d], [x, y + d], [x, y]]]
        if hole {
            let h = d / 4
            rings.append([[x + h, y + h], [x + 3 * h, y + h], [x + 3 * h, y + 3 * h], [x + h, y + 3 * h], [x + h, y + h]])
        }
        return OrthoBlock(id: id, usage: nil, polygons: [rings])
    }

    func testHoldStartsItATapTogglesClearEmpties() {
        var s = FbSelection(block("56722-1"))
        XCTAssertEqual(s.count, 1)
        s.toggle(block("56722-2"))
        XCTAssertEqual(s.ids, ["56722-1", "56722-2"])
        s.toggle(block("56722-1"))
        XCTAssertEqual(s.ids, ["56722-2"])
        s.add(block("56722-2"))
        XCTAssertEqual(s.count, 1, "never twice")
        s.clear()
        XCTAssertTrue(s.isEmpty)
    }

    func testNeverPastTheServersCap() {
        var s = FbSelection()
        for i in 0..<(FbSelection.max + 5) { s.add(block("56722-\(i)")) }
        XCTAssertEqual(s.count, 200)
        XCTAssertTrue(s.isFull)
    }

    func testTheBlockUnderASearchResultsMiddle() {
        let b = block("56722-9", hole: true)
        XCTAssertTrue(b.contains(CLLocationCoordinate2D(latitude: 43.2009, longitude: 24.4009)))
        XCTAssertFalse(b.contains(CLLocationCoordinate2D(latitude: 43.205, longitude: 24.405)), "in the hole")
        XCTAssertFalse(b.contains(CLLocationCoordinate2D(latitude: 43.3, longitude: 24.4)))
    }

    func testTheBodyIsEachNumberAndItsOutline() throws {
        let body = ExportsAPI.BlocksBody([block("56722-1346")])
        let json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(body)) as! [String: Any]
        let first = (json["blocks"] as! [[String: Any]])[0]
        XCTAssertEqual(first["id"] as? String, "56722-1346")
        let geometry = first["geometry"] as! [String: Any]
        XCTAssertEqual(geometry["type"] as? String, "MultiPolygon")
        XCTAssertEqual(((geometry["coordinates"] as! [Any])[0] as! [Any]).count, 1, "one polygon, one ring")
        XCTAssertFalse(ExportsAPI.seuBlocksPath.contains("?"), "the selection rides in the body")
    }

    func testTheWords() {
        XCTAssertEqual(FbSelectionWords.count(1), "Избран: 1 ФБ")
        XCTAssertEqual(FbSelectionWords.count(3), "Избрани: 3 ФБ")
        XCTAssertEqual(FbSelectionWords.export, "Изтегли за СЕУ")
        // The row under the map: two buttons, the count in the first (owner, 2026-12-19).
        XCTAssertEqual(FbSelectionWords.export(3), "Изтегли за СЕУ (3)")
        XCTAssertEqual(FbSelectionWords.cancel, "Отказ")
    }
}
