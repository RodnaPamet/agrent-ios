import XCTest
@testable import Agrent

/// The orthophoto's tiles kept on the phone (owner, 2026-12-19): from memory,
/// then disk; too old is fetched again; the disk trimmed oldest-first.
final class OrthoTileCacheTests: XCTestCase {
    private func folder() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("tiles-\(UUID().uuidString)", isDirectory: true)
    }

    func testAStoredTileComesBackFromMemoryAndFromDisk() async {
        let dir = folder()
        let first = OrthoTileCache(directory: dir)
        await first.store(Data("jpeg".utf8), for: OrthoTileCache.key(z: 15, x: 1, y: 2))
        let kept = await first.tile("15-1-2")
        XCTAssertEqual(kept, Data("jpeg".utf8))
        // A new cache on the same folder — the next opening of the app.
        let later = OrthoTileCache(directory: dir)
        let fromDisk = await later.tile("15-1-2")
        XCTAssertEqual(fromDisk, Data("jpeg".utf8))
        let missing = await later.tile("15-9-9")
        XCTAssertNil(missing)
    }

    func testATileOlderThanTheMaxAgeIsFetchedAgain() async {
        let dir = folder()
        await OrthoTileCache(directory: dir).store(Data("old".utf8), for: "14-3-3")
        let farFuture = Date().addingTimeInterval(OrthoTileCache.maxAge + 60)
        let later = OrthoTileCache(directory: dir, now: { farFuture })
        let stale = await later.tile("14-3-3")
        XCTAssertNil(stale)
    }

    func testLeavingTheMapLetsTheMemoryGoAndKeepsTheDisk() async {
        let dir = folder()
        let cache = OrthoTileCache(directory: dir)
        await cache.store(Data("jpeg".utf8), for: "16-5-5")
        await cache.releaseMemory()
        let back = await cache.tile("16-5-5")
        XCTAssertEqual(back, Data("jpeg".utf8), "read again from disk")
    }

    func testTheWordsAndTheKey() {
        XCTAssertEqual(OrthoTileCache.key(z: 17, x: 73_000, y: 48_000), "17-73000-48000")
        XCTAssertEqual(ParcelMapWords.fullScreen, "Цял екран")
        XCTAssertEqual(ParcelMapWords.exitFullScreen, "Обратно в страницата")
    }
}
