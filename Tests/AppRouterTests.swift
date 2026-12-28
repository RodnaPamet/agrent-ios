import SwiftUI
import XCTest
@testable import Agrent

/// The router behind the tabs (agrent-ios#194, P4.5): what a re-tap, a
/// changed bar and `open(_:)` do to each tab's path. Pure — nothing is drawn.
@MainActor
final class AppRouterTests: XCTestCase {

    private let bar: [AppSurface] = [.journal, .calculator, .exchange, .locations, .tasks]

    private func thread(_ id: String) -> AppRoute {
        .conversation(threadID: id, commodity: "wheat")
    }

    private func path(_ routes: AppRoute...) -> NavigationPath {
        NavigationPath(routes)
    }

    /// What UIKit has up over the bar, as the router counts it (#714), and
    /// the router's looks again, run when the test says.
    @MainActor
    private final class Window {
        var up = 0
        var due: [@MainActor () -> Void] = []

        func lookAgain() {
            let steps = due
            due = []
            steps.forEach { $0() }
        }
    }

    /// A router over `window`. Every test that opens a route builds its
    /// router here: the default counts the test host's own window.
    private func router(_ bar: [AppSurface], menu: [AppSurface] = [], window: Window = Window()) -> AppRouter {
        AppRouter(bar: bar, menu: menu, presented: { window.up }, later: { window.due.append($0) })
    }

    /// A sheet up over the bar, as `closesForRoutes` or a sheet's
    /// `RoutedStack` reports it: what it was asked to close, and what was
    /// put on its stack.
    @MainActor
    private final class Sheet {
        let id = UUID()
        var closed = 0
        var shown: [AppRoute?] = []

        func up(in router: AppRouter, as surface: AppSurface? = nil, stack: Bool = false) {
            router.coverAppeared(id, close: { [unowned self] in closed += 1 },
                                 stack: stack ? CoverStack(surface: surface) { [unowned self] in shown.append($0) } : nil)
        }
    }

    /// The keys `WorkItemSummaryTests` measured on the list route; invented
    /// values.
    private func task(_ id: String) throws -> AppRoute {
        .task(try APIClientTestDecoder.decode(WorkItemSummary.self, from: #"""
        {"id":"\#(id)","key":"AGT-1","title":"Синтетична задача",
         "type":"FIELD_OPERATION","status":"OPEN","severity":"MEDIUM",
         "dueAt":null,"assignee":null,"assigneeUserId":null,
         "createdAt":"2026-09-18T07:12:00.000Z","updatedAt":"2026-09-20T09:30:00.000Z"}
        """#))
    }

    private func listing(_ id: String, price: String) -> ExchangeListing {
        ExchangeListing(
            id: id, side: .sell, kind: .culture, status: .active,
            commodity: "wheat", quantityTonnes: "100", pricePerTonne: price,
            priceCurrency: "EUR", regionCode: "BG-16", regionName: "Пловдив",
            lat: nil, lon: nil, description: nil, sellerDisplayName: nil,
            createdAt: Date(timeIntervalSince1970: 0), expiresAt: nil, isOwn: false
        )
    }

    // MARK: - Tabs

    func testItStartsOnTheFirstTabWithNothingPushed() {
        let router = AppRouter(bar: bar)
        XCTAssertEqual(router.tab, .journal)
        XCTAssertTrue(router.paths.isEmpty)
    }

    /// The one gesture the router exists to hear today: `TabView` writes the
    /// selection again when the selected tab is tapped.
    func testARetapPopsTheSelectedTabToItsRoot() {
        let router = AppRouter(bar: bar)
        router.tab = .exchange
        router.paths[.exchange] = path(thread("t1"), thread("t2"))
        router.tab = .exchange
        XCTAssertNil(router.paths[.exchange], "a re-tap left the tab's screens pushed")
        XCTAssertEqual(router.tab, .exchange)
    }

    /// Changing tab is not a re-tap: each tab keeps what it had pushed.
    func testSwitchingTabsKeepsEachTabsScreens() {
        let router = AppRouter(bar: bar)
        router.tab = .exchange
        router.paths[.exchange] = path(thread("t1"))
        router.tab = .tasks
        router.tab = .exchange
        XCTAssertEqual(router.paths[.exchange], path(thread("t1")))
    }

    /// A tab moved into the menu draws there as a sheet with its own stack;
    /// what it had pushed must not come back with it later.
    func testATabThatLeavesTheBarLeavesItsScreensBehind() {
        let router = AppRouter(bar: bar)
        router.tab = .exchange
        router.paths[.exchange] = path(thread("t1"))
        router.paths[.journal] = path(thread("t2"))

        router.adoptBar([.journal, .calculator, .locations, .tasks, .dashboard])
        XCTAssertNil(router.paths[.exchange])
        XCTAssertEqual(router.paths[.journal], path(thread("t2")), "a tab still on the bar lost its path")
        // To «Дом», wherever it sits (#714) — the bar's first tab only
        // when it has none.
        XCTAssertEqual(router.tab, .dashboard, "the selected tab left the bar and stayed selected")
        router.tab = .calculator
        router.adoptBar([.journal, .locations])
        XCTAssertEqual(router.tab, .journal, "with no «Дом», the bar's first tab")
    }

    func testTheSelectedTabSurvivesABarThatStillHasIt() {
        let router = AppRouter(bar: bar)
        router.tab = .locations
        router.adoptBar([.locations, .journal])
        XCTAssertEqual(router.tab, .locations)
    }

    /// What a stack's own back button does: the binding writes the shorter
    /// path, and a stack popped to its root leaves no entry behind.
    func testThePathBindingPopsBackToNoEntry() {
        let router = AppRouter(bar: bar)
        router[path: .exchange] = path(thread("t1"), thread("t2"))
        router[path: .exchange].removeLast()
        XCTAssertEqual(router.paths[.exchange], path(thread("t1")))
        router[path: .exchange].removeLast()
        XCTAssertNil(router.paths[.exchange])
        XCTAssertEqual(router[path: .journal], NavigationPath(), "a tab never pushed must read as its root")
    }

    /// The path takes a screen's own values beside the app's routes — why it
    /// is a `NavigationPath` (a parcel's history pushes its cards' lists).
    func testAPathHoldsAScreensOwnValuesBesideRoutes() {
        let router = AppRouter(bar: bar)
        router[path: .tasks] = path(thread("t1"))
        router[path: .tasks].append("a screen's own value")
        XCTAssertEqual(router[path: .tasks].count, 2)
    }

    // MARK: - open(_:)

    func testOpenShowsARouteOnItsOwnTab() throws {
        let router = router(bar)
        router.paths[.tasks] = path(try task("old"))
        try router.open(task("wi_9"))
        XCTAssertEqual(router.tab, .tasks)
        XCTAssertEqual(router.paths[.tasks], path(try task("wi_9")),
                       "the route must be the only screen pushed on its tab")
    }

    /// Off the bar and with no menu to open it from — a mechanisator's
    /// routes: on top of the tab in front of the person, as always.
    func testOpenWithItsTabOffTheBarAndNoMenuPushesOntoTheCurrentTab() {
        let router = router([.journal, .calculator, .locations, .tasks])
        router.tab = .locations
        router.paths[.locations] = path(thread("t0"))
        router.open(thread("t1"))
        XCTAssertEqual(router.tab, .locations)
        XCTAssertEqual(router.paths[.locations], path(thread("t0"), thread("t1")))
        XCTAssertNil(router.paths[.exchange])
        XCTAssertNil(router.menuSheet)
    }

    /// «Известия» IS its tab's root: on the bar, the summary push selects the
    /// tab with nothing pushed, never a second list on top of the first.
    func testTheNotificationsLinkSelectsItsTabAtTheRoot() {
        let router = router([.journal, .notifications, .tasks])
        router.paths[.notifications] = path(thread("t0"))
        router.open(.notifications)
        XCTAssertEqual(router.tab, .notifications)
        XCTAssertNil(router.paths[.notifications], "the list itself, at its root")
    }

    /// Off the bar with no menu (a mechanisator's): pushed onto the tab in
    /// front of the person.
    func testTheNotificationsLinkOffTheBarWithNoMenuPushesTheList() {
        let router = router([.journal, .calculator, .locations, .tasks])
        router.tab = .locations
        router.open(.notifications)
        XCTAssertEqual(router.tab, .locations)
        XCTAssertEqual(router.paths[.locations], path(.notifications))
    }

    /// A conversation open on «Борса» is not being read under «Задачи», opened
    /// over it for a notification (agri-saas #3859) — nor under the app's
    /// other sheets. One with no tab is inside such a sheet, and is seen.
    func testTheAppsOwnSheetsCoverATabsScreenAndNotTheirOwn() {
        let router = router([.journal, .exchange], menu: [.tasks])
        XCTAssertFalse(router.covers(.exchange))
        router.open(.taskID("wi_9"))
        XCTAssertEqual(router.menuSheet?.surface, .tasks, "positive control: it is up")
        XCTAssertTrue(router.covers(.exchange))
        XCTAssertFalse(router.covers(nil), "a conversation inside the sheet would never be marked read")
        router.menuSheet = nil
        XCTAssertFalse(router.covers(.exchange))

        router.menuPage = MenuPageSheet(page: .admin)
        XCTAssertTrue(router.covers(.exchange))
        router.menuPage = nil
        router.fileSheet = FileSheet(page: nil)
        XCTAssertTrue(router.covers(.exchange))
        router.fileSheet = nil
        router.recordFormIsUp = true
        XCTAssertTrue(router.covers(.exchange))
        XCTAssertFalse(router.covers(nil))
    }

    /// A menu row opens its screen in the router's sheet (#722): there a
    /// form keeps what was typed over a trip to the background. One at a
    /// time — a second row while one is up is the caller's.
    func testAMenuRowOpensInTheRoutersSheetOnce() {
        let router = router(AppSurface.fallback, menu: [.tasks, .notifications])
        XCTAssertTrue(router.openFromMenu(.tasks))
        XCTAssertEqual(router.menuSheet?.surface, .tasks)
        XCTAssertNil(router.menuSheet?.route, "a row opens the screen at its root")
        XCTAssertFalse(router.openFromMenu(.notifications), "a sheet is up: not replaced under the person")
        XCTAssertEqual(router.menuSheet?.surface, .tasks)
    }

    /// The menu button routes its rows through the router from a tab's bar
    /// (#722), and only stacks its own sheet when it is in one already.
    func testTheMenuButtonOpensRowsThroughTheRouter() throws {
        let source = try String(contentsOf: URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("Agrent/Design/AppMenu.swift"), encoding: .utf8)
        XCTAssertTrue(source.contains("if !inSheet, let router, router.openFromMenu(surface) { return }"))
        XCTAssertFalse(source.contains("presented = surface\n            } label:"), "a row sets its own sheet again")
        XCTAssertTrue(source.contains("open(surface)"), "positive control: the rows call it")
    }

    /// In the menu, as by default: «Известия» opens as the menu opens it, at
    /// its root — the list itself, not a list pushed on another screen.
    func testTheNotificationsLinkInTheMenuOpensItsSheetAtTheRoot() {
        let router = router(AppSurface.fallback, menu: [.tasks, .notifications])
        router.open(.notifications)
        XCTAssertEqual(router.menuSheet?.surface, .notifications)
        XCTAssertNil(router.menuSheet?.route, "the list is the sheet's root")
        XCTAssertEqual(router.tab, .dashboard)
        XCTAssertTrue(router.paths.isEmpty)
    }

    // MARK: - «Дом» (owner, 2026-12-03, #714)

    /// The app opens on «Дом» wherever the bar has it — a cold start and a
    /// farm switch both build a new router.
    func testItOpensOnStartWhereverItSits() {
        XCTAssertEqual(AppRouter(bar: AppSurface.fallback).tab, .dashboard)
        XCTAssertEqual(AppRouter(bar: [.journal, .exchange, .dashboard]).tab, .dashboard)
        XCTAssertEqual(AppRouter(bar: [.journal, .exchange]).tab, .journal, "no «Дом»: the first tab")
    }

    /// `/me` answers after the tabs are built, and the router may have been
    /// built on another bar — a mechanisator's from the last farm. Until a
    /// tab is chosen, every bar keeps the app on «Дом».
    func testABarThatArrivesBeforeAnyChoiceLandsOnStart() {
        let router = AppRouter(bar: [.locations, .tasks])
        XCTAssertEqual(router.tab, .locations, "positive control: built on a bar with no «Дом»")
        router.adoptBar([.dashboard, .journal, .calculator, .exchange, .locations])
        XCTAssertEqual(router.tab, .dashboard, "the person was left on the tab of a bar they never had")
    }

    /// Back from the background the router is the same one: the tab the
    /// person chose stays, through a `/me` that brings the bar again.
    func testAChosenTabSurvivesTheBarComingBack() {
        let router = AppRouter(bar: AppSurface.fallback)
        router.tab = .exchange
        router.adoptBar(AppSurface.fallback, menu: [.tasks])
        XCTAssertEqual(router.tab, .exchange)
    }

    /// A press the app finished (#305) is a choice too.
    func testAFinishedPressIsAChoice() {
        let router = AppRouter(bar: AppSurface.fallback)
        router.finishPress(on: .journal)
        router.adoptBar(AppSurface.fallback)
        XCTAssertEqual(router.tab, .journal)
    }

    /// A link that opened on its tab is not undone by a late `/me`.
    func testALinksTabSurvivesALateBar() {
        let router = router(AppSurface.fallback)
        router.open(thread("t1"))
        XCTAssertEqual(router.tab, .exchange)
        router.adoptBar(AppSurface.fallback, menu: [.tasks])
        XCTAssertEqual(router.tab, .exchange, "the notification's screen went out from under the person")
        XCTAssertEqual(router.paths[.exchange], path(thread("t1")))
    }

    /// A mechanisator's one screen is their bar; nothing about «Дом»
    /// reaches it.
    func testAMechanisatorStaysOnTheirOneScreen() throws {
        let router = router([.locations, .tasks])
        router.adoptBar([MechanisatorHomeView.surface])
        XCTAssertEqual(router.tab, .tasks)
        try router.open(task("wi_1"))
        XCTAssertEqual(router.tab, .tasks)
        XCTAssertEqual(router.paths[.tasks], path(try task("wi_1")))
        XCTAssertNil(router.menuSheet)
    }

    /// «Риск» by name opens over their one screen (#915); a page they do not
    /// have opens nothing, and a parcel stays on the screen with the map.
    func testRiskOpensOverAMechanisatorsScreen() {
        let router = router([MechanisatorHomeView.surface])
        XCTAssertTrue(router.onOneScreen)
        router.open(surface: .inventory)
        XCTAssertNil(router.menuSheet)
        router.open(surface: .farmRisk)
        XCTAssertEqual(router.menuSheet?.surface, .farmRisk)
        XCTAssertNil(router.menuSheet?.route)

        let farmer = self.router(AppSurface.fallback, menu: [.tasks])
        XCTAssertFalse(farmer.onOneScreen)
        farmer.open(surface: .farmRisk)
        XCTAssertNil(farmer.menuSheet, "switched off for the farm: neither on the bar nor in the menu")
    }

    // MARK: - Routes land where they can be seen (#714)

    /// «Задачи» is in the menu on the phone: a task's notification opens it
    /// there, as the menu would, with the task on top — not on «Дом».
    func testATaskOpensOnTasksFromTheMenu() {
        let router = router(AppSurface.fallback, menu: [.tasks, .farmRisk])
        router.open(.taskID("wi_9"))
        XCTAssertEqual(router.menuSheet?.surface, .tasks)
        XCTAssertEqual(router.menuSheet?.route, .taskID("wi_9"))
        XCTAssertEqual(router.tab, .dashboard, "the bar under the sheet stays where it was")
        XCTAssertTrue(router.paths.isEmpty, "nothing pushed out of sight under the sheet")
    }

    /// A second notification opens a new sheet, not the same one again.
    func testEachRouteIsANewSheet() {
        let router = router(AppSurface.fallback, menu: [.tasks])
        router.open(.taskID("wi_1"))
        let first = router.menuSheet?.id
        router.open(.taskID("wi_2"))
        XCTAssertNotEqual(router.menuSheet?.id, first)
        XCTAssertEqual(router.menuSheet?.route, .taskID("wi_2"))
    }

    /// The reviewer's case: Админ is up — a sheet with «Затвори» and no
    /// stack of the router's. It is closed first, and the task opens on
    /// «Задачи» once it has gone: never presented while Админ is still up,
    /// where it would not appear.
    func testAdminIsClosedAndTheTaskOpensOnceItHasGone() {
        let window = Window()
        let router = router(AppSurface.fallback, menu: [.tasks], window: window)
        let admin = Sheet()
        admin.up(in: router)
        window.up = 1
        router.open(.taskID("wi_9"))
        XCTAssertEqual(admin.closed, 1, "Админ stayed over the notification")
        XCTAssertNil(router.menuSheet, "presented while Админ was still up")
        // Its view says goodbye before UIKit has let it go: still waiting.
        router.coverGone(admin.id)
        XCTAssertNil(router.menuSheet)
        window.up = 0
        window.lookAgain()
        XCTAssertEqual(router.menuSheet?.surface, .tasks)
        XCTAssertEqual(router.menuSheet?.route, .taskID("wi_9"))
        XCTAssertEqual(admin.closed, 1, "asked to close twice")
    }

    /// A route whose tab is on the bar goes the same way: the sheet first,
    /// then the tab — never set under the sheet, out of sight.
    func testATabsRouteWaitsForTheSheetsToGo() {
        let window = Window()
        let router = router(AppSurface.fallback, menu: [.tasks], window: window)
        let sheet = Sheet()
        sheet.up(in: router)
        window.up = 1
        router.open(thread("t1"))
        XCTAssertEqual(sheet.closed, 1)
        XCTAssertEqual(router.tab, .dashboard, "the tab moved under the sheet")
        XCTAssertTrue(router.paths.isEmpty, "a route went under the sheet")
        router.coverGone(sheet.id)
        window.up = 0
        window.lookAgain()
        XCTAssertEqual(router.tab, .exchange)
        XCTAssertEqual(router.paths[.exchange], path(thread("t1")))
    }

    /// The route's own screen is the sheet that is up — «Задачи» opened from
    /// the menu: the task goes on it, as the only screen pushed. Nothing is
    /// closed, and nothing moves under it.
    func testATaskOpensOnTheTasksSheetThatIsUp() throws {
        let window = Window()
        let router = router(AppSurface.fallback, menu: [.tasks], window: window)
        let tasks = Sheet()
        tasks.up(in: router, as: .tasks, stack: true)
        window.up = 1
        try router.open(task("wi_9"))
        XCTAssertEqual(tasks.shown, [try task("wi_9")])
        XCTAssertEqual(tasks.closed, 0)
        XCTAssertNil(router.menuSheet)
        XCTAssertEqual(router.tab, .dashboard)
        XCTAssertTrue(router.paths.isEmpty, "a route went under the sheet")
    }

    /// Over its own screen — the assistant, opened on «Задачи»: the sheet
    /// over it is closed (UIKit takes anything above that with it), and the
    /// task goes on «Задачи».
    func testWhatIsOverTheRoutesOwnScreenIsClosed() throws {
        let window = Window()
        let router = router(AppSurface.fallback, menu: [.tasks], window: window)
        let tasks = Sheet()
        let assistant = Sheet()
        let above = Sheet()
        tasks.up(in: router, as: .tasks, stack: true)
        assistant.up(in: router)
        above.up(in: router)
        window.up = 3
        try router.open(task("wi_9"))
        XCTAssertEqual(assistant.closed, 1, "the assistant stayed over the task")
        XCTAssertEqual(above.closed, 0, "only the lowest over it is closed; UIKit takes the rest")
        XCTAssertEqual(tasks.closed, 0, "the task's own screen was closed")
        XCTAssertEqual(tasks.shown, [try task("wi_9")])
        XCTAssertNil(router.menuSheet)
    }

    /// Another menu screen is up — «Документи»: not the task's, so it is
    /// closed and «Задачи» opens with the task. The owner's two ways, and
    /// only those: never a task pushed on «Документи».
    func testAnotherScreensSheetIsClosedForTheRoute() {
        let window = Window()
        let router = router(AppSurface.fallback, menu: [.tasks, .documents], window: window)
        let documents = Sheet()
        documents.up(in: router, as: .documents, stack: true)
        window.up = 1
        router.open(.taskID("wi_9"))
        XCTAssertEqual(documents.closed, 1)
        XCTAssertEqual(documents.shown, [], "the task went on «Документи»")
        router.coverGone(documents.id)
        window.up = 0
        window.lookAgain()
        XCTAssertEqual(router.menuSheet?.surface, .tasks)
        XCTAssertEqual(router.menuSheet?.route, .taskID("wi_9"))
    }

    /// Several up, none the route's: only the lowest is asked to close.
    /// UIKit takes the others with it, and a sheet asked to close while one
    /// under it is closing can be left behind.
    func testOnlyTheLowestSheetIsClosed() {
        let window = Window()
        let router = router(AppSurface.fallback, menu: [.tasks], window: window)
        let lower = Sheet()
        let upper = Sheet()
        lower.up(in: router)
        upper.up(in: router, as: .documents, stack: true)
        window.up = 2
        router.open(.taskID("wi_9"))
        XCTAssertEqual(lower.closed, 1)
        XCTAssertEqual(upper.closed, 0)
    }

    /// A form is up, which tells the router nothing — it may hold what the
    /// person typed (owner's question, #714). It is never closed: the route
    /// waits, and opens once the person is done there.
    func testAFormIsNeverClosedForARoute() {
        let window = Window()
        let router = router(AppSurface.fallback, menu: [.tasks], window: window)
        window.up = 1
        router.open(.taskID("wi_9"))
        XCTAssertNil(router.menuSheet, "presented over the form, where it would not appear")
        window.lookAgain()
        XCTAssertNil(router.menuSheet, "the form is still up")
        XCTAssertEqual(window.due.count, 1, "the router stopped looking")
        window.up = 0
        window.lookAgain()
        XCTAssertEqual(router.menuSheet?.route, .taskID("wi_9"))
    }

    /// A form over a sheet that may be closed — one of Админ's: the sheet is
    /// not closed under the form either, since the form would go with it.
    func testASheetUnderAFormIsNotClosed() {
        let window = Window()
        let router = router(AppSurface.fallback, menu: [.tasks], window: window)
        let admin = Sheet()
        admin.up(in: router)
        window.up = 2
        router.open(.taskID("wi_9"))
        XCTAssertEqual(admin.closed, 0, "Админ was closed with a form on it")
        window.up = 1
        window.lookAgain()
        XCTAssertEqual(admin.closed, 1, "the form went, and Админ stayed over the task")
        router.coverGone(admin.id)
        window.up = 0
        window.lookAgain()
        XCTAssertEqual(router.menuSheet?.route, .taskID("wi_9"))
    }

    /// A form over the route's own screen — «Нова задача» over «Задачи»: the
    /// task waits for the form, then goes on «Задачи», in sight.
    func testARouteWaitsForAFormOverItsOwnScreen() throws {
        let window = Window()
        let router = router(AppSurface.fallback, menu: [.tasks], window: window)
        let tasks = Sheet()
        tasks.up(in: router, as: .tasks, stack: true)
        window.up = 2
        try router.open(task("wi_9"))
        XCTAssertEqual(tasks.shown, [], "the task went under the form")
        window.up = 1
        window.lookAgain()
        XCTAssertEqual(tasks.shown, [try task("wi_9")])
        XCTAssertEqual(tasks.closed, 0)
    }

    /// The latest wins: a notification tapped while another still waits is
    /// what the person asked for now.
    func testTheLatestRouteWins() {
        let window = Window()
        let router = router(AppSurface.fallback, menu: [.tasks], window: window)
        window.up = 1
        router.open(.taskID("wi_1"))
        router.open(.taskID("wi_2"))
        window.up = 0
        window.lookAgain()
        XCTAssertEqual(router.menuSheet?.route, .taskID("wi_2"))
    }

    /// A screen itself — an assistant answer's link to a page: at its root,
    /// by the same rules. In the menu, its sheet; on the bar, its tab with
    /// nothing pushed; up already, emptied to its root.
    func testASurfaceOpensAtItsRoot() throws {
        let window = Window()
        let router = router(AppSurface.fallback, menu: [.tasks], window: window)
        router.open(surface: .tasks)
        XCTAssertEqual(router.menuSheet?.surface, .tasks)
        XCTAssertNil(router.menuSheet?.route)
        router.paths[.journal] = path(thread("t0"))
        router.open(surface: .journal)
        XCTAssertEqual(router.tab, .journal)
        XCTAssertNil(router.paths[.journal], "the screen itself, at its root")
        let tasks = Sheet()
        tasks.up(in: router, as: .tasks, stack: true)
        window.up = 1
        router.open(surface: .tasks)
        XCTAssertEqual(tasks.shown, [nil])
    }

    /// A mechanisator's sheet — Админ from their menu — goes the same way,
    /// and the task then opens on their one screen.
    func testAMechanisatorsSheetIsClosedForTheirTask() throws {
        let window = Window()
        let router = router([MechanisatorHomeView.surface], window: window)
        let admin = Sheet()
        admin.up(in: router)
        window.up = 1
        try router.open(task("wi_1"))
        XCTAssertEqual(admin.closed, 1)
        router.coverGone(admin.id)
        window.up = 0
        window.lookAgain()
        XCTAssertEqual(router.tab, .tasks)
        XCTAssertEqual(router.paths[.tasks], path(try task("wi_1")))
        XCTAssertNil(router.menuSheet)
    }

    // MARK: - AppRoute

    func testEachRouteNamesTheTabItBelongsTo() throws {
        XCTAssertEqual(thread("t1").home, .exchange)
        XCTAssertEqual(AppRoute.listing(listing("l1", price: "200")).home, .exchange)
        XCTAssertEqual(try task("wi_1").home, .tasks)
        XCTAssertEqual(AppRoute.parcelHistory(parcelID: "p1", parcelName: "Синтетичен").home, .farmRisk)
    }

    /// Hashed by identity, compared in full: the same listing re-read with a
    /// new price is a different value that hashes alike — allowed, and
    /// cheaper than hashing a listing's payload.
    func testRoutesHashByIdentityAndCompareInFull() {
        let before = AppRoute.listing(listing("l1", price: "200"))
        let after = AppRoute.listing(listing("l1", price: "210"))
        XCTAssertNotEqual(before, after)
        XCTAssertEqual(before.hashValue, after.hashValue)
        XCTAssertEqual(Set([before, AppRoute.listing(listing("l1", price: "200"))]).count, 1)
        XCTAssertNotEqual(thread("t1").hashValue, thread("t2").hashValue)
    }
}

/// Every screen that can sit on the bar keeps its stack in the router. A
/// root left on a bare `NavigationStack` would still draw — and silently
/// miss the re-tap and `open(_:)`.
///
/// Source-reading: which view an `AppSurface` draws, and what that view's
/// body opens with, have no runtime hook a unit test can reach.
@MainActor
final class RoutedStackTests: XCTestCase {

    private static let roots: [AppSurface: String] = [
        .journal: "Agrent/Journal/JournalListView.swift",
        .calculator: "Agrent/Calculator/CalculatorView.swift",
        .exchange: "Agrent/Exchange/ExchangeView.swift",
        .locations: "Agrent/Locations/LocationsView.swift",
        .tasks: "Agrent/Tasks/TasksListView.swift",
        .notifications: "Agrent/Notifications/NotificationsView.swift",
        .documents: "Agrent/Documents/DocumentsView.swift",
        .promotions: "Agrent/Promotions/PromotionsView.swift",
        .inventory: "Agrent/Inventory/InventoryView.swift",
        .trends: "Agrent/Trends/TrendsView.swift",
        .news: "Agrent/Trends/NewsView.swift",
        .farmRisk: "Agrent/FarmRisk/FarmRiskView.swift",
        .dashboard: "Agrent/Dashboard/DashboardView.swift",
    ]

    private func source(_ path: String) throws -> String {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent(path)
        return try String(contentsOf: url, encoding: .utf8)
    }

    func testEverySurfaceRootIsARoutedStack() throws {
        XCTAssertEqual(Set(Self.roots.keys), Set(AppSurface.allCases),
                       "a new surface: list its root file here")
        let surfaces = SignOutHygieneTests.code(try source("Agrent/Tabs/AppSurface.swift"))
        for (surface, path) in Self.roots {
            // Positive control: this file's type is what the surface draws.
            let type = URL(fileURLWithPath: path).deletingPathExtension().lastPathComponent
            XCTAssertTrue(surfaces.contains("case .\(surface): \(type)()"),
                          "\(surface) no longer draws \(type) — fix the list above")
            let code = SignOutHygieneTests.code(try source(path))
            XCTAssertTrue(code.contains("RoutedStack {"),
                          "\(type) roots on a bare NavigationStack, outside the router")
        }
    }

    /// Registered once, at the root: a second registration for `AppRoute` in
    /// the same stack is ignored at runtime, with only a console warning.
    func testRoutesBecomeScreensInOnePlace() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Agrent")
        let files = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil)?
            .compactMap { $0 as? URL }.filter { $0.pathExtension == "swift" } ?? []
        XCTAssertGreaterThan(files.count, 50, "positive control: the app's sources were not found")
        let registering = try files.filter {
            SignOutHygieneTests.code(try String(contentsOf: $0, encoding: .utf8))
                .contains("navigationDestination(for: AppRoute.self)")
        }
        XCTAssertEqual(registering.map(\.lastPathComponent), ["RoutedStack.swift"])
    }

    /// SwiftUI does not mix its two ways of pushing in one stack — a view
    /// inside a link, and a value on the path — and every tab's stack takes
    /// values. So: no link that pushes a view and no
    /// `navigationDestination(item:)` / `(isPresented:)`, except in the files
    /// whose stacks the router never holds.
    func testNothingPushesAViewOntoARoutedStack() throws {
        // Stacks of their own, outside every tab: Админ's sheet, the no-farm
        // screen, and the form picker, which only sheets' forms use. And
        // Профил, which is pushed only inside the first two — held below, so
        // pushing it from a tab's stack makes this exemption fail rather
        // than quietly cover it (its «Изтрий профила» link, agrent-ios#281).
        // And the superuser's «Промоции» console (#529), pushed only from
        // Админ, held below as Профил is.
        let ownStacks: Set<String> = ["AdminView.swift", "FarmGate.swift", "FormChrome.swift",
                                      "ProfileView.swift", "AdminPromotionsView.swift"]
        let pushesAView = #"NavigationLink\s*\{|NavigationLink\([^)]*destination:|NavigationLink\("[^"]*"\)\s*\{"#

        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
        let files = FileManager.default
            .enumerator(at: root.appendingPathComponent("Agrent"), includingPropertiesForKeys: nil)?
            .compactMap { $0 as? URL }.filter { $0.pathExtension == "swift" } ?? []
        var offenders: [String] = []
        for file in files {
            let code = SignOutHygieneTests.code(try String(contentsOf: file, encoding: .utf8))
            let name = file.lastPathComponent
            if code.contains("navigationDestination(item:") || code.contains("navigationDestination(isPresented:") {
                offenders.append("\(name): navigationDestination(item:/isPresented:)")
            }
            if !ownStacks.contains(name), code.range(of: pushesAView, options: .regularExpression) != nil {
                offenders.append("\(name): a NavigationLink that pushes a view")
            }
        }
        XCTAssertEqual(offenders, [], "push a value instead — NavigationLink(value:) or pushRoute")

        // Профил's exemption holds only while it lives in those own stacks.
        // «Профил» itself, not `PublicProfileView()`, which is a route.
        let profileHosts = try files.filter {
            SignOutHygieneTests.code(try String(contentsOf: $0, encoding: .utf8))
                .range(of: #"(?<![A-Za-z])ProfileView\(\)"#, options: .regularExpression) != nil
        }.map(\.lastPathComponent).sorted()
        // `MenuPage.swift` puts each in a stack of its own too (#909).
        XCTAssertEqual(profileHosts, ["AdminView.swift", "FarmGate.swift", "MenuPage.swift"],
                       "ProfileView is now built somewhere else; its exemption above no longer holds")

        let consoleHosts = try files.filter {
            SignOutHygieneTests.code(try String(contentsOf: $0, encoding: .utf8)).contains("AdminPromotionsView()")
        }.map(\.lastPathComponent).sorted()
        XCTAssertEqual(consoleHosts, ["AdminView.swift", "MenuPage.swift"],
                       "AdminPromotionsView is now built somewhere else; its exemption above no longer holds")

        // Positive control: the pattern does find the view-pushing links in
        // a file allowed to have them.
        let admin = SignOutHygieneTests.code(try source("Agrent/Admin/AdminView.swift"))
        XCTAssertNotNil(admin.range(of: pushesAView, options: .regularExpression))
    }

    /// The view that builds a `RoutedStack` reads the `pushRoute` OUTSIDE
    /// it: the default, or, in a menu sheet, the tab's behind the sheet.
    /// Риск's row pushed its history under the sheet that way (owner,
    /// 2026-11-06), as «История» had (#386). Only a view placed inside the
    /// stack may read it. Checked per type, so a helper struct in the same
    /// file stays free to.
    func testNoViewReadsPushRouteOutsideTheStackItBuilds() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
        let files = FileManager.default
            .enumerator(at: root.appendingPathComponent("Agrent"), includingPropertiesForKeys: nil)?
            .compactMap { $0 as? URL }.filter { $0.pathExtension == "swift" } ?? []
        let declaration = #"(?m)^(?:private |fileprivate |public )?(?:struct|final class|class|enum|extension) "#
        func offenders(_ code: String) -> [String] {
            var starts = code.ranges(of: try! Regex(declaration)).map(\.lowerBound)
            starts.append(code.endIndex)
            return zip(starts, starts.dropFirst()).compactMap { start, end in
                let type = code[start..<end]
                guard type.contains(try! Regex(#"RoutedStack\s*[{(]"#)),
                      type.contains(#"@Environment(\.pushRoute)"#) else { return nil }
                return String(type.prefix { $0 != "{" }).trimmingCharacters(in: .whitespaces)
            }
        }
        var found: [String] = []
        var stacks = 0
        for file in files {
            let code = SignOutHygieneTests.code(try String(contentsOf: file, encoding: .utf8))
            if code.contains(try Regex(#"RoutedStack\s*[{(]"#)) { stacks += 1 }
            found += offenders(code).map { "\(file.lastPathComponent): \($0)" }
        }
        XCTAssertEqual(found, [], "read pushRoute in a view placed inside the stack, as RiskReadingButton does")
        XCTAssertGreaterThan(stacks, 10, "positive control: the stacks were found")
        // Positive control: the shape Риск had.
        XCTAssertEqual(offenders("""
        struct Screen: View {
            @Environment(\\.pushRoute) private var pushRoute
            var body: some View { RoutedStack { Button("x") { pushRoute(.home) } } }
        }
        """), ["struct Screen: View"])
    }

    /// A sheet covers the bar, so the router closes it, or opens the route
    /// on it when it is the route's own screen (#714) — which it can only do
    /// for a sheet whose stack said it is up. Every presenter that takes a
    /// stack off its tab's path (`routedSurface` nil) must also mark it a
    /// sheet's root, or a notification tapped while that sheet is up waits
    /// for the person to close it, as for a form.
    func testEverySheetWithAStackOfItsOwnIsASheetRoot() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
        let files = FileManager.default
            .enumerator(at: root.appendingPathComponent("Agrent"), includingPropertiesForKeys: nil)?
            .compactMap { $0 as? URL }.filter { $0.pathExtension == "swift" } ?? []
        var presenters = 0
        for file in files {
            let code = SignOutHygieneTests.code(try String(contentsOf: file, encoding: .utf8))
            let offPath = code.components(separatedBy: #".environment(\.routedSurface, nil)"#).count - 1
            let sheetRoots = code.components(separatedBy: #".environment(\.sheetStack, true)"#).count - 1
            presenters += offPath
            XCTAssertEqual(offPath, sheetRoots, "\(file.lastPathComponent): a sheet's stack the router cannot see")
        }
        // Positive control: the menu's four stacked sheets, its surfaces'
        // helper and the assistant's soil guide.
        XCTAssertGreaterThanOrEqual(presenters, 6)

        let stack = SignOutHygieneTests.code(try source("Agrent/Tabs/RoutedStack.swift"))
        XCTAssertTrue(stack.contains("router.coverAppeared(sheetID, close: { dismiss() }, stack: stack)"),
                      "a sheet's stack does not tell the router")
        XCTAssertTrue(stack.contains("router?.coverGone(sheetID)"), "a closed sheet would go on taking routes")
        // On the stack, not on a page inside it: a pushed screen takes the
        // first page off screen, and the sheet would seem to have gone.
        XCTAssertTrue(stack.contains(".onAppear(perform: ownStackAppeared)\n                .onDisappear { router?.coverGone(sheetID) }"))
        XCTAssertTrue(stack.contains("CoverStack(surface: sheetSurface)"), "the router cannot tell which screen it is")

        // The router's own menu sheet is presented, inside the router's
        // environment, as the menu presents its screens.
        let app = SignOutHygieneTests.code(try source("Agrent/AgrentApp.swift"))
        let sheet = try XCTUnwrap(app.range(of: ".sheet(item: $router.menuSheet)"), "nothing presents the router's menu sheet")
        let environment = try XCTUnwrap(app.range(of: ".environment(router)"))
        XCTAssertLessThan(sheet.lowerBound, environment.lowerBound,
                          "outside `.environment(router)`, the sheet's stack has no router")
        XCTAssertTrue(app.contains("sheet.surface.menuScreen(opening: sheet.route)"))
    }

    /// The reviewer's finding (#714): Админ, «Машини» and «Вдъхновение»
    /// covered a notification that arrived while they were up, as the router
    /// knew nothing of them. EVERY sheet the menu presents is now one the
    /// router may close: it says so itself (`closesForRoutes`), or it is a
    /// sheet's root `RoutedStack`, which does.
    func testEverySheetOfTheMenuIsOneTheRouterMayClose() throws {
        let menu = SignOutHygieneTests.code(try source("Agrent/Design/AppMenu.swift"))
        let body = try XCTUnwrap(menu.range(of: "struct AppMenuButton"), "positive control: the menu is where it was")
        let end = try XCTUnwrap(menu.range(of: "extension AppSurface {", range: body.upperBound..<menu.endIndex))
        let button = String(menu[body.upperBound..<end.lowerBound])
        let sheet = try Regex(#"\.sheet\(isPresented: \$(\w+)\) \{\s*(?://[^\n]*\s*)*(\w+)\(\)([^\n]*)"#)
        var checked: [String] = []
        for match in button.matches(of: sheet) {
            let type = String(match.output[2].substring ?? "")
            let presented = String(match.output[3].substring ?? "")
            checked.append(type)
            if presented.contains(#".environment(\.sheetStack, true)"#) {
                // A sheet's root: its stack tells the router.
                let file = try XCTUnwrap(sourceFile(declaring: type), "no file declares \(type)")
                XCTAssertTrue(SignOutHygieneTests.code(try String(contentsOf: file, encoding: .utf8)).contains("RoutedStack {"),
                              "\(type) is marked a sheet's root but has no RoutedStack")
            } else {
                let file = try XCTUnwrap(sourceFile(declaring: type), "no file declares \(type)")
                XCTAssertTrue(SignOutHygieneTests.code(try String(contentsOf: file, encoding: .utf8)).contains(".closesForRoutes"),
                              "\(type) covers a notification the router cannot close")
            }
        }
        // Positive control: the menu's seven sheets were all read.
        XCTAssertEqual(Set(checked), ["AdminView", "MachinesView", "ChannelsView", "InspirationView",
                                      "SupportRatesView", "SoilGuideView", "CalendarsView"])
        // And its screens, through `menuScreen`, which marks the root.
        XCTAssertTrue(button.contains(".sheet(item: $presented) {\n            $0.menuScreen()"))
    }

    /// Every sheet whose way out is «Затвори» is one the router may close
    /// (#714) — the assistant, the weather, a crop's thresholds included,
    /// wherever they are presented from. A form's way out is «Отказ», and the
    /// router leaves forms alone.
    func testEverySheetWithCloseIsOneTheRouterMayClose() throws {
        var sheets = 0
        for file in appFiles() where !["FloatingBack.swift", "AppMenu.swift"].contains(file.lastPathComponent) {
            let code = SignOutHygieneTests.code(try String(contentsOf: file, encoding: .utf8))
            guard code.contains(".floatingClose {") else { continue }
            sheets += 1
            XCTAssertTrue(code.contains(".closesForRoutes") || code.contains("RoutedStack {"),
                          "\(file.lastPathComponent): a sheet with «Затвори» the router cannot close")
        }
        XCTAssertGreaterThanOrEqual(sheets, 13, "positive control: the sheets with «Затвори» were found")
        // The menu's screens reach it through `MenuSheetClose`, inside the
        // `RoutedStack` every surface roots on (`testEverySurfaceRootIsARoutedStack`).
        let menu = SignOutHygieneTests.code(try source("Agrent/Design/AppMenu.swift"))
        XCTAssertTrue(menu.contains("content.floatingClose(shown: presentedFromMenu) { dismiss() }"))
        // And the modifier itself: up while the sheet is, closed by its own
        // `dismiss`.
        let covers = SignOutHygieneTests.code(try source("Agrent/Tabs/RouteCovers.swift"))
        XCTAssertTrue(covers.contains(".onAppear { router?.coverAppeared(id, close: { willClose(); dismiss() }) }"))
        XCTAssertTrue(covers.contains(".onDisappear { router?.coverGone(id) }"))
    }

    /// The menu screen a sheet is, for the router: set where the menu
    /// presents one, and not passed on to a sheet presented from inside it.
    func testAMenuSheetSaysWhichScreenItIs() throws {
        let menu = SignOutHygieneTests.code(try source("Agrent/Design/AppMenu.swift"))
        XCTAssertTrue(menu.contains(#".environment(\.sheetSurface, self)"#))
        let stack = SignOutHygieneTests.code(try source("Agrent/Tabs/RoutedStack.swift"))
        XCTAssertTrue(stack.contains(#".environment(\.sheetSurface, nil)"#), "a sheet opened inside would claim the screen")
        XCTAssertNil(EnvironmentValues().sheetSurface)
    }

    /// The route the router opened a menu screen for is on it as the sheet
    /// appears (#714) — once, so a second appearance does not push it again.
    /// Without this line a task's notification opens «Задачи» at its list.
    func testTheOpeningRouteIsPushedOnce() throws {
        let stack = SignOutHygieneTests.code(try source("Agrent/Tabs/RoutedStack.swift"))
        let appeared = try XCTUnwrap(stack.range(of: "private func ownStackAppeared() {"), "positive control: where it was")
        let body = String(stack[appeared.upperBound...].prefix(400))
        XCTAssertTrue(body.contains("if let openingRoute, !openedRoute {"), "the opening route is not pushed, or pushed again")
        XCTAssertTrue(body.contains("openedRoute = true"))
        XCTAssertTrue(body.contains("ownPath.append(openingRoute)"))
        XCTAssertEqual(stack.components(separatedBy: "ownPath.append(openingRoute)").count - 1, 1)
        // Read where the stack is a sheet of its own, and nowhere inside it.
        XCTAssertTrue(stack.contains("@Environment(\\.openingRoute) private var openingRoute"))
        XCTAssertTrue(stack.contains(#".environment(\.openingRoute, nil)"#))
    }

    /// The ask for notifications is on «Дом» (owner, 2026-12-03, #714):
    /// the screen the app opens on, where most people would meet it now that
    /// «Задачи» is in the menu. At the top, ahead of the blocks, and only
    /// while `showsCard` — the one state «Задачи»'s card has too.
    func testTheNotificationsCardIsAtTheTopOfStart() throws {
        let start = SignOutHygieneTests.code(try source("Agrent/Dashboard/DashboardView.swift"))
        let card = try XCTUnwrap(start.range(of: "if permission.showsCard {\n                    PushInviteRow()"),
                                 "«Дом» has no notifications card")
        let blocks = try XCTUnwrap(start.range(of: "ForEach(preferences.blocks"), "positive control: the blocks")
        XCTAssertLessThan(card.lowerBound, blocks.lowerBound, "the card is not at the top")
        XCTAssertTrue(start.contains("@State private var permission = PushPermission.shared"),
                      "a state of its own would leave the card on one screen after it was answered on the other")
        // Positive control: «Задачи»'s card, by the same rule.
        let tasks = SignOutHygieneTests.code(try source("Agrent/Tasks/TasksListView.swift"))
        XCTAssertTrue(tasks.contains("permission.showsCard"))
        XCTAssertTrue(tasks.contains("PushInviteRow()"))
    }

    private func appFiles() -> [URL] {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
        return FileManager.default
            .enumerator(at: root.appendingPathComponent("Agrent"), includingPropertiesForKeys: nil)?
            .compactMap { $0 as? URL }.filter { $0.pathExtension == "swift" } ?? []
    }

    private func sourceFile(declaring type: String) throws -> URL? {
        try appFiles().first {
            SignOutHygieneTests.code(try String(contentsOf: $0, encoding: .utf8)).contains("struct \(type): View")
        }
    }

    /// Риск's rows open the history in the block Риск shows, so its «+» can
    /// record an operation or a task (owner, 2026-11-06); without a block
    /// chosen, still the history, with only the parcel's own «+».
    func testRiskOpensTheHistoryInItsBlock() throws {
        let parcel = try JSONDecoder().decode(Parcel.self, from: Data(#"{"id":"p1","name":"Синтетичен"}"#.utf8))
        guard case .parcelHistory(let id, _, let recordIn, let outline)
                = RiskHistoryRoute.to(parcel, in: "loc1") else { return XCTFail("not the history") }
        XCTAssertEqual(id, "p1")
        XCTAssertEqual(recordIn, ParcelInBlock(locationID: "loc1", parcel: parcel))
        XCTAssertEqual(outline, parcel)
        guard case .parcelHistory(_, _, let none, _) = RiskHistoryRoute.to(parcel, in: nil) else {
            return XCTFail("not the history")
        }
        XCTAssertNil(none)
    }
}

