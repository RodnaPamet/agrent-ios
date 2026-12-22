import XCTest
@testable import Agrent

/// P10.4: «Начало»'s four blocks from `/dashboard/home` (agri-saas #3753).
/// Synthetic farms, crops and words only; no real conversation or person.
final class HomeBlocksTests: XCTestCase {
    private let full = #"""
    {"today":"2026-12-21","generatedAt":"2026-12-21T08:00:00.000Z",
     "awaitingAnswer":{"state":"ok","truncated":true,"items":[
        {"conversationId":"dm-1","lastMessageAt":"2026-12-21T07:30:00.000Z","preview":"Здравейте, има ли още?"},
        {"conversationId":"dm-2","lastMessageAt":"2026-12-20T07:30:00.000Z","preview":null}]},
     "prices":{"state":"ok","missing":["sunflower"],"items":[
        {"commodity":"wheat","pricePerTonne":212.5,"currency":"EUR","observedAt":"2026-12-19","source":"test-source","stale":false},
        {"commodity":"maize","pricePerTonne":190,"currency":"EUR","observedAt":"2026-11-01","source":"test-source","stale":true}]},
     "farmToday":{"state":"ok",
        "tasks":{"dueToday":1,"overdue":1,"items":[
            {"id":"t-1","title":"Пръскане","status":"OPEN","dueAt":"2026-12-20T10:00:00.000Z","overdue":true},
            {"id":"t-2","title":"Оран","status":"IN_PROGRESS","dueAt":"2026-12-21T10:00:00.000Z","overdue":false}]},
        "journal":{"state":"ok","count":2,"items":[]}},
     "topThreads":{"state":"ok","items":[
        {"postId":"p-1","channelId":"c-1","channelNameBg":"Пшеница","channelNameEn":"Wheat","kind":"QUESTION",
         "body":"","replyCount":4,"createdAt":"2026-12-20T09:00:00.000Z","resolved":false}]}}
    """#

    private func decode(_ json: String) throws -> HomeBlocks {
        try JSONDecoder().decode(HomeBlocks.self, from: Data(json.utf8))
    }

    func testDecodesTheServersShape() throws {
        let home = try decode(full)
        XCTAssertEqual(home.today, "2026-12-21")
        XCTAssertEqual(home.awaitingAnswer.items.map(\.id), ["dm-1", "dm-2"])
        XCTAssertNil(home.awaitingAnswer.items[1].preview, "a deleted message has no preview")
        XCTAssertNotNil(home.awaitingAnswer.items[0].lastMessageAt)
        XCTAssertTrue(home.awaitingAnswer.truncated)
        XCTAssertEqual(home.prices.items.map(\.commodity), ["wheat", "maize"])
        XCTAssertEqual(home.prices.items[1].stale, true)
        XCTAssertNotNil(home.prices.items[0].observedDay)
        XCTAssertEqual(home.prices.missing, ["sunflower"])
        XCTAssertEqual(home.farmToday.tasks.items.map(\.overdue), [true, false])
        XCTAssertEqual(home.farmToday.tasks.items[1].status, .inProgress)
        XCTAssertEqual(home.farmToday.journal, .init(state: .ok, count: 2))
        XCTAssertEqual(home.topThreads.items.first?.channelId, "c-1")
    }

    /// The coordinator's rule: a state this build does not know is
    /// `unavailable`, never `ok`, so it can't say «nothing here».
    func testAnUnknownStateIsUnavailable() throws {
        let json = full.replacingOccurrences(of: #""topThreads":{"state":"ok""#,
                                             with: #""topThreads":{"state":"paused""#)
        XCTAssertNotEqual(json, full, "positive control: the fixture was changed")
        XCTAssertEqual(try decode(json).topThreads.state, .unavailable)
    }

    /// A block that is off or restricted arrives with empty lists; the rest
    /// still decode.
    func testOffAndRestrictedBlocksDecodeBesideTheOthers() throws {
        let json = #"""
        {"today":"2026-12-21","generatedAt":"2026-12-21T08:00:00.000Z",
         "awaitingAnswer":{"state":"off","items":[],"truncated":false},
         "prices":{"state":"restricted","items":[],"missing":[]},
         "farmToday":{"state":"unavailable","tasks":{"dueToday":0,"overdue":0,"items":[]},
                      "journal":{"state":"unavailable","count":0,"items":[]}},
         "topThreads":{"state":"ok","items":[]}}
        """#
        let home = try decode(json)
        XCTAssertEqual(home.awaitingAnswer.state, .off)
        XCTAssertEqual(home.prices.state, .restricted)
        XCTAssertEqual(home.farmToday.state, .unavailable)
        XCTAssertEqual(home.topThreads.state, .ok)
        XCTAssertTrue(home.topThreads.items.isEmpty)
    }

    func testEachStateSaysWhatItIs() {
        XCTAssertNil(HomeBlockWords.notice(for: .ok))
        XCTAssertNil(HomeBlockWords.notice(for: .off))
        XCTAssertEqual(HomeBlockWords.notice(for: .restricted), HomeBlockWords.restricted)
        XCTAssertEqual(HomeBlockWords.notice(for: .unavailable), HomeBlockWords.unavailable)
    }

    func testThePriceIsPrintedAndSpokenInBulgarian() throws {
        let wheat = try XCTUnwrap(try decode(full).prices.items.first)
        XCTAssertEqual(HomeBlockWords.price(wheat), "212,50 EUR/т")
        XCTAssertEqual(HomeBlockWords.spokenPrice(wheat), "212,50 евро на тон")
    }

    func testThePathIsTheFarmsDashboardHome() {
        let saved = ActiveFarm.shared.farm
        defer { ActiveFarm.shared.set(saved) }
        ActiveFarm.shared.set(Farm(slug: "test-farm", name: nil))
        XCTAssertEqual(HomeBlocksAPI.path, "/api/t/test-farm/dashboard/home")
    }

    /// The four are one read's, and only theirs.
    func testTheFourBlocksAreTheHomeReads() {
        XCTAssertEqual(DashboardBlock.homeBlocks, [.awaitingAnswer, .todayPrices, .farmToday, .topThreads])
        XCTAssertEqual(DashboardBlock.todayPrices.label, "Цени на зърното")
        XCTAssertTrue(DashboardBlock.homeBlocks.allSatisfy { $0.gatingModule == nil && $0.surface == nil })
    }
}
