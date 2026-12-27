import XCTest
@testable import Agrent

/// An open listing after a live signal, and what a gap in the stream does
/// (#900). Nothing here reaches the server.
@MainActor
final class ListingLiveTests: XCTestCase {
    private func listing(_ status: ExchangeListingStatus = .active, price: String? = "210", edit: ExchangeListingEdit? = nil) -> ExchangeListing {
        var made = ExchangeListing(
            id: "l1", side: .sell, kind: .culture, status: status, commodity: "wheat", quantityTonnes: "50",
            pricePerTonne: price, priceCurrency: "EUR", regionCode: nil, regionName: nil, lat: nil, lon: nil,
            description: nil, sellerDisplayName: nil, createdAt: .distantPast, expiresAt: nil, isOwn: false)
        made.edit = edit
        return made
    }

    private func current(_ read: @escaping @MainActor (String) async throws -> ExchangeListing) -> ListingLive {
        let made = ListingLive(live: LiveRefresh(pause: { _ in }), read: read)
        made.live.ready = true
        return made
    }

    func testASignalBringsTheNewPriceAndStatus() async {
        let current = current { _ in self.listing(.fulfilled, price: "215") }
        current.live.refresh = { await current.reread(self.listing()) }
        XCTAssertNil(current.latest)
        current.live.signal()
        await current.live.pending?.value
        XCTAssertEqual(current.latest?.pricePerTonne, "215")
        XCTAssertEqual(current.latest?.status, .fulfilled)
        XCTAssertFalse(current.isGone)
    }

    /// It is said, and what was read stays.
    func testAListingNoLongerShownSaysSo() async {
        let current = current { _ in throw APIClient.APIError.http(status: 404, code: "LISTING_NOT_FOUND", message: nil, params: nil) }
        let shown = await current.reread(listing())
        XCTAssertTrue(shown)
        XCTAssertTrue(current.isGone)
        XCTAssertNil(current.latest)
    }

    func testNoSignalKeepsItOwedAndSaysNothing() async {
        let current = current { _ in throw URLError(.notConnectedToInternet) }
        let shown = await current.reread(listing())
        XCTAssertFalse(shown)
        XCTAssertFalse(current.isGone)
    }

    /// An answer that comes while the person has begun an edit changes nothing
    /// under them.
    func testNothingChangesUnderAnEdit() async {
        var made: ListingLive?
        let current = current { _ in made?.live.ready = false; return self.listing(.withdrawn) }
        made = current
        let shown = await current.reread(listing())
        XCTAssertFalse(shown)
        XCTAssertNil(current.latest)
    }

    // MARK: - A gap in the stream

    func testOnlyASecondOpeningSaysThatBorsaMayHaveChanged() async {
        let updates = LiveUpdates()
        var heard: [LiveUpdates.Frame.Kind] = []
        let token = NotificationCenter.default.addObserver(forName: LiveUpdates.frameNotification, object: nil, queue: nil) { note in
            let kind = (note.object as? LiveUpdates.Frame)?.kind
            MainActor.assumeIsolated { if let kind { heard.append(kind) } }
        }
        defer { NotificationCenter.default.removeObserver(token) }
        updates.opened()
        XCTAssertEqual(heard, [], "nothing was missed yet")
        updates.opened()
        XCTAssertEqual(heard, [.listing])
        updates.reset()
        updates.opened()
        XCTAssertEqual(heard, [.listing], "another person's session begins anew")
    }
}
