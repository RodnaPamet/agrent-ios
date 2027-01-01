import XCTest
@testable import Agrent

/// «Известия» (#471): the list as the server sends it, the unread count and
/// marking one read, where a notification leads, and where the surface lives.
final class NotificationsTests: XCTestCase {

    private nonisolated static func fixture() throws -> Data {
        try Data(contentsOf: XCTUnwrap(Bundle(for: NotificationsTests.self)
            .url(forResource: "notifications-list", withExtension: "json")))
    }

    func testThePathsHaveNoQuery() {
        XCTAssertTrue(NotificationsAPI.listPath.hasSuffix("/notifications"))
        XCTAssertTrue(NotificationsAPI.readPath("n 1").hasSuffix("/notifications/n%201"))
        XCTAssertFalse(NotificationsAPI.listPath.contains("?"))
        XCTAssertTrue(NotificationsAPI.listPath.hasPrefix(FarmPath.root))
    }

    /// A bare array; a row without an id is dropped, an odd field costs the
    /// field, and a title is never empty.
    func testTheListDecodes() async throws {
        let items = try await NotificationsAPI.decodeList(from: Self.fixture())
        XCTAssertEqual(items.map(\.id), ["ntf_fixture_task", "ntf_fixture_exchange", "ntf_fixture_lease"])
        XCTAssertEqual(items.filter { !$0.read }.count, 2)
        XCTAssertEqual(items[0].link(inFarm: "agrent"), .task(farm: "agrent", id: "tsk_fixture_2"))
        XCTAssertEqual(items[1].link(inFarm: "agrent"), .thread(farm: "agrent", id: "thr_synthetic_1"))
        XCTAssertNil(items[2].link(inFarm: "agrent"), "no link: the row is only marked read")

        let odd = #"[{"title":"без id"},{"id":"x","read":"yes","title":"  "}]"#
        let rows = try await NotificationsAPI.decodeList(from: Data(odd.utf8))
        XCTAssertEqual(rows.map(\.id), ["x"])
        XCTAssertFalse(rows[0].read, "an odd `read` reads as unread, never as the reason the list fails")
        XCTAssertEqual(rows[0].title, "Известие")
    }

    /// agri-saas #2512's third shape (#488): an absolute https address a
    /// farm's automation rule wrote opens in Safari's view; one on this app's
    /// own server opens the screen its path names; anything else opens
    /// nothing.
    func testAnAddressOutsideTheAppIsAWebPage() {
        func row(_ link: String?) -> AppNotification {
            AppNotification(id: "n", type: nil, title: "Известие", message: nil, linkUrl: link, read: false, createdAt: nil)
        }
        let document = row("https://docs.example.org/fixture/report.pdf?v=2")
        XCTAssertNil(document.link(inFarm: "agrent"))
        XCTAssertEqual(document.webPage(inFarm: "agrent")?.absoluteString, "https://docs.example.org/fixture/report.pdf?v=2")

        let own = row("https://app.agrent.bg/t/agrent/farm-tasks/tsk_fixture_2")
        XCTAssertEqual(own.link(inFarm: "agrent"), .task(farm: "agrent", id: "tsk_fixture_2"))
        XCTAssertNil(own.webPage(inFarm: "agrent"), "a screen the app shows is never the web's")
        XCTAssertEqual(row("HTTPS://APP.AGRENT.BG/t/agrent/locations/loc_1").link(inFarm: nil),
                       .location(farm: "agrent", id: "loc_1"))
        XCTAssertEqual(row("https://app.agrent.bg/t/agrent/settings").webPage(inFarm: "agrent")?.host,
                       "app.agrent.bg", "a web page of the app's own server the phone has no screen for")

        for refused in ["http://docs.example.org/report.pdf", "javascript:alert(1)", "bg.agrent.app://x",
                        "mailto:fixture@example.org", "https://app.agrent.bg@docs.example.org/x",
                        "https:///no-host", "//docs.example.org/x", "", "не е адрес"] {
            XCTAssertNil(row(refused).webPage(inFarm: "agrent"), refused)
        }
        XCTAssertNil(row("https://app.agrent.bg:8443/t/agrent/farm-tasks/t").link(inFarm: "agrent"),
                     "another port is not this app's server")
        XCTAssertNil(row(nil).webPage(inFarm: "agrent"))
    }

    /// Opened: read on the phone at once and told to the server; a refusal
    /// reads the list again, whose answer stands.
    @MainActor
    func testMarkingReadAndARefusal() async throws {
        let items = try await NotificationsAPI.decodeList(from: Self.fixture())
        @MainActor final class Calls { var reads = 0; var marked: [String] = []; var refuse = false }
        let calls = Calls()
        let store = NotificationsStore(
            read: { await MainActor.run { calls.reads += 1 }; return items },
            markRead: { id in
                try await MainActor.run {
                    calls.marked.append(id)
                    if calls.refuse { throw URLError(.notConnectedToInternet) }
                }
            },
            openFarm: { "agrent" })
        await store.refresh()
        XCTAssertEqual(store.unreadCount, 2)
        await store.markRead(items[0])
        XCTAssertEqual(store.unreadCount, 1)
        XCTAssertEqual(calls.marked, ["ntf_fixture_task"])

        calls.refuse = true
        await store.markRead(items[1])
        XCTAssertEqual(calls.reads, 2, "a refusal reads the list again")
        XCTAssertEqual(store.unreadCount, 2, "the server's answer stands: both unread in its list")

        await store.markRead(items[2])
        XCTAssertEqual(calls.marked.count, 2, "an already-read row is not sent again")
        store.reset()
        XCTAssertEqual(store.unreadCount, 0)
    }

    // MARK: - The newest one on «Дом» (owner, 2026-12-30)

    private func row(_ id: String, read: Bool) -> AppNotification {
        AppNotification(id: id, type: nil, title: "Синтетично известие", message: nil, linkUrl: nil,
                        read: read, createdAt: nil)
    }

    /// The newest alone, read or not, and the badge's count beside it from
    /// the same list; «Дом» asks for it only while the block is on.
    @MainActor
    func testHomeShowsTheNewestAndAsksForIt() async {
        let rows = [row("newest", read: true), row("older", read: false)]
        @MainActor final class Calls { var reads = 0 }
        let calls = Calls()
        let store = NotificationsStore(read: { await MainActor.run { calls.reads += 1 }; return rows },
                                       markRead: { _ in }, openFarm: { "agrent" })
        XCTAssertEqual(store.newest, .loading)

        let home = DashboardStore(preferences: .ephemeral(blocks: []), permitted: { [] }, notifications: store)
        await home.loadNotices(if: [.news, .weather])
        XCTAssertEqual(calls.reads, 0, "read for a block that is off")
        await home.loadNotices(if: [.notices])
        XCTAssertEqual(calls.reads, 1)
        XCTAssertEqual(store.newest, .loaded(rows[0], .fresh), "the first of the list, though an older one is unread")
        XCTAssertEqual(store.unreadCount, 1)
    }

    /// None, a failure, and a list read for a farm that is no longer open.
    @MainActor
    func testHomeSaysThereAreNoneOrThatTheyDidNotLoad() async {
        let empty = NotificationsStore(read: { [] }, markRead: { _ in }, openFarm: { "agrent" })
        await empty.refresh()
        XCTAssertEqual(empty.newest, .loaded(nil, .fresh))
        XCTAssertEqual(NotificationWords.none, "Няма известия")

        let failing = NotificationsStore(read: { throw URLError(.notConnectedToInternet) },
                                         markRead: { _ in }, openFarm: { "agrent" })
        await failing.refresh()
        XCTAssertEqual(failing.newest, .failed(UserMessage.text(for: URLError(.notConnectedToInternet))))

        @MainActor final class Open { var farm = "agrent" }
        let open = Open(), rows = [row("n", read: false)]
        let store = NotificationsStore(read: { rows }, markRead: { _ in }, openFarm: { open.farm })
        await store.refresh()
        XCTAssertEqual(store.newest, .loaded(rows[0], .fresh), "positive control")
        open.farm = "another"
        XCTAssertEqual(store.newest, .loading, "another farm's notification on «Дом»")
    }

    /// Read from the source, as a tap has no hook outside a host app: «Дом»
    /// draws the list's own row, and its title opens the page.
    func testHomeUsesTheListsRowAndItsTitleOpensThePage() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        let home = try String(contentsOf: root.appendingPathComponent("Agrent/Dashboard/DashboardView.swift"), encoding: .utf8)
        let list = try String(contentsOf: root.appendingPathComponent("Agrent/Notifications/NotificationsView.swift"), encoding: .utf8)
        let start = try XCTUnwrap(home.range(of: "private var noticesSection: some View {"), "positive control")
        let section = home[start.upperBound...].prefix(1_600)
        XCTAssertTrue(section.contains("NotificationButton(item: newest, store: store.notifications"))
        XCTAssertTrue(section.contains("blockSection(DashboardBlock.notices.label, opens: opening(.notifications))"))
        XCTAssertTrue(list.contains("NotificationButton(item: item, store: store)"), "the list has a row of its own")
        // One that leads nowhere opens the page with the whole of its text.
        XCTAssertTrue(section.contains("otherwise: opening(.notifications))"))
        XCTAssertTrue(list.contains("} else {\n            otherwise?()"))
        XCTAssertEqual(DashboardBlock.notices.label, "Известия")
        let loader = try String(contentsOf: root.appendingPathComponent("Agrent/Dashboard/DashboardStore.swift"), encoding: .utf8)
        XCTAssertTrue(loader.contains("= loadNotices(if: wanted)"), "«Дом» does not ask for the list")
    }

    /// Added once to an arrangement already saved, under «Разходи» or what
    /// the person kept before it; their order stays, and so does a
    /// later removal.
    @MainActor
    func testTheBlockIsAddedOnceToASavedArrangement() throws {
        let suite = "notices-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(["tasks", "awaitingAnswer", "costs", "news"], forKey: "dashboard.blocks")
        defaults.set(true, forKey: DashboardPreferences.homeSetKey)
        defaults.set(true, forKey: DashboardPreferences.homeBlocksKey)

        let first = DashboardPreferences(defaults: defaults)
        let expected: [DashboardBlock] = [.tasks, .awaitingAnswer, .costs, .notices, .news]
        XCTAssertEqual(first.blocks, expected, "added, with «Активни теми», taken off earlier, left off")
        XCTAssertEqual(defaults.stringArray(forKey: "dashboard.blocks"), expected.map(\.rawValue), "written, not only shown")
        XCTAssertEqual(DashboardPreferences(defaults: defaults).blocks, expected, "added twice")
        first.toggle(.notices)
        XCTAssertFalse(DashboardPreferences(defaults: defaults).isOn(.notices), "added back at the next launch")

        XCTAssertEqual(DashboardPreferences.adding([.notices], to: [.weather, .news]), [.weather, .notices, .news])
        XCTAssertEqual(DashboardPreferences.adding([.notices], to: [.tasks]), [.notices, .tasks])
    }

    /// Builds 389 and 390 put it near the top of a saved arrangement: it goes
    /// under «Разходи» once (owner, 2026-12-30). One taken off stays off, and
    /// one the person moves afterwards stays where they put it.
    @MainActor
    func testTheBlockMovesUnderTheCostsOnceInASavedArrangement() throws {
        func phone(_ saved: [String]) throws -> UserDefaults {
            let suite = "notices-place-\(UUID().uuidString)"
            let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
            addTeardownBlock { defaults.removePersistentDomain(forName: suite) }
            defaults.set(saved, forKey: "dashboard.blocks")
            for flag in [DashboardPreferences.homeSetKey, DashboardPreferences.homeBlocksKey,
                         DashboardPreferences.noticesKey] { defaults.set(true, forKey: flag) }
            return defaults
        }
        let defaults = try phone(["news", "awaitingAnswer", "notices", "weather", "costs", "tasks"])
        let first = DashboardPreferences(defaults: defaults)
        let expected: [DashboardBlock] = [.news, .awaitingAnswer, .weather, .costs, .notices, .tasks]
        XCTAssertEqual(first.blocks, expected)
        XCTAssertEqual(defaults.stringArray(forKey: "dashboard.blocks"), expected.map(\.rawValue), "written, not only shown")
        first.move(from: [4], to: 0)
        XCTAssertEqual(DashboardPreferences(defaults: defaults).blocks,
                       [.notices, .news, .awaitingAnswer, .weather, .costs, .tasks], "moved again at the next launch")

        XCTAssertEqual(DashboardPreferences(defaults: try phone(["news", "costs", "tasks"])).blocks,
                       [.news, .costs, .tasks], "added back after the person took it off")
    }

    func testItIsASurfaceInTheMenuNotTheOperators() {
        XCTAssertEqual(AppSurface.notifications.rawValue, "/notifications")
        XCTAssertEqual(AppSurface.notifications.label, "Известия")
        XCTAssertFalse(AppSurface.notifications.isOperatorAllowed)
        XCTAssertFalse(AppSurface.fallback.contains(.notifications), "in the menu by default")
        XCTAssertEqual(MessagingPolicy.counted("Известия", unread: 2), "Известия (2)")
        XCTAssertEqual(MessagingPolicy.counted("Известия", unread: 0), "Известия")
    }

    /// The menu and the bar both show the count, from the one store.
    func testTheCountReachesTheMenuAndTheBar() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        let menu = try String(contentsOf: root.appendingPathComponent("Agrent/Design/AppMenu.swift"), encoding: .utf8)
        let app = try String(contentsOf: root.appendingPathComponent("Agrent/AgrentApp.swift"), encoding: .utf8)
        XCTAssertTrue(menu.contains("case .notifications: MessagingPolicy.counted(surface.label, unread: notifications.unreadCount)"))
        XCTAssertTrue(app.contains("case .notifications: notifications.unreadCount"))
        XCTAssertTrue(app.contains("case .exchange: unread.count"), "positive control: Борса's count is still there")
    }
}
