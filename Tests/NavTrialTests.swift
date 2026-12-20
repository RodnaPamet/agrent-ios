import XCTest
@testable import Agrent

/// The bottom-bar trial (agri-saas ADR 0003, `nav.hub-trial`): two layouts for
/// the cohort, and the person's saved order left exactly as it was.
@MainActor
final class NavTrialTests: XCTestCase {

    override func tearDown() async throws {
        BottomTabsStore.shared.reset()
        try await super.tearDown()
    }

    private func decode(_ user: String) throws -> CurrentUser {
        let json = #"{"user":{"id":"u1","role":"OWNER"\#(user)}}"#
        return try JSONDecoder().decode(CurrentUser.self, from: Data(json.utf8))
    }

    // MARK: - /me

    func testMeCarriesTheLayout() throws {
        XCTAssertEqual(try decode(#","navTrialLayout":"HUBS""#).navTrialLayout, .hubs)
        XCTAssertEqual(try decode(#","navTrialLayout":"USAGE""#).navTrialLayout, .usage)
        // Outside the cohort the server sends null; a server before the field
        // sends nothing; both are «no trial».
        XCTAssertNil(try decode(#","navTrialLayout":null"#).navTrialLayout)
        XCTAssertNil(try decode("").navTrialLayout)
    }

    /// A value this build does not know costs the trial, never the `/me`.
    func testAnUnknownLayoutIsNoTrial() throws {
        let user = try decode(#","navTrialLayout":"SOMETHING_NEW""#)
        XCTAssertEqual(user.id, "u1", "positive control: the rest decoded")
        XCTAssertNil(user.navTrialLayout)
    }

    /// The farm's role replaces the person's in `inFarm`; the trial is the
    /// person's and rides along.
    func testTheLayoutSurvivesAFarmSwitch() throws {
        let user = try decode(#","navTrialLayout":"HUBS""#)
        XCTAssertEqual(user.inFarm(role: "EDITOR").navTrialLayout, .hubs)
    }

    // MARK: - The bar

    func testLayoutAIsTheFiveMostOpenedWithDomInTheMiddle() {
        let store = BottomTabsStore.shared
        store.adopt(nil, isOperator: false, trial: .usage)
        XCTAssertEqual(store.bottomTabs, [.locations, .journal, .dashboard, .exchange, .calculator])
    }

    func testLayoutBIsTheHubs() {
        let store = BottomTabsStore.shared
        store.adopt(nil, isOperator: false, trial: .hubs)
        XCTAssertEqual(store.bottomTabs, [.hubHome, .hubField, .exchange, .hubConversations, .hubProfile])
        XCTAssertEqual(store.bottomTabs.map(\.rawValue),
                       ["/hubs/home", "/hubs/field", "/exchange", "/hubs/conversations", "/hubs/profile"],
                       "the web's hub paths, verbatim")
        // Every screen off the bar is still in the menu — and the hubs are not.
        let menu = Set(store.overflow)
        XCTAssertTrue(menu.isSuperset(of: [.journal, .locations, .tasks, .dashboard, .calculator]))
        XCTAssertFalse(menu.contains { $0.isHub })
    }

    /// THE RULE the trial is built on: the saved order is neither applied nor
    /// written, and comes back untouched when the trial ends.
    func testTheSavedOrderIsNotTheTrials() {
        let store = BottomTabsStore.shared
        let saved = ["/trends", "/journal", "/news"]
        store.adopt(saved, isOperator: false)
        let own = store.bottomTabs
        XCTAssertNotEqual(own, NavTrialLayout.hubs.bar, "positive control: the person's bar differs")

        store.adopt(saved, isOperator: false, trial: .hubs)
        XCTAssertEqual(store.bottomTabs, NavTrialLayout.hubs.bar)
        XCTAssertEqual(store.storedForTesting, saved)

        store.adoptTrial(.usage)
        XCTAssertEqual(store.storedForTesting, saved)

        // `/me` says nil: the flag is off, or the person left the cohort.
        store.adopt(saved, isOperator: false, trial: nil)
        XCTAssertEqual(store.bottomTabs, own)
        XCTAssertEqual(store.storedForTesting, saved)
    }

    /// «Долна лента» during the trial arranges the person's own bar: a save
    /// merges into what they had, not into the trial's hubs.
    func testAnEditDuringTheTrialIsOfTheSavedOrder() {
        let store = BottomTabsStore.shared
        store.adopt(["/dashboard", "/farm-tasks", "/journal", "/exchange"], isOperator: false, trial: .hubs)
        let order = store.savedOrder(for: [.start, .journal, .trends])
        XCTAssertFalse(order.contains { $0.hasPrefix("/hubs/") }, "a hub reached the saved order: \(order)")
        XCTAssertTrue(order.contains("/farm-tasks"), "the web's «Задачи» kept its place")
        XCTAssertFalse(order.contains("/exchange"), "Борса was on the person's bar and is now removed")
    }

    /// A mechanisator's one screen is not the trial's to change.
    func testAMechanisatorIsUntouched() {
        let store = BottomTabsStore.shared
        store.adopt(nil, isOperator: true, trial: .hubs)
        XCTAssertEqual(store.bottomTabs, AppSurface.operatorFallback)
        XCTAssertFalse(store.permitted.contains { $0.isHub })
    }

    /// Outside the hub layout the hubs are on neither the bar nor the menu.
    func testHubsExistOnlyInTheHubLayout() {
        let store = BottomTabsStore.shared
        store.adopt(nil, isOperator: false)
        XCTAssertFalse(store.permitted.contains { $0.isHub })
        store.adoptTrial(.usage)
        XCTAssertFalse(store.permitted.contains { $0.isHub })
        store.adoptTrial(.hubs)
        XCTAssertTrue(store.permitted.isSuperset(of: [.hubHome, .hubField, .hubConversations, .hubProfile]))
        XCTAssertFalse(AppSurface.allCases.contains { $0.isHub && $0.isChoosable })
    }

    // MARK: - The switch

    func testTheSwitchMovesTheBarAndKeepsTheServersAnswer() async {
        let store = BottomTabsStore.shared
        store.adopt(nil, isOperator: false, trial: .usage)
        var sent: [NavTrialLayout] = []
        let trial = NavTrialSwitch(store: store) { sent.append($0); return $0 }
        await trial.set(.hubs)
        XCTAssertEqual(sent, [.hubs])
        XCTAssertEqual(store.trialLayout, .hubs)
        XCTAssertEqual(store.bottomTabs, NavTrialLayout.hubs.bar)
        XCTAssertFalse(trial.showsFailure)
    }

    func testARefusalPutsTheBarBack() async {
        struct Refused: Error {}
        let store = BottomTabsStore.shared
        store.adopt(nil, isOperator: false, trial: .usage)
        let trial = NavTrialSwitch(store: store) { _ in throw Refused() }
        await trial.set(.hubs)
        XCTAssertEqual(store.trialLayout, .usage)
        XCTAssertTrue(trial.showsFailure)
        XCTAssertNotNil(trial.failure)
    }

    /// Outside the trial there is nothing to switch, and nothing is sent.
    func testNoTrialNoWrite() async {
        let store = BottomTabsStore.shared
        store.adopt(nil, isOperator: false)
        var sent = 0
        let trial = NavTrialSwitch(store: store) { sent += 1; return $0 }
        await trial.set(.hubs)
        XCTAssertEqual(sent, 0)
        XCTAssertNil(store.trialLayout)
    }

    func testTheAPIPathIsTheServers() {
        XCTAssertEqual(NavTrialAPI.path, "/api/account/nav-trial")
        XCTAssertEqual(NavTrialAPI.flag, "nav.hub-trial")
        XCTAssertEqual(NavTrialLayout.allCases.map(\.rawValue), ["USAGE", "HUBS"])
    }
}
