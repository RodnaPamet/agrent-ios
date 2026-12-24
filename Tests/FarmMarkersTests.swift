import XCTest
import CoreLocation
@testable import Agrent

/// Map markers on the phone (#805; owner, 2026-12-20/21): what a hold does —
/// a marker off a ФБ, the question on one until it is answered for the visit —
/// and a removal that waits behind «Отмени» before anything is sent.
final class FarmMarkersTests: XCTestCase {
    /// What the removal sent, recorded across the `@Sendable` boundary.
    private actor Sent {
        private(set) var ids: [String] = []
        func add(_ id: String) { ids.append(id) }
    }

    /// Waits for `done`, polling, up to `limit` — never a fixed sleep: CI's
    /// runner is slower than this Mac, and a fixed 300 ms read a removal that
    /// had not finished yet as one that never would (#835's first run).
    /// The limit is only a ceiling, so it is a long one: three seconds was
    /// passed by the runner's starved main actor on 2026-12-21.
    @MainActor
    private func until(_ limit: Duration = .seconds(60), _ done: @MainActor () async -> Bool) async {
        let clock = ContinuousClock()
        let deadline = clock.now + limit
        while clock.now < deadline {
            if await done() { return }
            try? await Task.sleep(for: .milliseconds(20))
        }
    }

    private func marker(_ id: String, note: String = "") -> FarmMarkersAPI.Marker {
        FarmMarkersAPI.Marker(id: id, lat: 42.55, lon: 25.18, note: note, hasPhoto: false, createdByUserId: nil)
    }

    func testAHoldAsksOnABlockUntilAnsweredAndAddsAMarkerElsewhere() {
        XCTAssertEqual(MarkerHold.outcome(onBlock: false, mayAdd: true, remembered: nil), .addMarker,
                       "outside a ФБ a hold drops a marker directly")
        XCTAssertEqual(MarkerHold.outcome(onBlock: true, mayAdd: true, remembered: nil), .ask,
                       "on a ФБ the first hold of the visit asks")
        XCTAssertEqual(MarkerHold.outcome(onBlock: true, mayAdd: true, remembered: .marker), .addMarker)
        XCTAssertEqual(MarkerHold.outcome(onBlock: true, mayAdd: true, remembered: .block), .pickBlock)
        // Somebody who may not add markers keeps the ФБ selection as it was.
        XCTAssertEqual(MarkerHold.outcome(onBlock: true, mayAdd: false, remembered: nil), .pickBlock)
        XCTAssertEqual(MarkerHold.outcome(onBlock: false, mayAdd: false, remembered: nil), .nothing)
    }

    func testTheListDecodesAndAPinSaysWhatItIs() async throws {
        let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "map-markers", withExtension: "json"))
        let list = try await APIClient.shared.decode(try Data(contentsOf: url), as: FarmMarkersAPI.List.self)
        XCTAssertEqual(list.markers.count, 1)
        let pin = FarmMarkerAnnotation(list.markers[0])
        XCTAssertEqual(pin.coordinate.latitude, 42.552, accuracy: 0.000_001)
        XCTAssertEqual(FarmMarkerWords.spoken(list.markers[0]), "Маркер: Синтетична бележка: мокро петно")
        XCTAssertEqual(FarmMarkerWords.spoken(marker("x")), "Маркер без бележка")
    }

    /// A press after a lost answer is the same marker to the server, whose
    /// answer replaces the one a reload may have brought; the next is new.
    @MainActor
    func testALostAnswerKeepsTheKeyAndTheMarkerIsListedOnce() async throws {
        let store = FarmMarkersStore(markers: [marker("a")])
        let place = CLLocationCoordinate2D(latitude: 42.55, longitude: 25.18)
        var keys: [String] = []
        do {
            _ = try await store.add(at: place, note: "", photo: nil) { _, key in
                keys.append(key)
                throw URLError(.timedOut)
            }
            XCTFail("a timeout went through")
        } catch {}
        for _ in 0..<2 {
            _ = try await store.add(at: place, note: "", photo: nil) { _, key in
                keys.append(key)
                return self.marker("a")
            }
        }
        XCTAssertEqual(store.markers.map(\.id), ["a"])
        XCTAssertEqual(keys[0], keys[1])
        XCTAssertNotEqual(keys[1], keys[2], "a marker that was made ended its key")
    }

    /// Made, but its photo was not: «Запази» again is about the same marker.
    @MainActor
    func testAFailedPhotoKeepsTheMarkersKey() async throws {
        let store = FarmMarkersStore()
        let place = CLLocationCoordinate2D(latitude: 42.55, longitude: 25.18)
        var keys: [String] = []
        var photoFails = true
        for _ in 0..<2 {
            let said = try await store.add(at: place, note: "", photo: Data([1])) { _, key in
                keys.append(key)
                return self.marker("a")
            } attach: { _, _ in
                if photoFails { throw URLError(.timedOut) }
                return self.marker("a")
            }
            XCTAssertEqual(said == nil, !photoFails)
            photoFails = false
        }
        XCTAssertEqual(Set(keys).count, 1)
        XCTAssertEqual(store.markers.count, 1)
    }

    @MainActor
    func testUndoSendsNothingAndTheMarkerStays() async {
        let store = FarmMarkersStore(markers: [marker("a"), marker("b")], undoWindow: .milliseconds(50))
        let sent = Sent()
        store.remove(store.markers[0]) { await sent.add($0) }
        XCTAssertEqual(store.shown.map(\.id), ["b"], "hidden at once")
        store.undo()
        try? await Task.sleep(for: .milliseconds(200))
        let ids = await sent.ids
        XCTAssertEqual(ids, [], "nothing was sent")
        XCTAssertEqual(store.shown.map(\.id), ["a", "b"], "and it is back")
    }

    @MainActor
    func testARemovalIsSentWhenItsWindowCloses() async {
        let store = FarmMarkersStore(markers: [marker("a"), marker("b")], undoWindow: .milliseconds(50))
        let sent = Sent()
        store.remove(store.markers[0]) { await sent.add($0) }
        await until { store.pendingRemoval == nil }
        let ids = await sent.ids
        XCTAssertEqual(ids, ["a"])
        XCTAssertEqual(store.markers.map(\.id), ["b"])
        XCTAssertNil(store.pendingRemoval)
    }

    @MainActor
    func testARefusedRemovalBringsTheMarkerBack() async {
        struct Refused: Error {}
        let store = FarmMarkersStore(markers: [marker("a")], undoWindow: .milliseconds(50))
        store.remove(store.markers[0]) { _ in throw Refused() }
        await until { store.pendingRemoval == nil }
        XCTAssertEqual(store.shown.map(\.id), ["a"])
        XCTAssertNil(store.pendingRemoval)
    }
}
