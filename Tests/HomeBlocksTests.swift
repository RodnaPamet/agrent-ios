import XCTest
@testable import Agrent

/// P10.4: «Дом»'s two server blocks from `/dashboard/home` (agri-saas #3753).
/// Synthetic farms, crops and words only; no real conversation or person.
/// On the main actor: the arrangement tests read `DashboardPreferences`.
@MainActor
final class HomeBlocksTests: XCTestCase {
    /// The server's answer: two blocks, after #3753 dropped `prices` and
    /// `farmToday`.
    private let full = #"""
    {"generatedAt":"2026-12-21T08:00:00.000Z",
     "awaitingAnswer":{"state":"ok","truncated":true,"items":[
        {"conversationId":"dm-1","lastMessageAt":"2026-12-21T07:30:00.000Z","preview":"Здравейте, има ли още?"},
        {"conversationId":"dm-2","lastMessageAt":"2026-12-20T07:30:00.000Z","preview":null}]},
     "topThreads":{"state":"ok","items":[
        {"postId":"p-1","channelId":"c-1","channelNameBg":"Пшеница","channelNameEn":"Wheat","kind":"QUESTION",
         "body":"","replyCount":4,"createdAt":"2026-12-20T09:00:00.000Z","resolved":false}]}}
    """#

    private func decode(_ json: String) throws -> HomeBlocks {
        try JSONDecoder().decode(HomeBlocks.self, from: Data(json.utf8))
    }

    func testDecodesTheServersShape() throws {
        let home = try decode(full)
        XCTAssertEqual(home.awaitingAnswer.items.map(\.id), ["dm-1", "dm-2"])
        XCTAssertNil(home.awaitingAnswer.items[1].preview, "a deleted message has no preview")
        XCTAssertNotNil(home.awaitingAnswer.items[0].lastMessageAt)
        XCTAssertTrue(home.awaitingAnswer.truncated)
        XCTAssertEqual(home.topThreads.items.first?.channelId, "c-1")
        XCTAssertEqual(home.topThreads.items.first?.replyCount, 4)
    }

    /// A server deployed before the two were dropped still sends them; the
    /// phone decodes past them.
    func testDecodesPastTheDroppedBlocks() throws {
        let json = #"""
        {"generatedAt":"2026-12-21T08:00:00.000Z","awaitingAnswer":{"state":"ok","items":[],"truncated":false},
         "prices":{"state":"ok","missing":[],"items":[
            {"commodity":"wheat","pricePerTonne":212.5,"currency":"EUR","observedAt":"2026-12-19","source":"test-source","stale":false}]},
         "farmToday":{"state":"ok","tasks":{"dueToday":0,"overdue":0,"items":[]},
            "journal":{"state":"ok","count":0,"items":[]}},
         "topThreads":{"state":"ok","items":[]}}
        """#
        XCTAssertTrue(json.contains(#""prices""#), "positive control: the old blocks are there")
        XCTAssertEqual(try decode(json).awaitingAnswer.state, .ok)
    }

    /// The coordinator's rule: a state this build does not know is
    /// `unavailable`, never `ok`, so it can't say «nothing here».
    func testAnUnknownStateIsUnavailable() throws {
        let json = full.replacingOccurrences(of: #""topThreads":{"state":"ok""#,
                                             with: #""topThreads":{"state":"paused""#)
        XCTAssertNotEqual(json, full, "positive control: the fixture was changed")
        XCTAssertEqual(try decode(json).topThreads.state, .unavailable)
    }

    /// A block that is off or unavailable arrives with empty lists; the
    /// other still decodes. An older server's `restricted` is a state this
    /// build does not read, so `unavailable`.
    func testOffAndUnavailableBlocksDecodeBesideTheOther() throws {
        let json = #"""
        {"generatedAt":"2026-12-21T08:00:00.000Z","awaitingAnswer":{"state":"off","items":[],"truncated":false},
         "topThreads":{"state":"restricted","items":[]}}
        """#
        let home = try decode(json)
        XCTAssertEqual(home.awaitingAnswer.state, .off)
        XCTAssertEqual(home.topThreads.state, .unavailable)
    }

    /// Owner, 2026-12-22: only when there is something, hidden when empty.
    func testABlockShowsOnlyWithRows() throws {
        let home = try decode(full)
        XCTAssertTrue(home.awaitingAnswer.isShown)
        XCTAssertTrue(home.topThreads.isShown)
        XCTAssertFalse(HomeBlocks.AwaitingAnswer(state: .ok, items: [], truncated: true).isShown)
        XCTAssertFalse(HomeBlocks.TopThreads(state: .ok, items: []).isShown)
        for state in [HomeBlockState.off, .unavailable] {
            XCTAssertFalse(HomeBlocks.AwaitingAnswer(
                state: state, items: home.awaitingAnswer.items, truncated: false).isShown)
            XCTAssertFalse(HomeBlocks.TopThreads(state: state, items: home.topThreads.items).isShown)
        }
    }

    func testAPostWithNoTextIsNamed() {
        // A post with no text may be a voice note, so the words name neither.
        XCTAssertEqual(HomeBlockWords.threadNoText, "Публикация без текст")
    }

    func testThePathIsTheFarmsDashboardHome() {
        let saved = ActiveFarm.shared.farm
        defer { ActiveFarm.shared.set(saved) }
        ActiveFarm.shared.set(Farm(slug: "test-farm", name: nil))
        XCTAssertEqual(HomeBlocksAPI.path, "/api/t/test-farm/dashboard/home")
    }

    /// Only the two are this read's; «Дом» already has prices and tasks.
    func testTheTwoBlocksAreTheHomeReads() {
        XCTAssertEqual(DashboardBlock.homeBlocks, [.awaitingAnswer, .topThreads])
        XCTAssertEqual(DashboardBlock.awaitingAnswer.label, "Чакат отговор")
        XCTAssertEqual(DashboardBlock.topThreads.label, "Активни теми")
        XCTAssertTrue(DashboardBlock.homeBlocks.allSatisfy { $0.gatingModule == nil })
        // The server refuses `/dashboard/home` to a MECHANISATOR, so the
        // blocks follow «Борса», which that role is never given.
        XCTAssertTrue(DashboardBlock.homeBlocks.allSatisfy { $0.surface == .exchange })
        XCTAssertFalse(AppSurface.exchange.isOperatorAllowed)
    }

    // MARK: - Added once to a saved arrangement

    private func phone(saved blocks: [String], flags: [String]) throws -> UserDefaults {
        let suite = "home-blocks-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        addTeardownBlock { defaults.removePersistentDomain(forName: suite) }
        defaults.set(blocks, forKey: "dashboard.blocks")
        for flag in flags { defaults.set(true, forKey: flag) }
        return defaults
    }

    /// Each goes where the default has it relative to what the person kept;
    /// the rest of their order is theirs, and a later removal is kept.
    func testTheHomeBlocksAreAddedOnceToASavedArrangement() throws {
        let saved = ["tasks", "news", "weather", "grainPrice", "rainfall", "costs"]
        let defaults = try phone(saved: saved,
                                 flags: [DashboardPreferences.homeSetKey, DashboardPreferences.pricesAboveRainfallKey])
        let first = DashboardPreferences(defaults: defaults)
        let expected: [DashboardBlock] = [.tasks, .news, .awaitingAnswer, .weather, .grainPrice, .rainfall,
                                          .topThreads, .costs]
        XCTAssertEqual(first.blocks, expected)
        XCTAssertEqual(defaults.stringArray(forKey: "dashboard.blocks"), expected.map(\.rawValue),
                       "written, not only shown")
        XCTAssertTrue(defaults.bool(forKey: DashboardPreferences.homeBlocksKey))
        first.toggle(.topThreads)
        XCTAssertFalse(DashboardPreferences(defaults: defaults).isOn(.topThreads), "added back at the next launch")
    }

    func testTheHomeBlocksGoFirstWithNoAnchorAndAreNeverDoubled() {
        XCTAssertEqual(DashboardPreferences.withHomeBlocks([.journal]), [.awaitingAnswer, .topThreads, .journal])
        XCTAssertEqual(DashboardPreferences.withHomeBlocks([.topThreads, .news]), [.topThreads, .news, .awaitingAnswer])
        XCTAssertEqual(DashboardPreferences.withHomeBlocks(DashboardBlock.defaultOrder), DashboardBlock.defaultOrder)
    }
}
