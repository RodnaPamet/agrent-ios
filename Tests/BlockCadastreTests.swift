import XCTest
@testable import Agrent

// #747 (owner, 2026-12-08): any ФБ on the orthophoto map lists its имоти, and
// a block's parcels retry once on a timeout. Synthetic numbers only.

@MainActor
final class ParcelsRetryTests: XCTestCase {

    private final class Reads {
        var count = 0
    }

    private let loaded = LoadState<ParcelsResponse>.loaded(
        ParcelsResponse(locationId: "loc_a", bounds: nil, parcels: []), .fresh)

    /// A timeout with nothing cached is held back and the read tried once
    /// more; the list it brings is what the screen shows.
    func testATimeoutIsRetriedOnceQuietly() async {
        let reads = Reads()
        var seen: [LoadState<ParcelsResponse>] = []
        let loaded = self.loaded
        let store = ParcelsStore(locationID: "loc_a", read: { _, publish in
            reads.count += 1
            publish(reads.count == 1 ? .failed(ParcelsStore.timedOut) : loaded)
        }, retryPause: .zero)
        let watch = Task { @MainActor in
            for _ in 0..<50 { seen.append(store.state); await Task.yield() }
        }
        await store.load()
        watch.cancel()
        XCTAssertEqual(reads.count, 2)
        XCTAssertEqual(store.state, loaded)
        XCTAssertFalse(seen.contains(.failed(ParcelsStore.timedOut)), "the first timeout is never said")
    }

    /// Twice timed out: said, after the one retry.
    func testASecondTimeoutIsSaid() async {
        let reads = Reads()
        let store = ParcelsStore(locationID: "loc_a", read: { _, publish in
            reads.count += 1
            publish(.failed(ParcelsStore.timedOut))
        }, retryPause: .zero)
        await store.load()
        XCTAssertEqual(reads.count, 2)
        XCTAssertEqual(store.state, .failed(ParcelsStore.timedOut))
    }

    /// Any other failure is said at once: a retry would only delay it.
    func testAnotherFailureIsSaidAtOnce() async {
        let reads = Reads()
        let store = ParcelsStore(locationID: "loc_a", read: { _, publish in
            reads.count += 1
            publish(.failed("Няма интернет връзка."))
        }, retryPause: .zero)
        await store.load()
        XCTAssertEqual(reads.count, 1)
        XCTAssertEqual(store.state, .failed("Няма интернет връзка."))
    }

    /// The timeout's words are the ones every read uses.
    func testTheTimeoutIsUserMessagesOwn() {
        XCTAssertEqual(ParcelsStore.timedOut, UserMessage.text(for: URLError(.timedOut)))
        XCTAssertFalse(ParcelsStore.timedOut.isEmpty)
    }
}

final class BlockCadastreContractTests: XCTestCase {

    func testThePathIsTheFarms() {
        XCTAssertTrue(CadastreAPI.withinPath.hasSuffix("/cadastre/parcels/within"))
    }

    /// The ФБ's outline goes as МЗХ sent it, a MultiPolygon, with its number.
    func testTheBodyCarriesTheOutlineAndTheNumber() throws {
        let block = OrthoBlock(id: "00000-136", usage: nil, polygons: [[[
            [25.11, 42.51], [25.12, 42.51], [25.12, 42.52], [25.11, 42.51],
        ]]])
        let body = try JSONSerialization.jsonObject(with: try JSONEncoder().encode(CadastreAPI.WithinBody(block: block)))
            as? [String: Any]
        XCTAssertEqual(body?["block"] as? String, "00000-136")
        let geometry = body?["geometry"] as? [String: Any]
        XCTAssertEqual(geometry?["type"] as? String, "MultiPolygon")
        XCTAssertEqual((geometry?["coordinates"] as? [[[[Double]]]])?.first?.first?.count, 4)
    }

    func testTheScreenIsNamedForTheBlock() {
        XCTAssertEqual(FieldCadastreWords.blockName("00000-136"), "ФБ 00000-136")
    }
}
