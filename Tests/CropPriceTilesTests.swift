import XCTest
@testable import Agrent

/// «Цени» on «Дом»: every crop's tile, every time (owner, 2026-12-25: «prices
/// sometimes appear all 4, sometimes only 2»).
@MainActor
final class CropPriceTilesTests: XCTestCase {
    private func totals(_ json: String) async throws -> ParcelsByCropAPI.CropTotals {
        try await ParcelsByCropAPI.decodeTotals(from: Data(json.utf8))
    }

    private func tile(_ crop: ChartableCommodity) -> CropPriceTile {
        CropPriceTile(commodity: crop, state: .loading)
    }

    func testTheTilesStandTwoByTwoAndNoneIsLeftOut() {
        let crops: [ChartableCommodity] = [.maize, .wheat, .sunflower, .barley]
        for count in 0...crops.count {
            let rows = CropPriceTiles.rows(crops.prefix(count).map(tile))
            XCTAssertEqual(rows.flatMap { $0 }.map(\.commodity), Array(crops.prefix(count)))
            XCTAssertEqual(rows.count, (count + 1) / 2)
            XCTAssertTrue(rows.allSatisfy { (1...2).contains($0.count) })
        }
    }

    func testTheLargestCropsLeadUpToFour() async throws {
        let farm = try await totals(#"""
        {"crops":[{"cropType":"Barley","parcelCount":1,"areaHaTotal":4},
                  {"cropType":"Wheat","parcelCount":1,"areaHaTotal":30},
                  {"cropType":"Sunflower","parcelCount":1,"areaHaTotal":20}]}
        """#)
        XCTAssertEqual(DashboardStore.tileCrops(farm, shown: []), [.wheat, .sunflower, .barley])
    }

    /// A refresh without signal keeps the tiles; it does not leave wheat alone.
    func testCropsThatCouldNotBeReadLeaveTheTilesAsTheyAre() async throws {
        XCTAssertEqual(DashboardStore.tileCrops(nil, shown: [.maize, .barley]), [.maize, .barley])
        XCTAssertEqual(DashboardStore.tileCrops(nil, shown: []), [.wheat])
        // Read, and the farm has none: wheat, whatever was there before.
        let none = try await totals(#"{"crops":[]}"#)
        XCTAssertEqual(DashboardStore.tileCrops(none, shown: [.maize, .barley]), [.wheat])
    }

    /// A lazy grid in a row of «Дом»'s list drew two of its four tiles. Lazy
    /// containers have no hook a unit test can ask, so this reads the source.
    func testNothingOnTheHomeScreenIsDrawnLazily() throws {
        let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Agrent/Dashboard")
        let files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "swift" }
        let lazy = try NSRegularExpression(pattern: #"\bLazy[VH](Grid|Stack)\s*[({]"#)
        func count(_ text: String) -> Int {
            lazy.numberOfMatches(in: text, range: NSRange(text.startIndex..., in: text))
        }
        // Positive controls: the matcher sees one, and the folder was read.
        XCTAssertEqual(count("LazyVGrid(columns: columns) {"), 1)
        XCTAssertTrue(files.contains { $0.lastPathComponent == "DashboardGlance.swift" })
        for file in files {
            XCTAssertEqual(count(try String(contentsOf: file, encoding: .utf8)), 0,
                           "\(file.lastPathComponent): a lazy container in a List's row can leave cells undrawn")
        }
    }
}
