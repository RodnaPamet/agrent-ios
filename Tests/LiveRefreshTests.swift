import XCTest
@testable import Agrent

/// Борса's live signal reaches its open lists (#900). Nothing here opens a
/// connection or asks a server.
@MainActor
final class LiveRefreshTests: XCTestCase {

    private final class List {
        var reads = 0
        var waits: [Duration] = []
        var clock = ContinuousClock.now
        var shown = true
        var duringRead: (@MainActor () -> Void)?
    }

    private func makeLive(_ list: List) -> LiveRefresh {
        let live = LiveRefresh(pause: { list.waits.append($0) }, now: { list.clock })
        live.refresh = {
            list.reads += 1
            let during = list.duringRead
            list.duringRead = nil
            during?()
            return list.shown
        }
        return live
    }

    func testASignalReadsTheListOnce() async {
        let list = List()
        let live = makeLive(list)
        live.ready = true
        live.signal()
        await live.pending?.value
        XCTAssertEqual(list.reads, 1)
        XCTAssertEqual(list.waits, [LiveRefresh.settle])
        XCTAssertFalse(live.owed)
        XCTAssertNil(live.pending, "nothing goes on asking")
    }

    /// The server may signal every five seconds; the list doesn't read that often.
    func testABurstIsOneReadAndTheNextWaits() async {
        let list = List()
        let live = makeLive(list)
        live.ready = true
        for _ in 0..<10 { live.signal() }
        await live.pending?.value
        XCTAssertEqual(list.reads, 1)
        list.clock += .seconds(5)
        live.signal()
        await live.pending?.value
        XCTAssertEqual(list.reads, 2)
        XCTAssertEqual(list.waits.last, LiveRefresh.spacing - .seconds(5))
    }

    /// Off screen, or with the reader further down: nothing is asked, and
    /// nothing is lost either.
    func testAListThatIsNotReadyIsReadWhenItIs() async {
        let list = List()
        let live = makeLive(list)
        live.signal()
        XCTAssertNil(live.pending)
        XCTAssertTrue(live.owed)
        live.ready = true
        await live.pending?.value
        XCTAssertEqual(list.reads, 1)
        // Control: ready again with nothing owed asks nothing.
        live.ready = false
        live.ready = true
        XCTAssertNil(live.pending)
    }

    /// A read that failed is owed, not retried in a loop.
    func testAFailedReadWaitsForTheNextSignal() async {
        let list = List()
        list.shown = false
        let live = makeLive(list)
        live.ready = true
        live.signal()
        await live.pending?.value
        XCTAssertEqual(list.reads, 1)
        XCTAssertNil(live.pending)
        XCTAssertTrue(live.owed)
    }

    /// A signal during the read may be about something the read missed.
    func testASignalDuringTheReadIsReadAfterIt() async {
        let list = List()
        let live = makeLive(list)
        live.ready = true
        list.duringRead = { live.signal() }
        live.signal()
        await live.pending?.value
        await live.pending?.value
        XCTAssertEqual(list.reads, 2)
        XCTAssertNil(live.pending)
    }

    // MARK: - What the board reads again

    private func listing(_ id: String) -> ExchangeListing {
        ExchangeListing(
            id: id, side: .sell, kind: .culture, status: .active, commodity: "wheat",
            quantityTonnes: "100", pricePerTonne: "200", priceCurrency: "EUR",
            regionCode: "BG-15", regionName: "Pleven", lat: nil, lon: nil,
            description: nil, sellerDisplayName: nil,
            createdAt: Date(timeIntervalSince1970: 0), expiresAt: nil, isOwn: false)
    }

    /// A server of two-row pages, whose cursor is the last row's id.
    private func reread(_ board: [String], lastRow: String?, pagesShown: Int, failingAt: Int? = nil)
        async -> (ExchangeListingsStore.Reread?, asked: [String?]) {
        var asked: [String?] = []
        let answer = await ExchangeListingsStore.reread(
            shown: ExchangeQuery(), lastRow: lastRow, pagesShown: pagesShown
        ) { query in
            asked.append(query.cursor)
            if asked.count == failingAt { return nil }
            let start = query.cursor.flatMap { board.firstIndex(of: $0) }.map { $0 + 1 } ?? 0
            let page = Array(board[start...].prefix(2))
            return ExchangeListingPage(rows: page.map(self.listing),
                                       nextCursor: start + 2 < board.count ? page.last : nil)
        }
        return (answer, asked)
    }

    func testOnePageIsReadAgainAsOnePage() async {
        let (answer, asked) = await reread(["new", "a", "b", "c"], lastRow: "b", pagesShown: 1)
        XCTAssertEqual(answer?.rows.map(\.id), ["new", "a"])
        XCTAssertEqual(answer?.nextCursor, "a", "«Покажи още» goes on from the new page")
        XCTAssertEqual(asked, [nil])
    }

    /// Two pages were on screen; a new offer on top and one withdrawn from
    /// the first page leave the rest as it was.
    func testThePagesShownAreKept() async {
        // Was: a b | c d, then b was withdrawn and "new" posted.
        let (answer, asked) = await reread(["new", "a", "c", "d", "e", "f"], lastRow: "d", pagesShown: 2)
        XCTAssertEqual(answer?.rows.map(\.id), ["new", "a", "c", "d"])
        XCTAssertEqual(answer?.pages, 2)
        XCTAssertEqual(asked, [nil, "a"])
    }

    /// The last row gone as well: it stops one page past, never at the end
    /// of the whole board.
    func testAWithdrawnLastRowDoesNotReadTheWholeBoard() async {
        let (answer, asked) = await reread((0..<20).map { "r\($0)" }, lastRow: "gone", pagesShown: 2)
        XCTAssertEqual(asked.count, 3)
        XCTAssertEqual(answer?.rows.count, 6)
    }

    func testHalfAListIsNoAnswer() async {
        let (answer, _) = await reread(["a", "b", "c", "d"], lastRow: "d", pagesShown: 2, failingAt: 2)
        XCTAssertNil(answer)
    }

    /// The screen listens for the board's frame, without reading its farm.
    func testTheScreenListensAndDoesNotFilterByFarm() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        let screen = try String(contentsOf: root.appending(path: "Agrent/Exchange/ExchangeView.swift"), encoding: .utf8)
        XCTAssertTrue(screen.contains("struct ExchangeView: View"), "positive control")
        XCTAssertTrue(screen.contains("(note.object as? LiveUpdates.Frame)?.kind == .listing"))
        XCTAssertTrue(screen.contains("listings.live.signal()"))
        XCTAssertTrue(screen.contains("mine.live.signal()"))
        XCTAssertFalse(screen.contains("tenantId"), "the frame's farm is a sentinel, never a filter")
    }
}
