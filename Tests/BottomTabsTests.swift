import XCTest
@testable import Agrent

@MainActor
final class BottomTabsTests: XCTestCase {

    private func store(_ order: [String]?, isOperator: Bool = false) -> BottomTabsStore {
        let store = BottomTabsStore.shared
        store.adopt(order, isOperator: isOperator)
        return store
    }

    /// The ASYNC overrides (#195): they take this class's main-actor
    /// isolation, which XCTest's synchronous `setUp`/`tearDown` can't.
    override func tearDown() async throws {
        BottomTabsStore.shared.adopt(nil, isOperator: false)
        try await super.tearDown()
    }

    /// The raw values ARE the web's route suffixes, because the stored
    /// array is shared. Inventing `"journal"` for `"/journal"` would make
    /// the sync per-client while looking like it worked.
    func testIDsAreTheWebsRouteSuffixes() {
        XCTAssertEqual(AppSurface.journal.rawValue, "/journal")
        XCTAssertEqual(AppSurface.tasks.rawValue, "/farm-tasks")
        XCTAssertEqual(AppSurface.exchange.rawValue, "/exchange")
        XCTAssertEqual(AppSurface.locations.rawValue, "/locations")
        XCTAssertEqual(AppSurface.trends.rawValue, "/trends")
        XCTAssertEqual(AppSurface.news.rawValue, "/news")
        XCTAssertEqual(AppSurface.dashboard.rawValue, "/dashboard")
    }

    /// «Табло» is «Дом» on the phone (owner, 2026-12-03, #714; «Начало»
    /// until 2026-12-20, #802), under the SAME path: the stored order is the
    /// web's too, and the web kept both the path and its word.
    func testTheDashboardIsCalledHomeUnderTheSamePath() {
        XCTAssertEqual(AppSurface.start, .dashboard)
        XCTAssertEqual(AppSurface.dashboard.label, "Дом")
        // Not the dashboard's word any more — but the trial's home HUB is
        // «Начало» (agri-saas ADR 0003, owner 2026-12-20): a different screen,
        // which holds «Дом», on the bar only in the trial's layout B.
        XCTAssertFalse(AppSurface.allCases.contains { !$0.isHub && $0.label == "Начало" },
                       "the old word is still on a tab")
        XCTAssertEqual(AppSurface.hubHome.label, "Начало", "positive control: the hub's own noun")
        XCTAssertEqual(AppSurface(rawValue: "/dashboard"), .start)
        XCTAssertFalse(AppSurface.allCases.contains { $0.label == "Табло" }, "the old word is still on a tab")
    }

    /// Two of the web's suffixes are two segments deep, so nothing may
    /// assume one path component.
    func testATwoSegmentSuffixIsIntact() {
        XCTAssertEqual(AppSurface.calculator.rawValue, "/grain/calculator")
    }

    /// nil is "never chosen" and draws the phone's default — NOT the web's,
    /// which has «Задачи» second: Дневник, Калкулатор, the gold «Дом» in the
    /// middle, Борса, Карта (owner, 2026-12-20, #802).
    func testNeverChosenDrawsTheDefaultBar() {
        let never = store(nil)
        XCTAssertEqual(never.bottomTabs, [.journal, .calculator, .dashboard, .exchange, .locations])
        XCTAssertEqual(never.bottomTabs, AppSurface.fallback(isOperator: false))
        XCTAssertEqual(AppSurface.fallback, [.dashboard, .journal, .calculator, .exchange, .locations])
        XCTAssertEqual(AppSurface.fallback.count, AppSurface.capacity)
        XCTAssertTrue(never.overflow.contains(.tasks), "«Задачи» must be in the menu")
        XCTAssertEqual(AppSurface.tasks.menuGroup, .farm, "under «Стопанство», with the farm's screens")
    }

    func testASavedOrderIsHonouredInOrder() {
        let tabs = store(["/trends", "/journal", "/news"]).bottomTabs
        XCTAssertEqual(tabs, [.trends, .dashboard, .journal, .news])
    }

    // MARK: - «Дом» pinned in the middle, «Задачи» in the menu (#714, #802)

    /// In the middle wherever the order put it, and there when the order left
    /// it out: the web's bar may have «Табло» anywhere, or not at all. With
    /// an odd number of others, just left of the middle.
    func testHomeIsInTheMiddleWhateverTheOrderSays() {
        XCTAssertEqual(store(["/journal", "/exchange", "/dashboard"]).bottomTabs,
                       [.journal, .dashboard, .exchange])
        XCTAssertEqual(store(["/journal", "/exchange"]).bottomTabs,
                       [.journal, .dashboard, .exchange])
        XCTAssertEqual(store(["/journal", "/grain/calculator", "/exchange", "/locations"]).bottomTabs,
                       [.journal, .calculator, .dashboard, .exchange, .locations])
        XCTAssertEqual(store(["/journal", "/grain/calculator", "/exchange"]).bottomTabs,
                       [.journal, .dashboard, .calculator, .exchange])
    }

    /// Never on the phone's bar, wherever the order put it — and so in the
    /// menu, always.
    func testTasksIsNeverOnThePhonesBar() {
        for order in [["/farm-tasks", "/journal"], ["/journal", "/farm-tasks"],
                      ["/dashboard", "/farm-tasks", "/locations", "/journal", "/exchange"]] {
            let s = store(order)
            XCTAssertFalse(s.bottomTabs.contains(.tasks), "\(order)")
            XCTAssertTrue(s.overflow.contains(.tasks), "\(order)")
        }
    }

    /// The web's default order, as an account saved from a laptop holds it.
    func testTheWebsDefaultOrderDrawsWithoutTasks() {
        XCTAssertEqual(store(["/dashboard", "/farm-tasks", "/locations", "/journal", "/exchange"]).bottomTabs,
                       [.locations, .dashboard, .journal, .exchange])
    }

    /// Five in all, «Дом» one of them: the fifth choice goes to the menu.
    func testStartTakesOneOfTheFive() {
        let tabs = store(["/journal", "/exchange", "/locations", "/trends", "/news"]).bottomTabs
        XCTAssertEqual(tabs, [.journal, .exchange, .dashboard, .locations, .trends])
        XCTAssertTrue(store(["/journal", "/exchange", "/locations", "/trends", "/news"]).overflow.contains(.news))
    }

    /// An order of only «Табло» and «Задачи» is still a choice this phone
    /// can read — the web would draw those two — so it draws «Начало»
    /// alone, rather than the default the person never had.
    func testAnOrderOfOnlyStartAndTasksDrawsStartAlone() {
        XCTAssertEqual(store(["/dashboard"]).bottomTabs, [.dashboard])
        XCTAssertEqual(store(["/farm-tasks"]).bottomTabs, [.dashboard])
        XCTAssertEqual(store(["/farm-tasks", "/inventory"]).bottomTabs, [.dashboard])
    }

    /// What the editor offers to arrange: neither «Начало» nor «Задачи».
    func testOnlyTheRestIsTheirsToArrange() {
        XCTAssertFalse(AppSurface.start.isChoosable)
        XCTAssertFalse(AppSurface.tasks.isChoosable)
        XCTAssertEqual(Set(AppSurface.allCases.filter(\.isChoosable)),
                       Set(AppSurface.allCases).subtracting([.dashboard, .tasks, .hubHome, .hubField,
                                                             .hubConversations, .hubProfile]))
    }

    /// An order saved on the web will contain surfaces this app does not
    /// have. They drop out; they do not fail the load.
    ///
    /// `/dashboard` USED TO BE THE EXAMPLE HERE and is now drawable — «Табло»
    /// shipped. Which is the good failure: this test went red the moment the
    /// app grew the surface, rather than quietly asserting a capability gap
    /// that had closed. The web still offers twenty-two surfaces to this app's
    /// nine, so there is no shortage of genuinely undrawable suffixes.
    func testUnknownSurfacesFromTheWebAreIgnored() {
        let tabs = store(["/inventory", "/journal", "/rent", "/exchange"]).bottomTabs
        XCTAssertEqual(tabs, [.journal, .dashboard, .exchange])
    }

    /// …but an order containing ONLY surfaces this app lacks would leave
    /// an empty tab bar, which is not a preference anyone expressed.
    func testAnOrderThisAppCannotDrawFallsBack() {
        XCTAssertEqual(store(["/inventory", "/rent", "/schemes"]).bottomTabs,
                       AppSurface.fallback(isOperator: false))
    }

    /// AND `/dashboard` IS NO LONGER ONE OF THEM.
    ///
    /// It is the first entry in the web's default order, so every order ever
    /// saved from a laptop carries it. Before «Табло» (now «Начало») those
    /// orders silently dropped their first entry; now they resolve. Pinned
    /// because it is the visible consequence of adding a surface, and because
    /// the previous version of these tests treated it as permanently
    /// undrawable.
    func testTheWebsDashboardNowResolves() {
        XCTAssertEqual(store(["/dashboard", "/journal"]).bottomTabs,
                       [.dashboard, .journal])
        XCTAssertEqual(AppSurface(rawValue: "/dashboard"), .dashboard)
    }

    /// iOS collapses a sixth tab into "More". The cap is enforced on read
    /// as well as on save, because the value can arrive from another
    /// client that had a different idea of the limit.
    func testMoreThanFiveIsTruncatedOnRead() {
        let tabs = store(["/journal", "/exchange", "/locations",
                          "/farm-tasks", "/trends", "/news", "/documents"]).bottomTabs
        XCTAssertEqual(tabs.count, AppSurface.capacity)
        XCTAssertEqual(tabs, [.journal, .exchange, .dashboard, .locations, .trends])
        XCTAssertFalse(tabs.contains(.news))
    }

    /// THE ONE THAT MAKES THE FEATURE SAFE.
    ///
    /// Anything off the bar is in the menu. Without this, removing
    /// Дневник makes the diary unreachable and the customiser becomes a
    /// way to lose a feature.
    func testEverySurfaceIsReachable() {
        for isOperator in [false, true] {
            for order in [nil, ["/trends"], ["/journal", "/news"],
                          ["/dashboard"], ["/inventory"], []] as [[String]?] {
                let s = store(order, isOperator: isOperator)
                let reachable = Set(s.bottomTabs.map(\.id)).union(s.overflow.map(\.id))
                XCTAssertEqual(reachable, Set(s.permitted.map(\.id)),
                               "order \(String(describing: order)) operator=\(isOperator) "
                               + "stranded a surface")
            }
        }
    }

    func testTheOverflowIsExactlyWhatIsNotInTheBar() {
        let s = store(["/journal", "/news"])
        XCTAssertEqual(Set(s.overflow.map(\.id)),
                       Set([AppSurface.calculator, .exchange, .locations, .tasks,
                            .trends, .farmRisk, .notifications, .documents,
                            .promotions].map(\.id)))
        XCTAssertFalse(s.overflow.contains(.dashboard), "«Начало» is on the bar, so not in the menu")
    }

    /// An empty array is a deliberate clear, and distinct from nil in the
    /// column. This client cannot honour an empty tab bar, so it draws
    /// the default — but the DISTINCTION must survive the round trip, and
    /// it is the server that keeps it.
    func testEmptyIsNotTheSameValueAsNever() {
        let cleared = store([])
        XCTAssertEqual(cleared.bottomTabs, AppSurface.fallback(isOperator: false))
        XCTAssertNotNil(cleared.storedForTesting, "[] must not be stored as nil")
        XCTAssertEqual(cleared.storedForTesting?.isEmpty, true)

        let never = store(nil)
        XCTAssertNil(never.storedForTesting)
    }
}

/// What a save from the phone writes (owner, 2026-12-03, #714): the order is
/// the web's bar too, so every id the phone did not show goes back where it
/// was. `savedOrder` is the whole of it and pure — no test sends the PUT.
@MainActor
final class BottomTabsSaveTests: XCTestCase {

    override func tearDown() async throws {
        BottomTabsStore.shared.adopt(nil, isOperator: false)
        try await super.tearDown()
    }

    private func store(_ order: [String]?) -> BottomTabsStore {
        let store = BottomTabsStore.shared
        store.adopt(order, isOperator: false)
        return store
    }

    /// The owner's case: the web's default order, two tabs swapped on the
    /// phone. «Задачи» stays second, so the web's bar keeps it.
    func testASwapOnThePhoneKeepsTasksWhereItWas() {
        let s = store(["/dashboard", "/farm-tasks", "/locations", "/journal", "/exchange"])
        XCTAssertEqual(s.bottomTabs, [.locations, .dashboard, .journal, .exchange], "positive control: what the phone shows")
        let saved = s.savedOrder(for: [.dashboard, .journal, .locations, .exchange])
        XCTAssertEqual(saved, ["/dashboard", "/farm-tasks", "/journal", "/locations", "/exchange"])
        XCTAssertEqual(saved.firstIndex(of: "/farm-tasks"), 1)
    }

    /// The phone draws what the person arranged from what it saved.
    func testTheSavedOrderDrawsTheArrangement() {
        let s = store(["/dashboard", "/farm-tasks", "/locations", "/journal", "/exchange"])
        let arranged: [AppSurface] = [.dashboard, .exchange, .locations, .journal]
        s.adopt(s.savedOrder(for: arranged))
        // As arranged, «Дом» in the middle wherever the list had it (#802).
        XCTAssertEqual(s.bottomTabs, [.exchange, .dashboard, .locations, .journal])
    }

    /// An id this app does not know is the web's, at its own index.
    func testAnIDThePhoneDoesNotKnowKeepsItsPlace() {
        let s = store(["/journal", "/inventory", "/exchange"])
        XCTAssertEqual(s.savedOrder(for: [.dashboard, .exchange, .journal]),
                       ["/exchange", "/inventory", "/journal"])
    }

    /// Never arranged: the web draws its default, so that is what the
    /// phone's first save merges into — «Задачи» second, as there.
    func testAFirstSaveMergesIntoTheWebsDefault() {
        let s = store(nil)
        XCTAssertEqual(s.savedOrder(for: AppSurface.fallback),
                       ["/dashboard", "/farm-tasks", "/journal", "/grain/calculator", "/exchange", "/locations"])
        XCTAssertEqual(BottomTabsStore.webDefault, ["/dashboard", "/farm-tasks", "/locations", "/journal", "/exchange"],
                       "the web's DEFAULT_BOTTOM_TAB_SUFFIXES, copied")
    }

    /// A tab taken off here is gone; one added from «В менюто» is where the
    /// person put it.
    func testRemovedIsGoneAndAddedIsTheirs() {
        let s = store(["/dashboard", "/farm-tasks", "/locations", "/journal", "/exchange"])
        XCTAssertEqual(s.savedOrder(for: [.dashboard, .locations, .news, .journal]),
                       ["/dashboard", "/farm-tasks", "/locations", "/news", "/journal"])
    }

    /// «Начало» cannot be moved or removed here, so the web's «Табло» stays
    /// where it was — and is not added to a web bar that never had it.
    func testTheWebsDashboardIsNeitherMovedNorAdded() {
        XCTAssertEqual(store(["/journal", "/exchange"]).savedOrder(for: [.dashboard, .exchange, .journal]),
                       ["/exchange", "/journal"])
        XCTAssertEqual(store(["/journal", "/exchange", "/dashboard"]).savedOrder(for: [.dashboard, .exchange, .journal]),
                       ["/exchange", "/journal", "/dashboard"])
    }

    /// A fifth choice is past the phone's five once «Начало» takes one. The
    /// person never saw it on this bar, so it keeps its place on the web's.
    func testAChoicePastThePhonesFiveKeepsItsPlace() {
        let s = store(["/journal", "/exchange", "/locations", "/trends", "/news"])
        XCTAssertEqual(s.bottomTabs, [.journal, .exchange, .dashboard, .locations, .trends], "positive control")
        let saved = s.savedOrder(for: [.dashboard, .exchange, .journal, .locations, .trends])
        XCTAssertEqual(saved, ["/exchange", "/journal", "/locations", "/trends", "/news"])
        s.adopt(saved)
        XCTAssertEqual(s.bottomTabs, [.exchange, .journal, .dashboard, .locations, .trends])
    }

    /// Never `[]`, which is the web's «no bar»: the editor cannot save
    /// «Начало» alone, and if anything ever did, «Начало» is what is written.
    func testNeverWritesTheWebsEmptyBar() {
        XCTAssertEqual(store(["/journal"]).savedOrder(for: [.dashboard]), ["/dashboard"])
    }

    /// The server takes twelve. Over that only when the web had filled its
    /// order with ids this phone never showed: the last of those go, never
    /// the person's own.
    func testTheServersTwelveAreKeptToAndTheChoicesKept() {
        let web = (1...12).map { "/web-only-\($0)" }
        let s = store(web)
        XCTAssertEqual(s.bottomTabs, AppSurface.fallback(isOperator: false), "positive control: nothing here resolves")
        let saved = s.savedOrder(for: AppSurface.fallback)
        XCTAssertEqual(saved.count, BottomTabsStore.serverLimit)
        for surface in AppSurface.fallback where surface.isChoosable {
            XCTAssertTrue(saved.contains(surface.rawValue), surface.rawValue)
        }
        XCTAssertEqual(Array(saved.prefix(4)), Array(web.prefix(4)), "the web's first kept their places")
    }

    /// The save writes `savedOrder` and nothing else. Read from the source:
    /// a test may not send the PUT (no write leaves a test).
    func testTheSaveWritesTheMergedOrder() throws {
        let source = try String(contentsOf: URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Agrent/Tabs/BottomTabsStore.swift"), encoding: .utf8)
        let save = try XCTUnwrap(source.range(of: "func save(_ surfaces: [AppSurface], shown: Set<AppSurface>? = nil) async -> Bool {"),
                                 "positive control: the save is where it was")
        let body = source[save.upperBound...]
        XCTAssertTrue(body.hasPrefix("\n        let order = savedOrder(for: surfaces, shown: shown)\n"))
        XCTAssertTrue(body.contains("body: BottomTabsPayload(order: order)"))
    }

    // MARK: - What «Долна лента» shows before a save (#714)

    /// The reviewer's case: a five-tab bar saved on the phone before «Начало»
    /// took a place, «Задачи» swapped for «Документи». The phone shows four
    /// of them and lists «Документи» under «В менюто»; the web shows all
    /// five. Removing «Карта» brings «Документи» up — in the editor, before
    /// «Запази», not on the bar after it — and the web keeps it.
    func testARemovalBringsUpTheNextOfTheWebsBar() {
        let s = store(["/journal", "/grain/calculator", "/exchange", "/locations", "/documents"])
        XCTAssertEqual(s.bottomTabs, [.journal, .calculator, .dashboard, .exchange, .locations], "positive control")
        XCTAssertEqual(s.pastTheBar, [.documents])
        let opened = s.bottomTabs.filter(\.isChoosable)
        let shown = Set(opened)
        let arranged = s.arrangement(of: [.journal, .calculator, .exchange], shown: shown)
        XCTAssertEqual(arranged, [.journal, .calculator, .exchange, .documents],
                       "«Документи» would come onto the bar unseen")
        let saved = s.savedOrder(for: [.dashboard] + arranged, shown: shown.union(arranged))
        XCTAssertEqual(saved, ["/journal", "/grain/calculator", "/exchange", "/documents"])
        s.adopt(saved)
        XCTAssertEqual(s.bottomTabs, AppSurface.phoneBar(arranged), "the bar is not what the editor showed")
    }

    /// A screen that came up and is then removed is the person's change: it
    /// is gone from the order, as any other they removed.
    func testWhatCameUpAndWasRemovedIsGone() {
        let s = store(["/journal", "/grain/calculator", "/exchange", "/locations", "/documents", "/trends"])
        var shown = Set(s.bottomTabs.filter(\.isChoosable))
        var chosen = s.arrangement(of: [.journal, .calculator, .exchange], shown: shown)
        shown.formUnion(chosen)
        XCTAssertEqual(chosen, [.journal, .calculator, .exchange, .documents])
        chosen = s.arrangement(of: [.journal, .calculator, .exchange], shown: shown)
        shown.formUnion(chosen)
        XCTAssertEqual(chosen, [.journal, .calculator, .exchange, .trends], "the next one, in the web's order")
        XCTAssertEqual(s.savedOrder(for: [.dashboard] + chosen, shown: shown),
                       ["/journal", "/grain/calculator", "/exchange", "/trends"])
    }

    /// Nothing waiting further along: a removal is a removal, and the list
    /// is what the person left.
    func testARemovalWithNothingFurtherIsJustARemoval() {
        let s = store(["/dashboard", "/farm-tasks", "/locations", "/journal", "/exchange"])
        XCTAssertEqual(s.pastTheBar, [])
        let shown = Set(s.bottomTabs)
        XCTAssertEqual(s.arrangement(of: [.locations, .exchange], shown: shown), [.locations, .exchange])
        XCTAssertEqual(s.arrangement(of: [.exchange, .locations, .journal], shown: shown), [.exchange, .locations, .journal],
                       "a reorder is drawn as the person left it")
    }

    /// «Запази» with nothing changed writes nothing: an account that never
    /// arranged its bar would otherwise give the web's bar the phone's
    /// default (`testAFirstSaveMergesIntoTheWebsDefault`). Read from the
    /// source, as the save's own test is: no test sends the PUT.
    func testASaveWithNothingChangedWritesNothing() throws {
        let source = SignOutHygieneTests.code(try String(contentsOf: URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Agrent/Tabs/TabCustomiserView.swift"), encoding: .utf8))
        let guardLine = try XCTUnwrap(source.range(of: "guard chosen != opened else { return dismiss() }"),
                                      "«Запази» writes the bar it opened on")
        let save = try XCTUnwrap(source.range(of: "await store.save([AppSurface.start] + chosen, shown: shown)"),
                                 "positive control: the save is where it was")
        XCTAssertLessThan(guardLine.lowerBound, save.lowerBound)
        XCTAssertTrue(source.contains("opened = chosen"), "nothing remembers the bar the editor opened on")
        // Every change goes through the preview.
        XCTAssertEqual(source.components(separatedBy: "change {").count - 1, 5,
                       "a change that skips `arrangement` would save a bar the editor never showed")
    }
}

@MainActor
final class CurrentUserTabOrderTests: XCTestCase {

    private func me(_ body: String) async throws -> CurrentUser {
        try await APIClient.shared.decode(Data(body.utf8), as: CurrentUser.self)
    }

    /// Exactly what production returned when this was written — the field
    /// had not deployed. Absent must behave as "never chosen".
    func testTheFieldBeingAbsentIsNotAFailure() async throws {
        let user = try await me("""
        {"user":{"id":"u","email":"e","name":"n","role":"OWNER"},
         "tenant":{"id":"t","name":"Agrent","slug":"agrent"}}
        """)
        XCTAssertNil(user.bottomTabOrder)
    }

    func testItIsReadFromInsideTheUserObject() async throws {
        let user = try await me("""
        {"user":{"id":"u","role":"OWNER","bottomTabOrder":["/trends","/journal"]}}
        """)
        XCTAssertEqual(user.bottomTabOrder, ["/trends", "/journal"])
    }

    /// Confirmed nested, so a value at the envelope root is NOT read —
    /// asserted rather than left ambiguous, because the earlier version
    /// accepted both and this is the behaviour that changed.
    func testTheEnvelopeRootIsNotReadAnyMore() async throws {
        let user = try await me("""
        {"user":{"id":"u","role":"OWNER"},"bottomTabOrder":["/news"]}
        """)
        XCTAssertNil(user.bottomTabOrder)
    }

    func testAnExplicitNullIsNil() async throws {
        let user = try await me("""
        {"user":{"id":"u","role":"OWNER","bottomTabOrder":null}}
        """)
        XCTAssertNil(user.bottomTabOrder)
    }

    func testAnExplicitEmptyArraySurvives() async throws {
        let user = try await me("""
        {"user":{"id":"u","role":"OWNER","bottomTabOrder":[]}}
        """)
        XCTAssertEqual(user.bottomTabOrder, [])
    }
}


/// A MECHANISATOR's bar, against the server's own middleware allowlist:
/// anything under `/api/t/{slug}/` outside
/// `farm-tasks|field-operations|tasks|locations|agro` is a 403
/// `operator_scope`.
@MainActor
final class OperatorTabsTests: XCTestCase {

    /// The ASYNC overrides (#195): they take this class's main-actor
    /// isolation, which XCTest's synchronous `setUp`/`tearDown` can't.
    override func tearDown() async throws {
        BottomTabsStore.shared.adopt(nil, isOperator: false)
        try await super.tearDown()
    }

    private func store(_ order: [String]?, isOperator: Bool) -> BottomTabsStore {
        let store = BottomTabsStore.shared
        store.adopt(order, isOperator: isOperator)
        return store
    }

    /// Which surfaces clear the server's operator allowlist
    /// (`farm-tasks|field-operations|tasks|locations|agro`).
    ///
    /// `farmRisk` joins them because its READINGS come from `/agro` and
    /// `/locations`, both allowed — a MECHANISATOR sees every parcel's
    /// vegetation and moisture. Only `/insurance` is outside, so the ask
    /// control is hidden for them and the screen is not. Knowing a field
    /// is stressed is field work; contacting an insurer is not.
    ///
    /// Written out literally on purpose: this test failed when Farm Risk
    /// was added, which is exactly what it is for — a new screen cannot
    /// reach the bar without somebody deciding whether an operator may
    /// hold it.
    func testTheOperatorAllowlistIsDecidedPerSurface() {
        let allowed = AppSurface.allCases.filter(\.isOperatorAllowed)
        XCTAssertEqual(Set(allowed), Set([.locations, .tasks, .farmRisk]))
        for blocked in [AppSurface.journal, .calculator, .exchange, .trends, .news] {
            XCTAssertFalse(blocked.isOperatorAllowed, blocked.rawValue)
        }
    }

    /// A tab whose screen 403s is not a tab, it is an error the person
    /// would read as the app being broken.
    func testAnOperatorNeverGetsAForbiddenTab() {
        let s = store(["/journal", "/exchange", "/grain/calculator",
                       "/locations", "/trends"], isOperator: true)
        XCTAssertEqual(s.bottomTabs, [.locations])
        XCTAssertFalse(s.overflow.contains(.journal))
        XCTAssertFalse(s.overflow.contains(.exchange))
    }

    /// Filtering must not leave an empty bar — the default is filtered too.
    func testAnOperatorWithNoPermittedChoiceGetsTheFilteredDefault() {
        let s = store(["/journal", "/exchange"], isOperator: true)
        XCTAssertEqual(s.bottomTabs, [.locations, .tasks])
        XCTAssertFalse(s.bottomTabs.isEmpty)
    }

    func testAnOperatorWhoNeverChoseGetsTheFilteredDefault() {
        XCTAssertEqual(store(nil, isOperator: true).bottomTabs, [.locations, .tasks])
    }

    /// THE ORDERING HAZARD. A role can change after a bar was saved, so
    /// the filter runs on read. The same stored array must produce
    /// different bars for the two roles with nothing migrated.
    func testTheSameSavedOrderResolvesDifferentlyPerRole() {
        let order = ["/journal", "/locations", "/exchange", "/farm-tasks"]
        // Everyone else: «Дом» in the middle, «Задачи» in the menu (#714, #802).
        XCTAssertEqual(store(order, isOperator: false).bottomTabs,
                       [.journal, .dashboard, .locations, .exchange])
        XCTAssertEqual(store(order, isOperator: true).bottomTabs,
                       [.locations, .tasks])
    }

    /// An owner loses nothing. A filter that fired for everyone would be
    /// the more damaging bug and would pass every test above.
    func testAnOwnerKeepsEverything() {
        let s = store(nil, isOperator: false)
        // Everything but the trial's four hubs, which are screens only while
        // its hub layout is in force (agri-saas ADR 0003).
        XCTAssertEqual(s.permitted, Set(AppSurface.allCases.filter { !$0.isHub }))
        XCTAssertEqual(s.bottomTabs, AppSurface.fallback(isOperator: false))
    }
}

@MainActor
final class OperatorRoleTests: XCTestCase {

    private func me(_ role: String?) -> CurrentUser {
        CurrentUser(id: "u", name: nil, email: nil, role: role)
    }

    func testOnlyMechanisatorIsAnOperator() {
        XCTAssertTrue(me("MECHANISATOR").isOperator)
        XCTAssertTrue(me("mechanisator").isOperator)
    }

    /// READER and AUDITOR are refused WRITES, and whether the same path
    /// lockdown applies to them was never stated. Extending an unverified
    /// rule takes screens away from people who could use them.
    func testRolesRefusedWritesAreNotAssumedToBeOperators() {
        XCTAssertFalse(me("READER").isOperator)
        XCTAssertFalse(me("AUDITOR").isOperator)
        XCTAssertFalse(me("OWNER").isOperator)
        XCTAssertFalse(me(nil).isOperator)
        // …while still being refused the write, which is a separate gate:
        // the server's tier, not the role (#312).
        XCTAssertFalse(CurrentUser(id: "u", name: nil, email: nil, role: "READER",
                                   permissions: .init(canWrite: false)).mayCreateOperations)
    }
}

/// The save refusal is keyed on `error.code`, never on the English.
final class TabOrderRefusalTests: XCTestCase {

    /// Exactly the envelope the server sends, from `toApiErrorResponse`.
    func testTheRefusalIsTranslatedFromItsCode() {
        let text = UserMessage.httpText(
            status: 400,
            code: "INVALID_TAB_ORDER",
            message: "order must be null, or an array of up to 12 unique non-empty ids.")
        XCTAssertEqual(text, "Подредбата на разделите не беше приета.")
    }

    /// The English must not leak even though it IS a real sentence and
    /// would therefore pass `isHumanSentence`. The code has to win.
    func testTheEnglishMessageIsNotShown() {
        let english = "order must be null, or an array of up to 12 unique non-empty ids."
        XCTAssertTrue(UserMessage.isHumanSentence(english),
                      "precondition: this would otherwise be rendered")
        XCTAssertFalse(
            UserMessage.httpText(status: 400, code: "INVALID_TAB_ORDER", message: english)
                .contains("order must be"))
    }

    /// The server's cap is 12 and this app's is 5. Quoting the server's
    /// number would state a rule the farmer is not subject to — they
    /// cannot build a twelve-item bar, because the editor stops at five.
    func testTheServersCapIsNotQuoted() {
        let text = UserMessage.httpText(
            status: 400, code: "INVALID_TAB_ORDER",
            message: "order must be null, or an array of up to 12 unique non-empty ids.")
        XCTAssertFalse(text.contains("12"))
        XCTAssertLessThan(AppSurface.capacity, 12)
    }

    /// An unrecognised code still falls back to the server's Bulgarian
    /// sentence — keying on codes must not make unknown refusals silent.
    /// Most of the API is still uncoded, so this is the common path, not the
    /// rare one. (English falls to the status sentence: owner, 2026-10-13.)
    func testAnUnknownCodeStillFallsBackToTheMessage() {
        XCTAssertEqual(
            UserMessage.httpText(status: 400, code: "SOME_FUTURE_CODE",
                                 message: "Нещо конкретно се обърка."),
            "Нещо конкретно се обърка.")
    }

    // MARK: - The gold «Дом» ring's size and place (owner, 2026-12-21)

    /// Centred on the item's icon-and-word block, as the other buttons are,
    /// and the block's height plus a margin: a 28 pt icon over a word ending
    /// 46 pt below its top makes a 54 pt ring centred 23 pt above the word's
    /// bottom.
    func testTheRingIsCentredOnTheItemsBlock() throws {
        let place = try XCTUnwrap(HomeRingGeometry.placement(iconTop: 100, labelBottom: 146))
        XCTAssertEqual(place.diameter, 46 + HomeRingGeometry.margin)
        XCTAssertEqual(place.aboveLabelBottom, 23)
    }

    /// Capped for a tall block, and no ring where the word is not below the
    /// icon.
    func testTheRingIsCappedAndNeedsTheWordBelowTheIcon() {
        XCTAssertEqual(HomeRingGeometry.placement(iconTop: 0, labelBottom: 200)?.diameter, HomeRingGeometry.maxDiameter)
        XCTAssertNil(HomeRingGeometry.placement(iconTop: 100, labelBottom: 100))
        XCTAssertNil(HomeRingGeometry.placement(iconTop: 100, labelBottom: 90))
    }

    // MARK: - Above the bar's glass (owner, 2026-12-20)

    /// «the home button gets darkened by the Liquid Glass on click»: the ring
    /// is the bar's sibling, above it, so the lens the bar swells on a press
    /// cannot draw over it — and it is hidden whenever the bar is.
    @MainActor
    func testTheRingSitsAboveTheBarAndHidesWithIt() {
        let screen = UIView(frame: CGRect(x: 0, y: 0, width: 400, height: 800))
        let bar = UITabBar(frame: CGRect(x: 0, y: 700, width: 400, height: 100))
        screen.addSubview(bar)
        let label = UILabel(frame: CGRect(x: 180, y: 40, width: 40, height: 14))
        label.text = AppSurface.start.label
        bar.addSubview(label)

        let ring = HomeRingHost()
        ring.pin(over: label, diameter: 54, centreAboveLabelBottom: 23, in: bar)
        XCTAssertTrue(ring.superview === screen, "the ring is in the bar's superview, not the bar")
        let order = screen.subviews
        XCTAssertGreaterThan(try XCTUnwrap(order.firstIndex(of: ring)), try XCTUnwrap(order.firstIndex(of: bar)),
                             "above the bar, where its glass cannot reach")
        XCTAssertFalse(ring.isHidden)

        bar.isHidden = true
        XCTAssertTrue(ring.isHidden, "a hidden bar hides the ring (the full-screen map)")
        bar.isHidden = false
        XCTAssertFalse(ring.isHidden)

        // Laid out over «Дом»: centred on its icon-and-word block.
        screen.layoutIfNeeded()
        let labelFrame = label.convert(label.bounds, to: screen)
        XCTAssertEqual(ring.frame.midX, labelFrame.midX, accuracy: 0.5)
        XCTAssertEqual(ring.frame.midY, labelFrame.maxY - 23, accuracy: 0.5)
    }
}
