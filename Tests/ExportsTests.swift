import XCTest
@testable import Agrent

/// «Файлове за СЕУ и GPS» on the phone (agrent-ios #782): the farm's and a
/// block's paths (the block in the path, never a query), the preview's
/// counts, the words, and a non-zip answer refused.
final class ExportsTests: XCTestCase {

    func testABlockIsInThePathAndNothingIsInAQuery() {
        XCTAssertTrue(ExportsAPI.previewPath(nil).hasSuffix("/agro/exports/seu/preview"))
        XCTAssertTrue(ExportsAPI.terminalPath(nil).hasSuffix("/agro/exports/terminal"))
        let block = ExportsAPI.seuPath("loc 1")
        XCTAssertTrue(block.hasSuffix("/agro/locations/loc%201/exports/seu"))
        for p in [ExportsAPI.previewPath("loc 1"), block, ExportsAPI.terminalPath("loc 1")] {
            XCTAssertFalse(p.contains("?"), p)
        }
    }

    func testThePreviewCountsWhatGoesIntoEachPack() async throws {
        let json = #"""
        {"parcels":4,"records":3,"rejected":[
          {"parcelId":"a","name":"00000-19","reason":"invalid-geometry","detail":"Self-intersection"},
          {"parcelId":"b","name":"Кръг","reason":"too-many-points","detail":"5201"}]}
        """#
        let p = try JSONDecoder().decode(SeuPreview.self, from: Data(json.utf8))
        XCTAssertEqual(p.exported, 2)
        // A parcel too large for СЕУ still goes to the terminal.
        XCTAssertEqual(p.forTerminal, 3)
        XCTAssertEqual(ExportsWords.summary(p), "2 от 4 парцела влизат във файла за СЕУ.")
        XCTAssertEqual(ExportsWords.reason(p.rejected[0]), "00000-19: очертанието е невалидно (например се самопресича)")
        XCTAssertEqual(ExportsWords.reason(p.rejected[1]), "Кръг: очертанието има над 5000 точки (5201)")
    }

    /// The file holds outlines; nothing in it stops a machine (agri-saas #4021).
    func testTheGpsFileDoesNotPromiseToStopTheMachine() {
        XCTAssertTrue(ExportsWords.gpsNotAutomatic.contains("не спира машината"))
        XCTAssertFalse(ExportsWords.gpsDescription.contains("спира"))
    }

    func testOnlyAZipIsKeptAndItIsNamedAsServed() throws {
        XCTAssertThrowsError(try ExportsAPI.keep(Data("{\"error\":\"x\"}".utf8), named: "x.zip"))
        let url = try ExportsAPI.keep(Data("PK\u{3}\u{4}rest".utf8), named: "agrent-gps-20261219.zip")
        XCTAssertEqual(url.lastPathComponent, "agrent-gps-20261219.zip")
        XCTAssertTrue(FileManager.default.fileExists(atPath: url.path))
    }
}
