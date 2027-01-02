import UIKit
import XCTest

/// Screenshots of REAL screens at whatever accessibility settings the device
/// is carrying — the thing issue #97 was written on the assumption nobody
/// could do here.
///
/// ── The assumption, and where it is wrong ──
///
/// #97 says the simulator "cannot be driven from this machine (no assistive
/// access, no `simctl` input verb)". Both halves of that are true and neither
/// one covers XCUITest. A UI test does not synthesise touches through
/// assistive access; the test runner is a second process that talks to the
/// app over the accessibility server, which is how `tap()` reaches a tab bar
/// button with Switch Control and Voice Control both switched off. `simctl`
/// having no `input` verb says nothing about it.
///
/// What #97 IS right about is that nothing here can check a GESTURE. This
/// file taps where a finger would land and photographs the result; it cannot
/// tell you whether a drag across Борса announces each oblast, whether Switch
/// Control can reorder the bottom bar, or whether the recogniser answers to
/// «Изпрати». Those need the phone. Which of #97's 20 items this touches and
/// which it cannot is written out in a comment on that issue — `gh issue view
/// 97 --comments` — rather than in a document that lives outside the repo.
///
/// ── What it photographs: FIXTURES, not the farm (agrent-ios#115) ──
///
/// The app is launched with `AGRENT_UITEST_FIXTURES`, the DEBUG-only seam in
/// `Agrent/Debug/UITestSeam.swift`. Under it the app skips `SignInView`,
/// hands `APIClient` stub tokens that never leave the process, and
/// `FixtureURLProtocol` answers every GET from `Tests/Fixtures` and every
/// write with `501 WRITE_REFUSED` — before URLSession opens a socket.
///
/// Until #115 this suite had no seam. It launched bare, relied on the
/// simulator's Keychain already holding the owner's token, and every capture
/// was a live read of the production tenant. That had two costs, and the
/// second is why it changed:
///
///   1. It needed a simulator somebody had signed in on, so it could not run
///      anywhere else — a precondition this file used to fail loudly on.
///   2. It could not photograph MESSAGING at all. Opening a conversation
///      POSTs a mark-read that another farm sees, and a stray tap on
///      «Съобщение до продавача» opens a thread in another farm's inbox. A
///      read-only suite against production had to stay out of those screens.
///
/// The trade the owner accepted: the screenshots are now renders of
/// SYNTHETIC payloads of the right shape. They evidence layout, contrast and
/// Dynamic Type; they are no longer evidence of what the live tenant holds.
/// The #97 coverage comment says which checklist items that changes.
///
/// ── Read-only, STILL, even though nothing could land ──
///
/// Every write is refused by the seam, so a mistaken tap here would reach
/// nothing. The suite still taps no save, send, close, block, retract,
/// «Изпрати» or «Съобщение до …», and nothing should be added that does: a
/// suite whose safety is ONE mechanism is a suite that becomes unsafe the day
/// somebody runs it with that mechanism off. `assertSeamActive` is the check
/// that it is on.
///
/// Output still goes outside the repository (`scripts/a11y-shots.sh`), now
/// for tidiness rather than secrecy: the captures carry only fixture data,
/// plus Apple's satellite imagery of the fixture's made-up coordinates.
@MainActor
final class A11yShotsTests: XCTestCase {

    /// `UITestSeam.launchArgument`, COPIED — the one place it is.
    ///
    /// A UI test bundle runs in its own process and cannot link the app, so
    /// it cannot read the constant. If the two ever disagree the app opens on
    /// `SignInView`, and `assertSeamActive` fails naming this property.
    private static let seamArgument = "AGRENT_UITEST_FIXTURES"
    /// `UITestSeam.offlineArgument`, copied for the same reason.
    private static let offlineArgument = "AGRENT_UITEST_OFFLINE"
    /// `UITestSeam.operatorArgument`, copied for the same reason: the
    /// fixture person is a MECHANISATOR (#465).
    private static let operatorArgument = "AGRENT_UITEST_OPERATOR"
    /// `UITestSeam.deliveryArgument`: the assistant's answer prepares a
    /// delivery, and the delivery saves (#905).
    private static let deliveryArgument = "AGRENT_UITEST_DELIVERY"
    /// `UITestSeam.assistantPageArgument` and `assistantChoicesArgument`:
    /// the assistant opens a page, or offers a few (#909).
    private static let assistantPageArgument = "AGRENT_UITEST_ASSISTANT_PAGE"
    private static let assistantChoicesArgument = "AGRENT_UITEST_ASSISTANT_CHOICES"
    private static let assistantRepliesArgument = "AGRENT_UITEST_ASSISTANT_REPLIES"
    /// `UITestSeam.assistantFormsArgument`: three prepared forms (#907).
    private static let assistantFormsArgument = "AGRENT_UITEST_ASSISTANT_FORMS"
    /// `UITestSeam.deliveryLostArgument`: its answer never comes.
    private static let deliveryLostArgument = "AGRENT_UITEST_DELIVERY_LOST"
    /// `UITestSeam.emptyStockArgument`: nothing in «Склад» yet.
    private static let emptyStockArgument = "AGRENT_UITEST_EMPTY_STOCK"
    /// `UITestSeam.linkOnReturnPrefix`, copied for the same reason: a
    /// notification's link, opened as the app comes back from Home (#714).
    private static let linkOnReturnPrefix = "AGRENT_UITEST_LINK_ON_RETURN="
    /// The fixture farm's task `FixtureCatalogue.fixtureTaskID`, as a task's
    /// notification names it (`PushLink`).
    private static let fixtureTaskLink = "/t/agrent/farm-tasks/tsk_fixture_2"

    /// «НАЧАЛО»'S BLOCKS, PINNED — in the argument domain, which is volatile.
    ///
    /// `DashboardPreferences` reads `dashboard.blocks` from UserDefaults, and
    /// the simulator keeps whatever somebody last chose in the picker. The
    /// first seam run photographed «Последни записи» and «Моите задачи» only,
    /// so the items #97 settles from this capture were not on it. `-key
    /// value` puts the blocks in NSArgumentDomain for THIS process only.
    ///
    /// The set is «Дом»'s (#715), spelled as `DashboardBlock.defaultOrder`'s
    /// raw values and copied for the same can-not-link reason as
    /// `seamArgument`. The one-time reset's flag rides along, so the app
    /// takes the pinned arrangement as one made after the reset and writes
    /// nothing to its defaults either way: the next manual launch sees the
    /// simulator's own choice.
    private static let homeBlocks = [
        "-dashboard.blocks", "(news, weather, grainPrice, costs, notices, mzhDocuments, campaign, tasks)",
        "-dashboard.nachaloSet2026", "YES",
        "-dashboard.notices2026", "YES",
        "-dashboard.noticesUnderCosts2026", "YES",
    ]

    /// A failed step leaves the app on an unknown screen, and the screenshots
    /// taken after it would be of that screen under the previous one's name.
    override func setUp() {
        continueAfterFailure = false
    }

    /// One test, not three. Each `xcodebuild test` invocation is a fresh
    /// install and launch — 29 to 41 seconds across the eight runs measured on
    /// 2026-09-26 — and the matrix in `scripts/a11y-shots.sh` already pays that
    /// once per SETTING. Three test methods would pay it per screen as well.
    /// The corner buttons step aside while a page scrolls down and come back
    /// on the way up (owner, 2026-11-26). On the agronomic calendar, a list
    /// long enough to scroll on every phone: two flicks down must take
    /// «Назад» away, and a short drag back up, which stops well short of
    /// the top where the buttons always show, must bring it back.
    func testCornerButtonsStepAsideWhileScrollingDown() {
        let app = XCUIApplication()
        app.launchArguments.append(Self.seamArgument)
        app.launch()
        XCTAssertFalse(app.buttons["Вход с Google"].waitForExistence(timeout: 3),
                       "the app is on SignInView, so the UI test seam is OFF")
        XCTAssertTrue(openMenu(app), "no «Меню»")
        XCTAssertTrue(tapMenuRow("Календари", in: app), "no «Календари» in the menu")
        let row = app.staticTexts["Агрономически календар"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10), "no agronomic calendar row")
        row.tap()

        let back = app.buttons["Назад"].firstMatch
        XCTAssertTrue(back.waitForExistence(timeout: 10), "no «Назад» on the calendar")
        let list = app.collectionViews.firstMatch
        XCTAssertTrue(list.waitForExistence(timeout: 10), "the calendar is not a list")

        list.swipeUp()
        list.swipeUp()
        Thread.sleep(forTimeInterval: 1)
        capture("autohide-1-down", app: app)
        XCTAssertTrue(back.waitForNonExistence(timeout: 3), "«Назад» stayed while scrolling down")

        let from = list.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.45))
        let to = list.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.6))
        from.press(forDuration: 0.05, thenDragTo: to)
        XCTAssertTrue(back.waitForExistence(timeout: 3), "«Назад» did not come back on the way up")
        capture("autohide-2-up", app: app)
    }

    /// App Store screenshots (owner, 2026-11-26): the screens a listing
    /// shows, each from a FRESH launch on synthetic data, opened from the bar
    /// or the menu — so no screen depends on finding a way back from the one
    /// before it, which is where the long walk keeps breaking. Attachments are
    /// named `AS-<n>-<screen>`; export them from the result bundle.
    func testAppStoreScreens() {
        // `deeper`: a row to open first, where the screen itself is only a
        // list leading to the thing worth showing (the block's map, the
        // agronomic calendar).
        let screens: [(name: String, label: String, deeper: String?)] = [
            // «Дом», the first tab and the screen the app opens on since
            // #714 (owner, 2026-12-03); «Табло» before. «Задачи» is a menu
            // screen now, and the loop below finds it there.
            ("AS-1-home", "Дом", nil),
            ("AS-2-karta", "Карта", "Synthetic Land"),
            ("AS-3-dnevnik", "Дневник", nil),
            ("AS-4-zadachi", "Задачи", nil),
            ("AS-5-kalendari", "Календари", "Агрономически календар"),
            ("AS-6-borsa", "Борса", nil),
        ]
        for screen in screens {
            let app = XCUIApplication()
            app.launchArguments.append(Self.seamArgument)
            app.launchArguments += Self.homeBlocks
            // A listing shows the app, not iOS's one-time invitation to turn
            // on notifications, which «Дом» carries until it is answered
            // (#714). Argument domain only: nothing is written to defaults.
            app.launchArguments += ["-push.cardClosed", "YES"]
            app.launch()
            // Not `assertSeamActive`: on iPad the tabs are iPadOS's floating
            // bar at the top, which XCUITest does not report as a tab bar.
            // The sign-in screen's absence is what rules out the live app.
            XCTAssertFalse(app.buttons["Вход с Google"].waitForExistence(timeout: 3),
                           "the app is on SignInView, so the UI test seam is OFF")
            let barTab = labelled(screen.label, in: app.tabBars.buttons)
            let topTab = labelled(screen.label, in: app.buttons)
            if barTab.waitForExistence(timeout: 8) {
                barTab.tap()
            } else if topTab.exists, topTab.isHittable {
                topTab.tap()
            } else {
                XCTAssertTrue(openMenu(app), "no «Меню» for \(screen.label)")
                XCTAssertTrue(tapMenuRow(screen.label, in: app), "«\(screen.label)» is in neither the bar nor the menu")
            }
            XCTAssertTrue(app.navigationBars.firstMatch.waitForExistence(timeout: 20), "«\(screen.label)» showed nothing")
            if screen.label == "Карта" { showBlocks(app) }
            if let deeper = screen.deeper {
                let row = app.buttons.containing(NSPredicate(format: "label CONTAINS %@", deeper)).firstMatch
                let cell = app.staticTexts[deeper].firstMatch
                if row.waitForExistence(timeout: 10) { row.tap() } else if cell.waitForExistence(timeout: 5) { cell.tap() }
                Thread.sleep(forTimeInterval: 3)
            }
            Thread.sleep(forTimeInterval: 5)
            capture(screen.name, app: app)
            app.terminate()
        }
    }

    func testCaptureTheScreensThatCarryTheChecklist() {
        let app = XCUIApplication()
        app.launchArguments.append(Self.seamArgument)
        // «Дом»'s set, pinned (`homeBlocks`).
        app.launchArguments += Self.homeBlocks
        app.launch()

        assertSeamActive(app)

        // ── ONE capture, when a change needs only its own screen ──
        //
        // `ONLY=<name> scripts/a11y-shots.sh` arrives here as `A11Y_ONLY` —
        // the `TEST_RUNNER_` channel the old `ROW=` knob used. The seam and
        // the fixture world are still asserted first: a targeted run is no
        // less able to be pointed at production than a full one. Unknown
        // names FAIL rather than fall through to the full walk, so a typo
        // cannot quietly cost a run of every screen.
        if let only = Self.only {
            // The fixture world is told by Дневник's rows, and the app opens
            // on «Дом» (#714).
            openJournal(app)
            assertFixtureWorld(app)
            switch only {
            // In the menu on the phone, never on the bar (#714).
            case "08-tasks": captureFromMenu("08-tasks", label: "Задачи", app: app)
            // «Дом» (#714), its set of blocks (#715), from its tab.
            case "07-dashboard": captureStart(app)
            case "09-overhead-costs": captureOverheadCosts(app)
            case "09a-crop-costs": captureCropCosts(app)
            case "01b-farm-record": captureFarmRecordSheet(app)
            case "01c-journal-filter": captureJournalFilter(app)
            case "01e-journal-treatment", "01g-treatment-correction", "01i-treatment-trail",
                 "01j-treatment-correction-areas":
                captureJournalTreatment(app)
            case "17-new-entry", "17b-new-activity": captureNewEntryForm(app)
            case "01k-activity-correction", "01l-activity-correction-check", "01m-activity-correction-parcels",
                 "01n-journal-harvest":
                captureActivityCorrection(app)
            case "19-admin-prices": captureAdminPrices(app)
            case "19c-public-profile": capturePublicProfile(app)
            case "04-parcel-map-orthophoto":
                openTheLocation(app)
                XCTAssertTrue(app.navigationBars.buttons.firstMatch.waitForExistence(timeout: 20),
                              "the location did not push a screen")
                captureOrthophotoMap(app)
            case "18-operation-typed-product":
                openTheLocation(app)
                captureOperationSheet(app)
            case "08b-task-parcel-lines": captureFieldOperationTask(app)
            case "08d-task-parcels": captureTaskParcels(app)
            case "06-news": captureNews(app)
            case "16-profile": captureProfile(app)
            case "17-farm-wizard": captureFarmWizard(app)
            case "09d-farm-search":
                openTheExchange(app)
                captureFarmSearch(app)
            case "13-listing-message-party":
                openTheExchange(app)
                captureListingWithMessageParty(app)
            default: XCTFail("A11Y_ONLY=\(only) names no capture this suite can run alone")
            }
            return
        }

        // «Дом», the launch screen since #714 (owner, 2026-12-03): the
        // first tab, selected, and «Задачи» nowhere on the bar.
        assertOpensOnStart(app)
        captureStart(app)

        // Дневник, where `captureTabOrMenu` left the walk. #97 asks whether a
        // list row stacks at AX sizes and whether the `·` between the values
        // disappears with it; this row is `JournalRow` → `AdaptiveRow` →
        // `MetaRow`, the exact shape PR #93 changed.
        capture("01-journal", app: app)
        assertFixtureWorld(app)
        captureFarmRecordSheet(app)
        captureJournalFilter(app)
        captureJournalTreatment(app)
        captureActivityCorrection(app)
        captureNewEntryForm(app)

        // ── The screens reached from the menu, done BEFORE Локации ──
        //
        // Локации pushes into a location and then cycles the map mode, so it
        // ends two screens deep with `@AppStorage` state to restore. Doing the
        // menu screens first means every one of them starts from the same
        // place — the Дневник root — and a failure in one cannot leave the next
        // somewhere unexpected.
        //
        // Риск and Новини are NOT tabs by default, and Задачи never is on the
        // phone (#714): the bottom bar comes from /api/auth/me and holds five
        // of twelve surfaces, so these live in `tabs.overflow` and open as
        // sheets from the menu. Админ is an unconditional menu row. That means
        // the menu is the only read-only route to them — moving a surface into
        // the bar goes through `BottomTabsStore.save()`, which is a PUT.
        // «Дом» was photographed from its tab above.
        captureFromMenu("05-risk", label: "Риск", app: app)
        captureNews(app)
        captureAdmin(app)
        captureProfile(app)
        captureFarmWizard(app)

        // Задачи is a menu screen on the phone (#714), whatever the bar holds.
        captureFromMenu("08-tasks", label: "Задачи", app: app)
        captureCropCosts(app)
        captureOverheadCosts(app)
        captureFieldOperationTask(app)
        captureTaskParcels(app)

        // Борса, and from it the messaging screens #114 built and #115 made
        // photographable. Its own method because it goes four screens deep.
        captureExchangeAndMessaging(app)

        // Локации → a location's map: the one #97 calls "the one that matters
        // most", because Increase Contrast is what switches the near-solid
        // fill on and the label outline is the answer to it.
        XCTAssertTrue(app.tabBars.buttons["Карта"].waitForExistence(timeout: 10),
                      "no «Карта» button in the tab bar")
        app.tabBars.buttons["Карта"].tap()
        showBlocks(app)

        // A fixture answers in milliseconds, so this wait is for the push and
        // the first layout rather than a network. Kept at 20s anyway: it
        // costs nothing on a pass, and a first launch on a cold simulator is
        // slower than anyone expects.
        XCTAssertTrue(app.cells.firstMatch.waitForExistence(timeout: 20),
                      "Локации showed no rows within 20s — locations-list.json did not load")
        capture("02-locations", app: app)

        // THE ONE LOCATION. `locations-list.json` holds exactly one —
        // «Synthetic Land», three parcels: one with four holes, one plain, one
        // with no geometry. There used to be a `ROW=` knob here to pick the
        // owner's real farm over a sample field on the live tenant; in the
        // fixture world there is nothing to pick between, so it is gone.
        app.cells.firstMatch.tap()

        // There is no element to wait on inside either map — the satellite
        // modes are one MapKit view (the orthophoto replaced the Canvas), and both
        // are one opaque rectangle. The navigation bar's back button is the
        // closest thing to a signal that the push completed. The parcels come
        // from a fixture, but the SATELLITE tiles are still Apple's, fetched by
        // MapKit outside the seam (see `FixtureURLProtocol`'s header).
        XCTAssertTrue(app.navigationBars.buttons.firstMatch.waitForExistence(timeout: 20),
                      "the location did not push a screen")
        // A fixed wait, and it is a guess rather than a measurement: nothing
        // published by the map says "the tiles are drawn". If a capture
        // comes out blank this is the number to raise.
        Thread.sleep(forTimeInterval: 6)
        capture("03-parcel-map-precise", app: app)

        captureOrthophotoMap(app)
        captureOperationSheet(app)
    }

    /// Локации → the fixture world's one location, for a capture run alone
    /// (`ONLY=18-operation-typed-product`); the full walk is already there.
    /// The + on «Задачи» opens the task library first (#824); «Празна задача»,
    /// its top row, opens the empty form these flows start from.
    private func chooseBlankTask(_ app: XCUIApplication) {
        let blankTask = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Празна задача")).firstMatch
        XCTAssertTrue(blankTask.waitForExistence(timeout: 10), "the + opened no task library")
        blankTask.tap()
    }

    private func openTheLocation(_ app: XCUIApplication) {
        XCTAssertTrue(app.tabBars.buttons["Карта"].waitForExistence(timeout: 10),
                      "no «Карта» button in the tab bar")
        app.tabBars.buttons["Карта"].tap()
        showBlocks(app)
        XCTAssertTrue(app.cells.firstMatch.waitForExistence(timeout: 20),
                      "Локации showed no rows within 20s — locations-list.json did not load")
        app.cells.firstMatch.tap()
        XCTAssertTrue(app.navigationBars.buttons.firstMatch.waitForExistence(timeout: 20),
                      "the location did not push a screen")
    }

    /// «Карта» opens on «По землища» (#843); a test that goes to a block taps
    /// «Блокове» first. Harmless where the switch is not there.
    private func showBlocks(_ app: XCUIApplication) {
        let blocks = app.buttons["Блокове"]
        if blocks.waitForExistence(timeout: 10) { blocks.tap() }
    }

    // MARK: - The spray sheet's typed product (agrent-ios#237)

    /// A parcel row's operation sheet with a NEW product typed: the farm's own
    /// products offered under the field, and the «Нов продукт» section the
    /// server needs for a name it will create. Opened, typed into,
    /// photographed and cancelled — «Запиши» would be a write, and the first
    /// real one is the owner's (the seam would answer it 501 regardless).
    ///
    /// «синтетичен» is part of both of `items.json`'s own products and the
    /// whole of neither, so one capture holds the suggestions AND the
    /// registration fields. Starts on a location's map.
    private func captureOperationSheet(_ app: XCUIApplication) {
        let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "SYNTH-1")).firstMatch
        // Dragged from near the bottom, on the list: a swipe from the middle
        // would land on the map and pan it instead of scrolling the page.
        for _ in 0..<4 where !(row.exists && row.isHittable) {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.85))
                .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.45)))
        }
        XCTAssertTrue(row.waitForExistence(timeout: 10),
                      "no parcel row for SYNTH-1 — may the fixture person not record operations?")
        row.tap()

        // A row opens the parcel's history since #387 (owner, 2026-10-21),
        // and «Ново мероприятие» is there.
        XCTAssertTrue(app.navigationBars["История"].waitForExistence(timeout: 10),
                      "the parcel row opened no history")
        // Its risk (owner, 2026-10-29), in «Какво» under «Къде» since the page
        // took the journal's questions (owner, 2026-12-20, #801): scrolled to.
        let risk = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label BEGINSWITH %@", "Риск, зеленина")).firstMatch
        for _ in 0..<5 where !risk.exists { app.swipeUp() }
        XCTAssertTrue(risk.waitForExistence(timeout: 10), "the parcel from Карта shows no «Риск»\n\(app.debugDescription)")
        Thread.sleep(forTimeInterval: 1)
        capture("18a-parcel-history-from-map", app: app)

        // Its tasks (#462, owner 2026-10-29): the card under «Риск», then
        // «Текущи» and «Архив», then back for «Ново мероприятие».
        let tasksCard = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label BEGINSWITH %@", "Задачи, 2 текущи")).firstMatch
        // «Риск» above it is taller than half a Pro Max screen (#707).
        reveal(tasksCard, in: app)
        XCTAssertTrue(tasksCard.waitForExistence(timeout: 10),
                      "the parcel from Карта shows no «Задачи» card\n\(app.debugDescription)")
        tasksCard.tap()
        XCTAssertTrue(app.navigationBars["Задачи"].waitForExistence(timeout: 10), "the «Задачи» card opened no list")
        let current = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label BEGINSWITH %@", "Пръскане срещу плевели")).firstMatch
        XCTAssertTrue(current.waitForExistence(timeout: 10), "«Текущи» shows no current task")
        Thread.sleep(forTimeInterval: 1)
        capture("18c-parcel-tasks", app: app)

        // Its «+» (owner, 2026-11-06): «Нова задача», top right, with this
        // parcel already chosen on «Парцели». Cancelled there: nothing is
        // written.
        assertRightmostInBar("Нова задача", app: app)
        app.navigationBars["Задачи"].buttons["Нова задача"].tap()
        // The task library first (#824): «Празна задача» above the farm's
        // templates and the standard tasks (task-templates.json).
        XCTAssertTrue(app.navigationBars["Библиотека със задачи"].waitForExistence(timeout: 10),
                      "the + opened no task library")
        let blankTask = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Празна задача")).firstMatch
        XCTAssertTrue(blankTask.waitForExistence(timeout: 10), "the library has no «Празна задача»")
        XCTAssertTrue(app.staticTexts["Синтетичен шаблон"].waitForExistence(timeout: 10),
                      "the library shows no farm template — task-templates.json")
        XCTAssertLessThan(blankTask.frame.minY, app.staticTexts["Синтетичен шаблон"].frame.minY,
                          "«Празна задача» is not above the farm's templates")
        Thread.sleep(forTimeInterval: 1)
        capture("18c1-task-library", app: app)
        blankTask.tap()
        XCTAssertTrue(app.navigationBars["Нова задача"].waitForExistence(timeout: 10), "«Празна задача» opened no «Нова задача»")
        let taskTitle = app.textFields.firstMatch
        XCTAssertTrue(taskTitle.waitForExistence(timeout: 10), "no «Заглавие»")
        taskTitle.tap()
        taskTitle.typeText("Синтетична задача")
        app.buttons["Напред"].tap()
        let chosen = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'SYNTH-1'")).firstMatch
        XCTAssertTrue(chosen.waitForExistence(timeout: 15), "the parcel's block wasn't listed\n\(app.debugDescription)")
        XCTAssertTrue(chosen.isSelected, "the parcel the + was on is not chosen")
        Thread.sleep(forTimeInterval: 1)
        capture("18c2-parcel-new-task", app: app)
        app.navigationBars["Парцели"].buttons["Отказ"].tap()
        XCTAssertTrue(app.navigationBars["Задачи"].waitForExistence(timeout: 10), "«Отказ» did not close «Нова задача»")

        // «Изтрий» here too (owner, 2026-10-30), as on Задачи: the question,
        // then «Отмени» inside the window, so no delete is ever built.
        let deletable = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Заявка за анализ на почвата'")).firstMatch
        XCTAssertTrue(deletable.waitForExistence(timeout: 10), "no deletable task on «Текущи»")
        deletable.swipeLeft()
        let delete = app.buttons["Изтрий"]
        XCTAssertTrue(delete.waitForExistence(timeout: 5), "the parcel's task offered no «Изтрий»\n\(app.debugDescription)")
        delete.tap()
        let question = app.alerts["Сигурни ли сте, че искате да изтриете задачата?"]
        XCTAssertTrue(question.waitForExistence(timeout: 3), "«Изтрий» asked nothing")
        question.buttons["Изтрий"].tap()
        let undo = app.buttons["Отмени"]
        XCTAssertTrue(undo.waitForExistence(timeout: 3), "no «Отмени» after «Изтрий»")
        XCTAssertFalse(deletable.exists, "the task stayed in the parcel's list")
        capture("18f-parcel-task-undo", app: app)
        undo.tap()
        XCTAssertTrue(deletable.waitForExistence(timeout: 5), "«Отмени» did not bring the task back")

        app.buttons["Архив"].tap()
        let archived = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label BEGINSWITH %@", "Дискуване след жътва")).firstMatch
        XCTAssertTrue(archived.waitForExistence(timeout: 10), "«Архив» shows no finished task")
        Thread.sleep(forTimeInterval: 1)
        capture("18d-parcel-tasks-archive", app: app)
        goBack(app)
        XCTAssertTrue(app.navigationBars["История"].waitForExistence(timeout: 10), "no way back to the parcel")

        // Its comments (#465): a comment and a closing note, newest first.
        let commentsCard = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label BEGINSWITH %@", "Коментари, 2 коментара")).firstMatch
        XCTAssertTrue(commentsCard.waitForExistence(timeout: 10),
                      "the parcel shows no «Коментари» card\n\(app.debugDescription)")
        commentsCard.tap()
        XCTAssertTrue(app.navigationBars["Коментари"].waitForExistence(timeout: 10), "the card opened no list")
        let note = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label BEGINSWITH %@", "При затваряне на задачата")).firstMatch
        XCTAssertTrue(note.waitForExistence(timeout: 10), "the closing note is not listed")
        Thread.sleep(forTimeInterval: 1)
        capture("18e-parcel-comments", app: app)
        // Its «+» (owner, 2026-11-06): a note on the parcel itself.
        // Typed and cancelled: a note is a write.
        assertRightmostInBar("Нов коментар", app: app)
        app.navigationBars["Коментари"].buttons["Нов коментар"].tap()
        XCTAssertTrue(app.navigationBars["Нов коментар"].waitForExistence(timeout: 10), "the + opened no form")
        let noteField = app.textViews.firstMatch.exists ? app.textViews.firstMatch : app.textFields.firstMatch
        noteField.tap()
        noteField.typeText("Синтетична бележка за парцела")
        XCTAssertTrue(app.navigationBars["Нов коментар"].buttons["Запази"].isEnabled, "a typed note cannot be saved")
        Thread.sleep(forTimeInterval: 1)
        capture("18e2-parcel-new-note", app: app)
        app.navigationBars["Нов коментар"].buttons["Отказ"].tap()
        goBack(app)
        XCTAssertTrue(app.navigationBars["История"].waitForExistence(timeout: 10), "no way back to the parcel")
        // Each section's «+», the bar's rightmost (owner, 2026-11-06).
        // РЕКОЛТИ's and ПЛЕВЕЛИ's forms are opened, filled and cancelled:
        // «Запази» would be a write, and the seam refuses it anyway.
        openSection("Реколти,", list: "Реколти", in: app)
        // Two choices behind Реколти's «+» (owner, 2026-11-06): crop and yield.
        assertRightmostInBar("Добави", app: app)
        app.navigationBars["Реколти"].buttons["Добави"].tap()
        XCTAssertTrue(app.buttons["Запиши добив"].waitForExistence(timeout: 5), "no «Запиши добив» behind «+»")
        app.buttons["Запиши култура"].tap()
        XCTAssertTrue(app.navigationBars["Запиши култура"].waitForExistence(timeout: 10), "the + opened no form")
        let sunflower = app.buttons.matching(identifier: "Слънчоглед").firstMatch
        sunflower.tap()
        XCTAssertTrue(sunflower.isSelected, "the crop was not chosen")
        XCTAssertTrue(app.navigationBars["Запиши култура"].buttons["Запази"].isEnabled, "a chosen crop cannot be saved")
        Thread.sleep(forTimeInterval: 1)
        capture("18h-parcel-new-season", app: app)
        app.navigationBars["Запиши култура"].buttons["Отказ"].tap()

        // «Изтрий» on a season (owner, 2026-11-06, #541): the question, then
        // «Отмени» inside the window, so no delete is ever sent.
        let season = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label BEGINSWITH '2025'")).firstMatch
        XCTAssertTrue(season.waitForExistence(timeout: 10), "no 2025 season on «Реколти»\n\(app.debugDescription)")
        season.swipeLeft()
        let erase = app.buttons["Изтрий"]
        XCTAssertTrue(erase.waitForExistence(timeout: 5), "the season offered no «Изтрий»\n\(app.debugDescription)")
        erase.tap()
        let ask = app.alerts["Сигурни ли сте, че искате да изтриете културата?"]
        XCTAssertTrue(ask.waitForExistence(timeout: 3), "«Изтрий» asked nothing")
        ask.buttons["Изтрий"].tap()
        let back = app.buttons["Отмени"]
        XCTAssertTrue(back.waitForExistence(timeout: 3), "no «Отмени» after «Изтрий»")
        XCTAssertFalse(season.exists, "the season stayed in the list")
        capture("18k-parcel-season-undo", app: app)
        back.tap()
        XCTAssertTrue(season.waitForExistence(timeout: 5), "«Отмени» did not bring the season back")

        // A row opens its correction (#542): the same form, filled in.
        // Cancelled: a correction is a write.
        let recorded = app.buttons.matching(NSPredicate(format: "label BEGINSWITH '2026'")).firstMatch
        XCTAssertTrue(recorded.waitForExistence(timeout: 5), "the 2026 season is not a button\n\(app.debugDescription)")
        recorded.tap()
        XCTAssertTrue(app.navigationBars["Промени културата"].waitForExistence(timeout: 10), "the row opened no form")
        XCTAssertTrue(app.buttons.matching(identifier: "Пшеница").firstMatch.isSelected, "the season's crop is not chosen")
        Thread.sleep(forTimeInterval: 1)
        // The season's yield, in the form (agri-saas #2802's fixture: 520).
        XCTAssertTrue(app.textFields.matching(NSPredicate(format: "value == '520'")).firstMatch.exists,
                      "the season's yield is not in its form\n\(app.debugDescription)")
        capture("18l-parcel-season-edit", app: app)
        app.navigationBars["Промени културата"].buttons["Отказ"].tap()

        // «Запиши добив»: the year's own row, its crop chosen and yield in.
        // Cancelled: a yield is a write.
        app.navigationBars["Реколти"].buttons["Добави"].tap()
        let yieldItem = app.buttons["Запиши добив"]
        XCTAssertTrue(yieldItem.waitForExistence(timeout: 5), "no «Запиши добив»")
        yieldItem.tap()
        XCTAssertTrue(app.navigationBars["Запиши добив"].waitForExistence(timeout: 10), "«Запиши добив» opened no form")
        XCTAssertTrue(app.buttons.matching(identifier: "Пшеница").firstMatch.isSelected,
                      "the year's crop row was not found")
        Thread.sleep(forTimeInterval: 1)
        capture("18m-parcel-yield", app: app)
        app.navigationBars["Запиши добив"].buttons["Отказ"].tap()
        goBack(app)

        openSection("Плевели,", list: "Плевели", in: app)
        assertRightmostInBar("Запиши плевели", app: app)
        app.navigationBars["Плевели"].buttons["Запиши плевели"].tap()
        XCTAssertTrue(app.navigationBars["Запиши плевели"].waitForExistence(timeout: 10), "the + opened no form")
        XCTAssertFalse(app.navigationBars["Запиши плевели"].buttons["Запази"].isEnabled, "nothing ticked, yet «Запази»")
        app.buttons.matching(identifier: "Балур").firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Запиши плевели"].buttons["Запази"].isEnabled, "a ticked weed cannot be saved")
        Thread.sleep(forTimeInterval: 1)
        capture("18i-parcel-new-weeds", app: app)
        app.navigationBars["Запиши плевели"].buttons["Отказ"].tap()
        goBack(app)

        openSection("Дейности,", list: "Дейности", in: app)
        assertRightmostInBar("Ново мероприятие", app: app)
        capture("18g-parcel-operations-plus", app: app)
        goBack(app)

        // The screen's own «+»: a menu of all four, in the sections' order.
        XCTAssertTrue(app.navigationBars["История"].waitForExistence(timeout: 10), "no way back to the parcel")
        assertRightmostInBar("Добави", app: app)
        app.navigationBars["История"].buttons["Добави"].tap()
        for item in ["Запиши култура", "Ново мероприятие", "Запиши плевели", "Нова задача"] {
            XCTAssertTrue(app.buttons[item].waitForExistence(timeout: 5), "«Добави» has no «\(item)»\n\(app.debugDescription)")
        }
        Thread.sleep(forTimeInterval: 1)
        capture("18j-parcel-add-menu", app: app)
        let record = app.buttons["Ново мероприятие"]
        record.tap()

        let name = app.textFields["Търговско наименование"]
        XCTAssertTrue(name.waitForExistence(timeout: 10), "«Ново мероприятие» opened no operation sheet")
        name.tap()
        // The newline submits, which puts the keyboard away so the section
        // under the field is in the picture.
        name.typeText("синтетичен\n")
        XCTAssertTrue(app.buttons["Почвен подобрител, синтетичен запис"].waitForExistence(timeout: 10),
                      "the typed text offered none of the farm's own products")
        Thread.sleep(forTimeInterval: 1)
        capture("18-operation-typed-product", app: app)

        // The «Нов продукт» registration section went with
        // ParcelOperationSheet (#617), so there is no 18b capture any more.

        let cancel = app.navigationBars.buttons["Отказ"]
        XCTAssertTrue(cancel.waitForExistence(timeout: 5), "the sheet has no «Отказ»")
        cancel.tap()
        // Back from the history to the map, where the next capture starts.
        let history = app.navigationBars["История"]
        if history.waitForExistence(timeout: 5) { goBack(app) }
    }

    /// «Ортофотокарта» (#458), which replaced the schematic and is up to two
    /// taps away.
    ///
    /// `ParcelMapView` defaults to `.precise` and the toolbar button CYCLES
    /// precise → simplified → orthophoto → precise (`ParcelMapMode.next`).
    /// The button's accessibility label is the mode it takes you TO, so the
    /// mode the screen is IN is read off the label rather than counted in
    /// taps: the button offers «Точни очертания» exactly when the orthophoto
    /// is on screen. `mode` is `@AppStorage`, so it survives the run, and a
    /// count from an assumed start once failed the fourth variant of
    /// `scripts/a11y-shots.sh` on state the third left behind.
    ///
    /// The seam has no tiles, so this photographs what the map draws with no
    /// photo: the plain ground, the parcels' outlines and names, the
    /// fixture's physical blocks and numbers, and the footer.
    ///
    /// THE LAST TAP IS THE CLEANUP, for the same `@AppStorage` reason.
    private func captureOrthophotoMap(_ app: XCUIApplication) {
        for _ in 0..<mapModeDestinations.count {
            if app.navigationBars.buttons[orthophotoIsOn].exists { break }
            guard let next = mapModeDestinations
                .map({ app.navigationBars.buttons[$0] })
                .first(where: { $0.exists })
            else {
                XCTFail("""
                No map-mode button in the toolbar. Expected one labelled with the mode \
                it switches TO — «Опростена», «Ортофотокарта» or «Точни очертания», from \
                ParcelMapMode.label.
                """)
                return
            }
            next.tap()
            // The cycle also moves the camera (`ParcelMapView.cycleMode`), and
            // a tap sent into the middle of that animation is dropped rather
            // than queued.
            Thread.sleep(forTimeInterval: 1)
        }

        guard app.navigationBars.buttons[orthophotoIsOn].exists else {
            XCTFail("cycled through every map mode without reaching the orthophoto")
            return
        }
        // THE SOURCE IS BEHIND AN «i» (owner, 2026-12-06, #731), not printed
        // over the photo: the map first, then the lines the button opens.
        let info = app.buttons["Източник на картата"]
        XCTAssertTrue(info.waitForExistence(timeout: 10), "the orthophoto has no «i»\n\(app.debugDescription)")
        Thread.sleep(forTimeInterval: 3)
        XCTAssertFalse(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Ортофото: МЗХ")).firstMatch.exists,
                       "the source is printed over the photo again")
        capture("04-parcel-map-orthophoto", app: app)
        info.tap()
        let footer = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label BEGINSWITH %@", "Ортофото: МЗХ"))
            .firstMatch
        XCTAssertTrue(footer.waitForExistence(timeout: 10), "the «i» does not say the source\n\(app.debugDescription)")
        // The blocks' own year (#569), once they are drawn.
        XCTAssertTrue(footer.label.contains("Физически блокове (ФБ): 2025"),
                      "the source does not say the ФБ year\n\(footer.label)")
        capture("04b-parcel-map-orthophoto-source", app: app)
        // Away from the popover, on the bar.
        app.navigationBars.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()

        // Holding a ФБ opens select mode: one row under the map, «Изтегли за
        // СЕУ (N)» and «Отказ» (owner, 2026-12-19). Held in the lower-left
        // corner of the large fixture ФБ round SYNTH-1, outside the parcel —
        // inside that block with the map framed or not.
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.33, dy: 0.48)).press(forDuration: 1.2)
        let seu = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Изтегли за СЕУ")).firstMatch
        XCTAssertTrue(seu.waitForExistence(timeout: 10), "holding a ФБ did not open select mode\n\(app.debugDescription)")
        Thread.sleep(forTimeInterval: 1)
        capture("04c-parcel-map-fb-select", app: app)
        app.buttons["Отказ"].tap()
        XCTAssertTrue(seu.waitForNonExistence(timeout: 5), "«Отказ» did not end select mode")

        app.navigationBars.buttons[orthophotoIsOn].tap()
    }

    /// The three labels `ParcelMapMode.label` can put on the toolbar button.
    /// Spelled out here rather than imported: a UI test target runs in its own
    /// process and cannot link the app, so these strings are a copy and will
    /// go stale if the labels change. The `XCTFail` above says so by name.
    private let mapModeDestinations = ["Опростена", "Ортофотокарта", "Точни очертания"]

    /// The button offers «Точни очертания» exactly when the orthophoto is
    /// what is on screen.
    private var orthophotoIsOn: String { "Точни очертания" }


    // MARK: - «Дневник (PDF)» (agrent-ios#246)

    /// The Дневник page's «Дневник (PDF)»: the location (`locations-list.json`
    /// holds one, so it is chosen and named) and the period. Opened,
    /// photographed and cancelled — «Изтегли» is a POST the seam answers 501,
    /// and the document itself is the server's to build. Starts on Дневник.
    private func captureFarmRecordSheet(_ app: XCUIApplication) {
        let open = barAction("Дневник (PDF)", app: app)
        XCTAssertTrue(open.waitForExistence(timeout: 10), "Дневник has no «Дневник (PDF)»")
        open.tap()
        // The campaign picker (#436), the current campaign chosen: no block
        // and no dates since the farm's diary replaced the per-block one.
        let campaign = app.buttons["Кампания"]
        XCTAssertTrue(campaign.waitForExistence(timeout: 10), "the sheet offers no «Кампания»")
        Thread.sleep(forTimeInterval: 1)
        capture("01b-farm-record", app: app)
        let cancel = app.navigationBars.buttons["Отказ"]
        XCTAssertTrue(cancel.waitForExistence(timeout: 5), "the sheet has no «Отказ»")
        cancel.tap()
        XCTAssertTrue(open.waitForExistence(timeout: 10), "«Отказ» did not put Дневник back")
    }

    // MARK: - Админ → «Цени» (agrent-ios#258)

    /// The superuser's day of prices, on the fixture's platform farm
    /// (`me-farms.json`'s first row carries `isPlatform`). Opened and
    /// photographed only: nothing is typed and «Запази» is never tapped,
    /// because a price saved here changes every farm's figures, and a suite
    /// that relies on the seam to catch a write is one typo from production.
    /// Starts on any tab; ends with Админ closed.
    private func captureAdminPrices(_ app: XCUIApplication) {
        XCTAssertTrue(openMenu(app), "no «Меню» button on the root for Админ")
        XCTAssertTrue(tapMenuRow("Админ", in: app), "«Админ» is not in the menu")
        let prices = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Цени")).firstMatch
        // At AX5 the account card fills the first screen and a lazy list has
        // not built the rows below it yet.
        if !prices.waitForExistence(timeout: 10) { app.swipeUp() }
        XCTAssertTrue(prices.waitForExistence(timeout: 10),
                      "Админ offered no «Цени» — me-farms.json's platform flag did not reach the gate")
        prices.tap()
        XCTAssertTrue(app.navigationBars["Цени"].waitForExistence(timeout: 10), "«Цени» did not push its page")
        Thread.sleep(forTimeInterval: 2)
        capture("19-admin-prices", app: app)
        // «Торове и гориво», below the fold: the long names are here —
        // «Нафта (дизелово гориво), €/л» takes two lines beside its field at
        // the default size, and the row must grow by the second one.
        let diesel = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Нафта")).firstMatch
        // The last row of a lazy list, eleven rows down: a handful of swipes
        // at the default size, and many at AX5, where a row fills the screen.
        for _ in 0..<30 where !(diesel.exists && diesel.isHittable) { app.swipeUp() }
        XCTAssertTrue(diesel.exists, "«Цени» has no «Нафта» row — admin-price-overrides.json lost its inputs")
        Thread.sleep(forTimeInterval: 1)
        capture("19b-admin-prices-inputs", app: app)
        goBack(app)
        let close = app.navigationBars.buttons["Затвори"]
        XCTAssertTrue(close.waitForExistence(timeout: 10), "«Цени» did not go back to Админ")
        close.tap()
    }

    // MARK: - «Публичен профил» (agrent-ios#323)

    /// Админ → «Публичен профил» on `farm-brand.json`, a published page: the
    /// facts first, then «Публикуване» with «Сподели», «Карта за печат (A6)»
    /// and «Спри публикуването». Taps none of the three: the card is a GET
    /// with no fixture, and withdrawing is a write.
    private func capturePublicProfile(_ app: XCUIApplication) {
        XCTAssertTrue(openMenu(app), "no «Меню» button on the root for Админ")
        XCTAssertTrue(tapMenuRow("Админ", in: app), "«Админ» is not in the menu")
        let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Публичен профил")).firstMatch
        // Below the account card, which fills the first screen at AX5.
        for _ in 0..<8 where !(row.waitForExistence(timeout: 3) && row.isHittable) { app.swipeUp() }
        XCTAssertTrue(row.exists, "Админ offered no «Публичен профил» — auth-me.json's flag did not reach the gate")
        row.tap()
        XCTAssertTrue(app.navigationBars["Публичен профил"].waitForExistence(timeout: 10),
                      "«Публичен профил» did not push its page")
        Thread.sleep(forTimeInterval: 2)
        capture("19c-public-profile", app: app)
        let card = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Карта за печат")).firstMatch
        for _ in 0..<30 where !(card.exists && card.isHittable) { app.swipeUp() }
        XCTAssertTrue(card.exists, "no «Карта за печат» — farm-brand.json is not a published page")
        Thread.sleep(forTimeInterval: 1)
        capture("19d-public-profile-publication", app: app)
        goBack(app)
        let close = app.navigationBars.buttons["Затвори"]
        XCTAssertTrue(close.waitForExistence(timeout: 10), "«Публичен профил» did not go back to Админ")
        close.tap()
    }

    // MARK: - The Дневник's filter (agrent-ios#252)

    /// Дневник → «Филтри»: the sheet, with «Synthetic Land» as the one block
    /// and the fixture parcels' crops. Then «Тип» is set to «Дейност» and
    /// shown, so the summary row above the entries is photographed too, and
    /// the filter is cleared. Reads only. The fixture answers a filtered page
    /// with `journal-list.json` (paths match without their query), so the
    /// rows are the same and the summary is what this captures. Starts and
    /// ends on Дневник.
    private func captureJournalFilter(_ app: XCUIApplication) {
        let open = barAction("Филтри", app: app)
        XCTAssertTrue(open.waitForExistence(timeout: 10), "Дневник has no «Филтри»")
        open.tap()
        // `MenuPicker` names its menu by its title, so a loaded block list is
        // a «Блок» button; while it loads, «Блок» is a row with a spinner.
        let block = app.buttons["Блок"]
        XCTAssertTrue(block.waitForExistence(timeout: 15),
                      "the sheet offered no blocks — locations-list.json did not load")
        XCTAssertTrue(app.buttons["Култура"].waitForExistence(timeout: 15),
                      "the sheet offered no crops — locations-parcels.json did not load")
        Thread.sleep(forTimeInterval: 1)
        capture("01c-journal-filter", app: app)

        // The menu's own button, inside the row `MenuPicker` names. At AX5
        // the title stacks above it, and a tap at the row's centre landed on
        // the title, two points above the menu, so it opened nothing. XCUITest
        // calls the inner button not hittable, because the row is the
        // accessibility element, so it is tapped by its coordinate.
        let typeRow = app.buttons["Тип"]
        let typeMenu = typeRow.buttons.firstMatch
        (typeMenu.exists ? typeMenu : typeRow)
            .coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        // The first type, so it is on screen without scrolling the menu at AX5.
        let activity = app.buttons["Дейност"]
        XCTAssertTrue(activity.waitForExistence(timeout: 5), "«Тип» did not offer «Дейност»")
        activity.tap()
        app.navigationBars.buttons["Покажи"].tap()

        let summary = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label BEGINSWITH %@", "Филтри, Тип: Дейност"))
            .firstMatch
        XCTAssertTrue(summary.waitForExistence(timeout: 15), "the filtered list has no summary row")
        Thread.sleep(forTimeInterval: 1)
        capture("01d-journal-filtered", app: app)

        let clear = app.buttons["Изчисти филтрите"]
        XCTAssertTrue(clear.waitForExistence(timeout: 5), "the summary row has no «Изчисти филтрите»")
        clear.tap()
        XCTAssertTrue(summary.waitForNonExistence(timeout: 15), "«Изчисти филтрите» left the filter on")
    }

    // MARK: - A treatment's own screen (agrent-ios#320)

    /// Дневник → `journal-list.json`'s folded treatment: what was done, and
    /// «Изтегли PDF» — which is NOT tapped, as no fixture answers a PDF.
    /// The row and the back button are the only taps.
    private func captureJournalTreatment(_ app: XCUIApplication) {
        // By its product: a folded treatment is titled by it, and the row
        // speaks one sentence that starts with its title.
        let row = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label BEGINSWITH %@", "Тестов хербицид"))
            .firstMatch
        // UP first: `assertFixtureWorld` left the list at its foot, and the
        // treatment is its second row, which a lazy List may not have built.
        var swipes = 0
        while !row.waitForExistence(timeout: swipes == 0 ? 10 : 3), swipes < 6 {
            if swipes < 4 { app.swipeDown() } else { app.swipeUp() }
            swipes += 1
        }
        XCTAssertTrue(row.exists, "Дневник has no treatment row — journal-list.json's second row")
        row.tap()

        // The dose is the signal the row's treatment decoded into the screen.
        let dose = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS %@", "литра на декар"))
            .firstMatch
        XCTAssertTrue(dose.waitForExistence(timeout: 10), "the entry opened without its treatment")
        Thread.sleep(forTimeInterval: 1)
        capture("01e-journal-treatment", app: app)

        // «Коригирай» and «Изтегли PDF» behind ⋯ (#846).
        let pdf = barAction("Изтегли PDF", app: app)
        XCTAssertTrue(pdf.waitForExistence(timeout: 5), "the treatment offers no «Изтегли PDF»")
        Thread.sleep(forTimeInterval: 1)
        capture("01f-journal-treatment-pdf", app: app)
        // Closed without choosing: a tap outside the menu.
        app.navigationBars.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.5)).tap()
        captureTreatmentTrail(app)
        captureTreatmentCorrection(app)
        goBack(app, to: "Земеделски дневник")
    }

    /// The same entry's «Корекции» (agri-saas #2292): `treatment-corrections.json`'s
    /// one correction, who and when, and what the pest and the period were.
    private func captureTreatmentTrail(_ app: XCUIApplication) {
        let corrected = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label BEGINSWITH %@", "Коригирано на"))
            .firstMatch
        XCTAssertTrue(corrected.waitForExistence(timeout: 10), "the entry shows no «Корекции»")
        XCTAssertTrue(corrected.label.contains("Вредител: беше Плевели"), corrected.label)
        XCTAssertTrue(scrollWhollyIntoView(corrected, in: app), "the page would not scroll «Корекции» into view")
        Thread.sleep(forTimeInterval: 1)
        capture("01i-treatment-trail", app: app)
    }

    /// The same treatment's «Коригирай» (#392): the form prefilled from
    /// `treatment-definition.json`, every recorded field correctable
    /// (agri-saas #2293); then a growth stage typed and «Проверка» with that
    /// one change. Left
    /// by «Отказ»: «Запази» is a write to a farm's register, and the seam
    /// would refuse it anyway.
    private func captureTreatmentCorrection(_ app: XCUIApplication) {
        let correct = barAction("Коригирай", app: app)
        XCTAssertTrue(correct.waitForExistence(timeout: 5), "the treatment offers no «Коригирай»")
        correct.tap()

        // The product section's own «ⓘ», near the top (its line is folded
        // behind it, 2026-12-26): the parcel rows further down may not be
        // built yet. Any case: a section header may be read uppercased.
        let locked = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label BEGINSWITH[c] %@", "Пояснение: Препарат"))
            .firstMatch
        guard locked.waitForExistence(timeout: 10) else {
            XCTFail("«Коригирай» opened without its definition:\n\(app.debugDescription)")
            return
        }
        Thread.sleep(forTimeInterval: 1)
        capture("01g-treatment-correction", app: app)

        // By its title or its prompt: with a prompt given, the field can be
        // exposed under the prompt, as «Количество» is under «0».
        let stage = app.textFields
            .matching(NSPredicate(format: "label == %@ OR placeholderValue BEGINSWITH %@",
                                  "Фенофаза/BBCH", "напр. BBCH"))
            .firstMatch
        var swipes = 0
        while !stage.exists, swipes < 6 {
            app.swipeUp()
            Thread.sleep(forTimeInterval: 0.5)
            swipes += 1
        }
        XCTAssertTrue(stage.exists, "no «Фенофаза/BBCH» field")
        XCTAssertTrue(scrollWhollyIntoView(stage, in: app), "the form would not scroll the stage into view")
        stage.tap()
        stage.typeText("BBCH 31")
        let next = app.buttons["Напред"]
        XCTAssertTrue(next.isEnabled, "one change, and «Напред» still dimmed")
        next.tap()

        let change = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label BEGINSWITH %@", "Фенофаза/BBCH: беше няма, става BBCH 31"))
            .firstMatch
        XCTAssertTrue(change.waitForExistence(timeout: 5), "«Проверка» doesn't read the change back")
        Thread.sleep(forTimeInterval: 1)
        capture("01h-treatment-correction-check", app: app)

        // Back to the form, to its foot: the block's parcels ticked, its third
        // offered (agri-saas #2304), then each ticked one's treated area.
        app.buttons["Назад"].firstMatch.tap()
        // The stage field kept its keyboard; a return closes it, as a
        // single-line field's does, so the areas aren't under it.
        if app.keyboards.firstMatch.waitForExistence(timeout: 2) {
            app.typeText("\n")
            Thread.sleep(forTimeInterval: 0.5)
        }
        // The block's third parcel, offered and not ticked, is the list's
        // last row; under it, the areas.
        let area = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label BEGINSWITH %@", "SYNTH-3"))
            .firstMatch
        var down = 0
        while !area.exists, down < 6 {
            app.swipeUp()
            Thread.sleep(forTimeInterval: 0.5)
            down += 1
        }
        XCTAssertTrue(area.exists, "the block's other parcel isn't offered")
        XCTAssertTrue(scrollWhollyIntoView(area, in: app), "the form would not scroll the areas into view")
        Thread.sleep(forTimeInterval: 1)
        capture("01j-treatment-correction-areas", app: app)

        app.buttons["Отказ"].firstMatch.tap()
        XCTAssertTrue(correct.waitForExistence(timeout: 5), "«Отказ» didn't close the correction")
    }

    /// «Коригирай» on a harvest (#439, agri-saas #2375): `journal-list.json`'s
    /// last row, the form prefilled from `activity-definition.json` with its
    /// day and total; then a new total and «Проверка» with that one change.
    /// Left by «Отказ»: «Запази» is a write. Starts and ends on Дневник.
    private func captureActivityCorrection(_ app: XCUIApplication) {
        let row = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label BEGINSWITH %@", "Прибиране на реколтата"))
            .firstMatch
        // The list's last row: down until a lazy List has built it.
        var swipes = 0
        while !row.waitForExistence(timeout: swipes == 0 ? 5 : 2), swipes < 8 {
            app.swipeUp()
            swipes += 1
        }
        XCTAssertTrue(row.exists, "Дневник has no harvest row — journal-list.json's last row")
        XCTAssertTrue(scrollWhollyIntoView(row, in: app), "the list would not scroll the harvest into view")
        row.tap()

        let correct = app.buttons["Коригирай"]
        XCTAssertTrue(correct.waitForExistence(timeout: 10), "the harvest offers no «Коригирай»")
        XCTAssertFalse(app.buttons["Изтегли PDF"].exists, "a harvest has no ДНЕВНИК page")
        // Its one total, from the row (#446, agri-saas #2389).
        let shownTotal = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS %@", "килограма"))
            .firstMatch
        XCTAssertTrue(shownTotal.waitForExistence(timeout: 5), "the harvest's entry doesn't show its total")
        Thread.sleep(forTimeInterval: 1)
        capture("01n-journal-harvest", app: app)
        XCTAssertTrue(scrollWhollyIntoView(correct, in: app), "the page would not scroll «Коригирай» into view")
        correct.tap()

        // By its title or its prompt, as on a treatment's correction.
        let total = app.textFields
            .matching(NSPredicate(format: "label == %@ OR placeholderValue == %@ OR value == %@",
                                  "Количество", "кг", "4200"))
            .firstMatch
        guard total.waitForExistence(timeout: 10) else {
            XCTFail("«Коригирай» opened without the harvest's definition:\n\(app.debugDescription)")
            return
        }
        Thread.sleep(forTimeInterval: 1)
        capture("01k-activity-correction", app: app)

        // Its parcels (#447): the block's, the recorded two ticked and its
        // third offered, then «Добави парцели от друг блок».
        let other = app.buttons["Добави парцели от друг блок"]
        var down = 0
        while !other.exists, down < 6 {
            app.swipeUp()
            Thread.sleep(forTimeInterval: 0.5)
            down += 1
        }
        if other.exists {
            XCTAssertTrue(scrollWhollyIntoView(other, in: app), "the form would not scroll «Друг блок» into view")
            Thread.sleep(forTimeInterval: 1)
            capture("01m-activity-correction-parcels", app: app)
        } else {
            // One block on the fixture farm: nothing else to add, and the
            // parcels are the form's foot.
            let third = app.descendants(matching: .any)
                .matching(NSPredicate(format: "label BEGINSWITH %@", "SYNTH-3")).firstMatch
            XCTAssertTrue(third.exists, "the block's other parcel isn't offered")
            Thread.sleep(forTimeInterval: 1)
            capture("01m-activity-correction-parcels", app: app)
        }
        // Back up to the total, for the change «Проверка» reads back.
        var up = 0
        while !total.isHittable, up < 6 {
            app.swipeDown()
            Thread.sleep(forTimeInterval: 0.5)
            up += 1
        }

        // At the field's trailing edge, where the right-aligned «4200» ends,
        // so the cursor is after it: emptied, then the new total.
        total.coordinate(withNormalizedOffset: CGVector(dx: 0.97, dy: 0.5)).tap()
        total.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 8) + "4300")
        let next = app.buttons["Напред"]
        XCTAssertTrue(next.isEnabled, "one change, and «Напред» still dimmed")
        next.tap()

        let change = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label BEGINSWITH %@", "Прибрано: беше 4"))
            .firstMatch
        XCTAssertTrue(change.waitForExistence(timeout: 5), "«Проверка» doesn't read the change back")
        Thread.sleep(forTimeInterval: 1)
        capture("01l-activity-correction-check", app: app)

        app.buttons["Отказ"].firstMatch.tap()
        XCTAssertTrue(correct.waitForExistence(timeout: 5), "«Отказ» didn't close the correction")
        goBack(app, to: "Земеделски дневник")
    }

    // MARK: - «Култура» (agrent-ios#245)

    /// Калкулатор → «Нов разход», which opens on «Култура»: the calculator
    /// fixture's wheat, prefilled from `costs-defaults-crop.json` — rent
    /// converted from leva, two named plant-protection rows, and a fertiliser
    /// last entered as a total. Opened, photographed and cancelled — «Запази»
    /// would be a write. Starts on any tab; ends on Дневник.
    private func captureCropCosts(_ app: XCUIApplication) {
        let tab = labelled("Калкулатор", in: app.tabBars.buttons)
        XCTAssertTrue(tab.waitForExistence(timeout: 10), "no «Калкулатор» tab")
        tab.tap()
        let add = app.buttons["Нов разход"]
        XCTAssertTrue(add.waitForExistence(timeout: 20), "the calculator has no «Нов разход»")
        add.tap()
        // The crop picker, valued with the fixture's first crop: at the top,
        // where AX5 still has it; the sections under it are below the fold.
        let crop = app.buttons.matching(NSPredicate(format: "label == %@ AND value == %@", "Култура", "Пшеница"))
        XCTAssertTrue(crop.firstMatch.waitForExistence(timeout: 10), "«Култура» drew no crop picker on «Пшеница»")
        Thread.sleep(forTimeInterval: 2)
        capture("09a-crop-costs", app: app)
        let cancel = app.navigationBars.buttons["Отказ"]
        XCTAssertTrue(cancel.waitForExistence(timeout: 5), "the sheet has no «Отказ»")
        cancel.tap()
        app.tabBars.buttons["Дневник"].tap()
    }

    // MARK: - «Общи» (agrent-ios#245)

    /// Калкулатор → «Нов разход» → «Общи»: the year's overheads, prefilled
    /// from `costs-defaults.json` (3 people × 12 000, and «Друго») and the
    /// machine register's figure from `costs-machinery.json`, with its
    /// «сумата е занижена» caveat. Opened, photographed and cancelled —
    /// «Запази» would be a write. Starts on any tab; ends on Дневник.
    private func captureOverheadCosts(_ app: XCUIApplication) {
        let tab = labelled("Калкулатор", in: app.tabBars.buttons)
        XCTAssertTrue(tab.waitForExistence(timeout: 10), "no «Калкулатор» tab")
        tab.tap()
        let add = app.buttons["Нов разход"]
        XCTAssertTrue(add.waitForExistence(timeout: 20), "the calculator has no «Нов разход»")
        add.tap()
        let overheads = app.buttons["Общи"]
        XCTAssertTrue(overheads.waitForExistence(timeout: 10), "«Нов разход» has no «Общи»")
        overheads.tap()
        XCTAssertTrue(app.staticTexts["Заплати"].waitForExistence(timeout: 10), "«Общи» drew no «Заплати»")
        Thread.sleep(forTimeInterval: 2)
        capture("09-overhead-costs", app: app)
        let cancel = app.navigationBars.buttons["Отказ"]
        XCTAssertTrue(cancel.waitForExistence(timeout: 5), "the sheet has no «Отказ»")
        cancel.tap()
        app.tabBars.buttons["Дневник"].tap()
    }

    // MARK: - reaching the screens that are not tabs

    /// «ИЗХОД» IS TWO TAPS FROM THE MENU, so nothing here may tap by index.
    ///
    /// `AppMenuButton` lists the overflow surfaces, then Админ in a section
    /// of its own. Since 2026-10-07 «Профил» and «Изход» are no longer menu
    /// rows: Админ's top row pushes Профил, whose destructive «Изход» asks
    /// once and then calls
    /// `auth.signOut()` — which clears the Keychain. The question is a second
    /// tap, not a guard to lean on. Under the seam `AuthClient.signOut` does less (see the note
    /// on `AgrentApp.openingState`), but the simulator this runs on may well
    /// be the owner's, holding a real Google session in that Keychain, and a
    /// guard that relies on the seam being on is a guard that fails exactly
    /// when the seam is not.
    ///
    /// Every lookup below is by label. There is no `element(boundBy:)`
    /// anywhere in this file's menu handling, and there must not be.
    private func openMenu(_ app: XCUIApplication) -> Bool {
        let menu = app.buttons["Меню"]
        guard menu.waitForExistence(timeout: 10) else { return false }
        menu.tap()
        return true
    }

    /// Tap a menu row by its exact label, refusing «Изход» explicitly.
    ///
    /// The refusal is belt and braces — no caller passes it — but a guard that
    /// only exists in a comment is the failure mode this project keeps finding,
    /// so it is code.
    private func tapMenuRow(_ label: String, in app: XCUIApplication) -> Bool {
        guard label != "Изход" else {
            XCTFail("this suite must never tap «Изход» — it would clear the Keychain")
            return false
        }
        // The menu's rows sit in four dropdowns (owner, 2026-11-16): open
        // the row's group first. Админ stays a plain row.
        if let group = Self.menuGroup[label] {
            let opener = labelled(group, in: app.buttons)
            guard opener.waitForExistence(timeout: 5) else { return false }
            opener.tap()
        }
        let row = labelled(label, in: app.buttons)
        guard row.waitForExistence(timeout: 5) else { return false }
        row.tap()
        return true
    }

    /// Which group a menu row sits in (`MenuGroup`, `AppSurface.menuGroup`).
    private static let menuGroup: [String: String] = [
        "Дневник": "Стопанство", "Задачи": "Стопанство", "Карта": "Стопанство", "Риск": "Стопанство",
        "Дом": "Стопанство", "Калкулатор": "Стопанство", "Документи": "Стопанство", "Машини": "Стопанство",
        "Склад": "Стопанство",
        "Борса": "Пазар", "Тенденции": "Пазар", "Промоции": "Пазар",
        "Новини": "Връзка", "Известия": "Връзка", "Канали": "Връзка",
        "Календари": "Знания", "Вдъхновение": "Знания",
    ]

    /// The button whose label IS `label`, or is `label` followed by a
    /// counted suffix — «Борса (2)».
    ///
    /// `MessagingPolicy.counted` appends « (N)» to Борса's menu row and to
    /// the «Съобщения» segment whenever a thread is unread, and
    /// `exchange-threads.json` has two unread on purpose. An exact match would
    /// find nothing; a bare BEGINSWITH would let «Борса» match a hypothetical
    /// «Борсата …» row. So: exact, or exact plus « (».
    ///
    /// Still never «Изход»: nothing starts with a label that could be it.
    private func labelled(_ label: String, in query: XCUIElementQuery) -> XCUIElement {
        query.matching(NSPredicate(
            format: "label == %@ OR label BEGINSWITH %@", label, "\(label) ("
        )).firstMatch
    }

    /// A FORM OPENED FROM THE MENU KEEPS ITS TEXT OVER A TRIP HOME (#722).
    /// «Задачи» from the ☰ menu, «Нова задача», a title typed, Home, back:
    /// the title was gone while the menu presented its screens from its own
    /// toolbar sheet. Nothing is saved — «Отказ» closes the form.
    func testAMenuFormKeepsItsTextOverATripHome() {
        let app = XCUIApplication()
        app.launchArguments.append(Self.seamArgument)
        app.launch()
        assertSeamActive(app)
        XCTAssertTrue(openMenu(app), "no «Меню» button on «Дом»")
        XCTAssertTrue(tapMenuRow("Задачи", in: app), "«Задачи» is not in the menu")
        let add = app.navigationBars["Задачи"].buttons["Нова задача"]
        XCTAssertTrue(add.waitForExistence(timeout: 20), "«Задачи» has no «Нова задача»")
        add.tap()
        chooseBlankTask(app)
        let title = app.textFields.firstMatch
        XCTAssertTrue(title.waitForExistence(timeout: 10), "no «Заглавие»")
        title.tap()
        title.typeText("Синтетична задача")
        XCTAssertEqual(title.value as? String, "Синтетична задача", "positive control: the title was typed")

        XCUIDevice.shared.press(.home)
        Thread.sleep(forTimeInterval: 3)
        app.activate()
        XCTAssertTrue(app.navigationBars["Нова задача"].waitForExistence(timeout: 10),
                      "the form is gone after Home\n\(app.debugDescription)")
        XCTAssertEqual(app.textFields.firstMatch.value as? String, "Синтетична задача",
                       "the typed title was lost over the trip home")
        app.navigationBars["Нова задача"].buttons["Отказ"].tap()
    }

    /// Open a menu-presented screen, photograph it, and put it back.
    private func captureFromMenu(_ name: String, label: String, app: XCUIApplication) {
        XCTAssertTrue(openMenu(app), "no «Меню» button on the root for \(label)")
        XCTAssertTrue(tapMenuRow(label, in: app),
                      "«\(label)» is not in the menu — it may be in the bottom bar")

        // These sheets all load over the network. There is no single element
        // common to six different screens worth waiting on, so this waits for
        // the sheet's own navigation bar and then gives the content a fixed
        // moment. A guess, and named as one: if a capture comes out empty this
        // is the number to raise.
        XCTAssertTrue(app.navigationBars.firstMatch.waitForExistence(timeout: 20),
                      "«\(label)» did not present a sheet")
        Thread.sleep(forTimeInterval: 4)
        capture(name, app: app)
        dismissSheet(app, named: label)
    }

    /// Новини with the fixture person's topics (agrent-ios#231): the feed on
    /// «Моите теми», then «Предпочитания» over it. The switches are only
    /// looked at — a flip is a PUT, and the first real one is the owner's.
    private func captureNews(_ app: XCUIApplication) {
        XCTAssertTrue(openMenu(app), "no «Меню» button on the root for Новини")
        XCTAssertTrue(tapMenuRow("Новини", in: app), "«Новини» is not in the menu — it may be in the bottom bar")
        // The scope chips appear only once the topics are read, so they are
        // the signal that the catalogue and the choices both arrived.
        let mine = app.buttons["Моите теми"]
        XCTAssertTrue(mine.waitForExistence(timeout: 20), "Новини opened without the person's topics")
        Thread.sleep(forTimeInterval: 2)
        capture("06-news", app: app)

        let preferences = app.navigationBars.buttons["Предпочитания"]
        XCTAssertTrue(preferences.waitForExistence(timeout: 5), "Новини has no «Предпочитания»")
        preferences.tap()
        XCTAssertTrue(app.switches["Пшеница"].waitForExistence(timeout: 10),
                      "«Предпочитания» opened without the catalogue's topics")
        Thread.sleep(forTimeInterval: 1)
        capture("06b-news-preferences", app: app)
        let done = app.navigationBars.buttons["Готово"]
        XCTAssertTrue(done.waitForExistence(timeout: 5), "«Предпочитания» has no «Готово»")
        done.tap()
        XCTAssertTrue(preferences.waitForExistence(timeout: 10), "«Готово» did not put Новини back")
        dismissSheet(app, named: "Новини")
    }

    /// A surface that is normally a tab, but need not be.
    private func captureTabOrMenu(_ name: String, label: String, app: XCUIApplication) {
        let tab = labelled(label, in: app.tabBars.buttons)
        if tab.waitForExistence(timeout: 3) {
            tab.tap()
            XCTAssertTrue(app.navigationBars.firstMatch.waitForExistence(timeout: 20),
                          "the «\(label)» tab showed nothing")
            Thread.sleep(forTimeInterval: 4)
            capture(name, app: app)
            // Back to the launch tab so the next step starts where it expects.
            app.tabBars.buttons["Дневник"].tap()
            return
        }
        captureFromMenu(name, label: label, app: app)
    }

    /// «Дом» from its tab, down its whole set of blocks (#715): the top —
    /// the notifications card, the news strip, the weather — then a capture
    /// per screenful, so all eight are photographed: «Разходи»'s figures and
    /// graphs, «Ново от МЗХ»'s rows with and without a summary, «В страната»
    /// and «Моите задачи». Ends on Дневник, where the walk continues.
    ///
    /// Scrolled by a slow drag held at its end, not a swipe: a swipe's
    /// momentum could carry a block past the screen between two captures.
    /// The drag runs down the strip of margin at the right, away from the
    /// rows a touch could open: a МЗХ document opens МЗХ's site in Safari.
    private func captureStart(_ app: XCUIApplication) {
        let tab = labelled("Дом", in: app.tabBars.buttons)
        XCTAssertTrue(tab.waitForExistence(timeout: 10), "no «Дом» in the tab bar")
        tab.tap()
        XCTAssertTrue(app.navigationBars["Дом"].waitForExistence(timeout: 20), "the «Дом» tab showed nothing")
        // The set's first block, and the one read last (topics, then the feed).
        // At the accessibility sizes the notifications card above it can fill
        // the first screen, and the lazy list makes no strip below it until
        // a drag brings it near: so the wait may run out there, and the strip
        // is then looked for on the way down instead.
        let strip = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Новини")).firstMatch
        var sawStrip = strip.waitForExistence(timeout: 15)
        Thread.sleep(forTimeInterval: 3)
        capture("07-dashboard", app: app)

        let list = app.collectionViews.firstMatch
        XCTAssertTrue(list.exists, "«Дом» is not a list")
        // As many screenfuls as the text size needs: three at the default
        // size, many more at AX5, where one МЗХ row with its summary can fill
        // a screen. Bounded, so a list that never ends fails rather than
        // hangs; the bound leaves AX5 room to spare. The lazy list makes the
        // last section only once it nears the screen, so «Моите задачи»
        // existing means the walk got there; one more screenful then shows
        // its rows.
        let lastBlock = { app.staticTexts["Моите задачи"].exists || app.otherElements["Моите задачи"].exists }
        var reached = false
        for letter in "bcdefghijklmnopqrstuvwxy" {
            let from = list.coordinate(withNormalizedOffset: CGVector(dx: 0.97, dy: 0.85))
            let to = list.coordinate(withNormalizedOffset: CGVector(dx: 0.97, dy: 0.2))
            from.press(forDuration: 0.1, thenDragTo: to, withVelocity: .slow, thenHoldForDuration: 0.4)
            Thread.sleep(forTimeInterval: 1.5)
            capture("07\(letter)-dashboard", app: app)
            if reached { break }
            sawStrip = sawStrip || strip.exists
            reached = lastBlock()
        }
        XCTAssertTrue(sawStrip, "no news strip on «Дом»")
        // The set's last block: the positive control that the walk reached
        // the end of it.
        XCTAssertTrue(reached, "the walk did not reach «Моите задачи»\n\(app.debugDescription)")
        app.tabBars.buttons["Дневник"].tap()
    }

    /// «Задачи», from the menu: on the phone it is never on the bar (owner,
    /// 2026-12-03, #714). Opens as a sheet; `dismissSheet` puts it back.
    private func openTasksFromMenu(_ app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(openMenu(app), "no «Меню» button for Задачи", file: file, line: line)
        XCTAssertTrue(tapMenuRow("Задачи", in: app), "«Задачи» is not in the menu", file: file, line: line)
        XCTAssertTrue(app.navigationBars["Задачи"].waitForExistence(timeout: 15),
                      "the menu opened no «Задачи»", file: file, line: line)
    }

    /// Дневник, from its tab: the app opens on «Дом» since #714, and the
    /// steps that read Дневник's rows start here.
    private func openJournal(_ app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        let tab = app.tabBars.buttons["Дневник"]
        XCTAssertTrue(tab.waitForExistence(timeout: 15), "no «Дневник» in the tab bar", file: file, line: line)
        tab.tap()
    }

    /// The owner's rule for the bar (#714, #802), as the person meets it at
    /// launch: «Дом» is the MIDDLE tab — the gold button — and the selected
    /// one, and «Задачи» is not on the bar at all. Read only — nothing is
    /// tapped.
    private func assertOpensOnStart(_ app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        let start = app.tabBars.buttons["Дом"]
        XCTAssertTrue(start.waitForExistence(timeout: 15), "no «Дом» in the tab bar\n\(app.debugDescription)",
                      file: file, line: line)
        XCTAssertTrue(start.isSelected, "the app did not open on «Дом»", file: file, line: line)
        let tabs = app.tabBars.buttons.allElementsBoundByIndex.sorted { $0.frame.minX < $1.frame.minX }
        XCTAssertEqual(tabs.map(\.label), ["Дневник", "Калкулатор", "Дом", "Борса", "Карта"],
                       "the bar is not Дневник, Калкулатор, Дом, Борса, Карта", file: file, line: line)
        XCTAssertFalse(labelled("Задачи", in: app.tabBars.buttons).exists, "«Задачи» is on the bar",
                       file: file, line: line)
    }

    /// `A11Y_ONLY`, or nil — empty counts as unset, since the script passes
    /// the variable through whether or not `ONLY` was given.
    private static var only: String? {
        let value = ProcessInfo.processInfo.environment["A11Y_ONLY"] ?? ""
        return value.isEmpty ? nil : value
    }

    // MARK: - A field operation's parcel lines (agrent-ios#138)

    /// The field-operation task from `tasks-list.json`, with its three lines
    /// in their three states: «Чакащо» with «Готово» and «Пропусни»,
    /// «Готово» and «Пропуснато» each with «Отвори отново».
    ///
    /// ── NOTHING ON THE SCREEN IS TAPPED ──
    ///
    /// A real mark deducts stock and files a ДНЕВНИК row, and the first one
    /// is the owner's. Under the seam a mark is a 501 that never leaves the
    /// process; the suite does not rely on that, as the header says. The row
    /// that opens the task and the back button are the only taps.
    private func captureFieldOperationTask(_ app: XCUIApplication) {
        openTasksFromMenu(app)
        // By its title: the row speaks one sentence that starts with it.
        let row = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label BEGINSWITH %@", "Пръскане срещу плевели"))
            .firstMatch
        // At the accessibility sizes the third row starts below the fold, and
        // a List builds rows lazily — it does not exist until scrolled to.
        // Vertical swipes on a list can only scroll; bounded, so a row that
        // is really missing still fails here rather than swiping forever.
        var swipes = 0
        while !row.waitForExistence(timeout: swipes == 0 ? 20 : 3), swipes < 4 {
            app.swipeUp()
            swipes += 1
        }
        XCTAssertTrue(row.exists, "Задачи has no field-operation row — tasks-list.json's third row")
        row.tap()

        // The progress line is the signal that field-operation-detail.json
        // decoded: two of three finished, a skip counting as progress.
        XCTAssertTrue(app.staticTexts["2 / 3 парцела завършени"].waitForExistence(timeout: 20),
                      "the task opened without its parcel lines")
        Thread.sleep(forTimeInterval: 2)
        capture("08b-task-parcel-lines", app: app)

        // ── The task map at the accessibility sizes (agrent-ios#177) ──
        //
        // Found by its spoken summary, which also proves the fixture's two
        // outlined parcels made it onto the map. Below the fold at these
        // sizes, so the page is scrolled until the whole map shows — see
        // `scrollWhollyIntoView`.
        let map = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label BEGINSWITH %@", "Карта на парцелите. Чакащо: SYNTH-1. Готово: SYNTH-2."))
            .firstMatch
        XCTAssertTrue(map.waitForExistence(timeout: 10), "the field operation has no task map")
        if UIApplication.shared.preferredContentSizeCategory.isAccessibilityCategory {
            XCTAssertTrue(scrollWhollyIntoView(map, in: app), "the page would not scroll the task map into view")
            Thread.sleep(forTimeInterval: 2)
            capture("08c-task-map", app: app)
        }

        goBack(app, to: "Задачи")
        dismissSheet(app, named: "Задачи")
    }

    /// A task that is NOT a field operation, with its parcels (agrent-ios#177):
    /// `tasks-list.json`'s row 1, «Заявка за анализ на почвата», whose
    /// `task-parcels.json` holds two outlined parcels and one without. The
    /// row that opens the task and the back button are the only taps.
    private func captureTaskParcels(_ app: XCUIApplication) {
        openTasksFromMenu(app)
        let row = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label BEGINSWITH %@", "Заявка за анализ на почвата"))
            .firstMatch
        // UP first: the field operation's capture may have left the list
        // scrolled to its third row, and a List builds rows lazily, so the
        // first row may not exist until the list is back at its top.
        var swipes = 0
        while !row.waitForExistence(timeout: swipes == 0 ? 20 : 3), swipes < 6 {
            if swipes < 2 { app.swipeDown() } else { app.swipeUp() }
            swipes += 1
        }
        XCTAssertTrue(row.exists, "Задачи has no plain-task row — tasks-list.json's row 1")
        row.tap()

        // The map's spoken summary is the signal that task-parcels.json
        // decoded and both outlines made it onto the map.
        let map = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label BEGINSWITH %@",
                                  "Карта на парцелите. Парцели на задачата: SYNTH-1, SYNTH-2."))
            .firstMatch
        XCTAssertTrue(map.waitForExistence(timeout: 20), "the task opened without its parcels map")
        XCTAssertTrue(scrollWhollyIntoView(map, in: app), "the page would not scroll the parcels map into view")
        Thread.sleep(forTimeInterval: 2)
        capture("08d-task-parcels", app: app)

        // ── The comments at the foot of the same task (agrent-ios#225) ──
        //
        // Found by the composer, the section's last element, so the capture
        // holds the comments above it. Nothing is typed and nothing is sent:
        // a comment is a write to the task, and the first one is the owner's.
        // A vertical field may surface as a text view, so both types match.
        let composer = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label == %@ AND (elementType == %d OR elementType == %d)",
                                  "Коментар",
                                  XCUIElement.ElementType.textField.rawValue,
                                  XCUIElement.ElementType.textView.rawValue))
            .firstMatch
        XCTAssertTrue(composer.waitForExistence(timeout: 10), "the task has no comment composer")
        XCTAssertTrue(scrollWhollyIntoView(composer, in: app), "the page would not scroll the comments into view")
        Thread.sleep(forTimeInterval: 1)
        capture("08e-task-comments", app: app)

        // ── The green tick's form (agrent-ios#226) ──
        //
        // Opened and photographed, then «Отказ»: «Завърши» would complete
        // the task, which is a write — the first real one is the owner's. The
        // fixture person is the farm's OWNER, so the tick is there.
        let tick = barAction("Завърши задачата", app: app)
        XCTAssertTrue(tick.waitForExistence(timeout: 10), "the task has no green tick")
        tick.tap()
        XCTAssertTrue(app.staticTexts["Задачата изпълнена ли е успешно?"].waitForExistence(timeout: 10),
                      "the tick opened no form")
        Thread.sleep(forTimeInterval: 1)
        capture("08f-task-close", app: app)
        let cancel = app.navigationBars.buttons["Отказ"]
        XCTAssertTrue(cancel.waitForExistence(timeout: 5), "the form has no «Отказ»")
        cancel.tap()
        XCTAssertTrue(tick.waitForExistence(timeout: 10), "«Отказ» did not put the task back")

        goBack(app, to: "Задачи")
        dismissSheet(app, named: "Задачи")
    }

    /// Scrolls the page until `element`'s WHOLE frame clears the tab bar (or
    /// the window's foot when there is none) — `isHittable` is already true
    /// for an element whose top edge shows. True when it got there.
    ///
    /// Short drags, started on the element while it is well up the screen:
    /// a task map takes no gestures (`interactionModes: []`), so a finger on
    /// it must still scroll the page. If it ever swallows the drag, the map
    /// never rises and the caller's assertion says so — which is a bug a
    /// farmer would meet.
    private func scrollWhollyIntoView(_ element: XCUIElement, in app: XCUIApplication) -> Bool {
        // The bar only when it is the page's foot: «Задачи» is a menu sheet
        // since #714, over a bar that is still there, out of reach.
        let bar = app.tabBars.firstMatch
        let floor = bar.exists && bar.isHittable
            ? bar.frame.minY
            : app.windows.firstMatch.frame.maxY
        // FAR below first — the foot of a long page at the accessibility
        // sizes, where a task's comments are (#225): whole swipes until it is
        // on the screen at all, then the short drags place it. A swipe moves
        // less than the screen is tall, so one that starts with the element
        // below the floor cannot carry it past the top.
        var swipes = 0
        while element.frame.minY > floor, swipes < 12 {
            // Not `app.swipeUp()`: that starts at the screen's centre, and
            // since #801 a task's tractor map can sit there — the swipe pans
            // that map and the page never moves.
            let from = pageDragPoint(in: app, floor: floor)
            from.press(forDuration: 0.05, thenDragTo: from.withOffset(CGVector(dx: 0, dy: -420)))
            Thread.sleep(forTimeInterval: 0.5)
            swipes += 1
        }
        var drags = 0
        while element.frame.maxY > floor + Self.rowPaddingUnderBar, drags < 8 {
            // From just ABOVE the element when there is room: a drag that
            // starts on a map pans the map, not the page — and since #801
            // the task's parcels map sits in a box with its edge right
            // above it, so the room is there.
            let window = app.windows.firstMatch.frame
            let above = element.frame.minY - 24
            let from = above > window.minY + 140 && above < floor - 40
                && !Self.onAMap(CGPoint(x: window.midX, y: above), in: app)
                ? app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: window.midX, dy: above))
                : pageDragPoint(in: app, floor: floor)
            from.press(forDuration: 0.05, thenDragTo: from.withOffset(CGVector(dx: 0, dy: -220)))
            Thread.sleep(forTimeInterval: 0.5)
            drags += 1
        }
        // A row's frame carries its bottom padding below the last line, and
        // since #814 a page ends where the bar starts rather than 76 pt
        // above it: a few points of padding under the bar's top edge is a
        // row wholly read (measured on Дневник's last row, 2026-12-21).
        return element.frame.maxY <= floor + Self.rowPaddingUnderBar
    }

    static let rowPaddingUnderBar: CGFloat = 12

    /// Where a drag moves the PAGE: the left margin, 18 pt in, low on the
    /// screen. A drag that starts on a map pans the map, and since #801 the
    /// maps sit inside boxes that keep them clear of the screen's edges — so
    /// the margin is page wherever a map is. (Map elements are not reliably
    /// typed for the test runner, so they cannot be looked up and avoided.)
    private func pageDragPoint(in app: XCUIApplication, floor: CGFloat) -> XCUICoordinate {
        let window = app.windows.firstMatch.frame
        let y = min(window.minY + window.height * 0.75, floor - 40)
        return app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: window.minX + 18, dy: y))
    }

    private static func onAMap(_ point: CGPoint, in app: XCUIApplication) -> Bool {
        app.maps.allElementsBoundByIndex.contains { $0.exists && $0.frame.contains(point) }
    }

    // MARK: - Борса and messaging (agrent-ios#115)

    /// Борса, a listing that is not ours, the inbox, and one conversation.
    ///
    /// ── Why this could not exist before the seam ──
    ///
    /// Opening a conversation fires `POST /exchange/threads/{id}/read`, which
    /// the other farm's members see as their message having been read. Against
    /// production that is a write from a suite that promises none. Under the
    /// seam it is answered `501 WRITE_REFUSED` inside the process and
    /// `ConversationStore` swallows it, as it must for a real outage.
    ///
    /// ── What is NOT tapped, and must never be ──
    ///
    /// «Съобщение до продавача» (POSTs open-thread), «Изпрати» on the listing
    /// (opens the inquiry composer, whose own «Изпрати» POSTs), the composer's
    /// send, and «Действия» (close, block, unblock). Each is photographed
    /// where it is visible and left alone. The seam would refuse all of them;
    /// the suite does not rely on that.
    ///
    /// ── Which rows, and why by label ──
    ///
    /// The listing is `exchange-listings.json` row 1, the synthetic SUNFLOWER
    /// one, because row 0 is `isOwn` and an own listing offers no «Съобщение
    /// до …» at all. The conversation is `thr_synthetic_1`, the only thread
    /// `FixtureCatalogue` serves, found by its seller name — the only inbox row
    /// that has one. Tapping row 2 or 3 would open a `NO_FIXTURE` screen.
    private func captureExchangeAndMessaging(_ app: XCUIApplication) {
        // A tab by default (the bar comes from `auth-me.json`'s null
        // `bottomTabOrder`, i.e. the default five), a menu row otherwise.
        // Either way it may read «Борса (2)».
        let tab = labelled("Борса", in: app.tabBars.buttons)
        let isTab = tab.waitForExistence(timeout: 3)
        if isTab {
            tab.tap()
        } else {
            XCTAssertTrue(openMenu(app), "no «Меню» button on the root for Борса")
            XCTAssertTrue(tapMenuRow("Борса", in: app), "«Борса» is neither a tab nor a menu row")
        }
        XCTAssertTrue(app.navigationBars.firstMatch.waitForExistence(timeout: 20),
                      "Борса showed nothing")
        Thread.sleep(forTimeInterval: 3)
        capture("09-exchange", app: app)
        captureExchangeMap(app)
        captureMyListings(app)
        captureFarmSearch(app)

        captureListingWithMessageParty(app)
        captureInboxAndConversation(app)

        // Back to the launch tab WITHOUT popping the conversation. The way
        // back is a navigation bar that also holds «Действия», and the one
        // safe tap there is the one that is not needed: switching tabs leaves
        // Борса's stack where it is and nothing below revisits it.
        //
        // As a menu SHEET it is different: switching tabs is impossible under
        // a sheet, and #120's «Затвори» sits on the sheet's ROOT only. So pop
        // once — `goBack` finds the back button by label and cannot land on
        // «Действия» — and then close from the root.
        if isTab {
            app.tabBars.buttons["Дневник"].tap()
        } else {
            goBack(app, to: "Борса")
            dismissSheet(app, named: "Борса")
        }
    }

    /// Борса as a tab, for a capture run alone; the full walk opens it in
    /// `captureExchangeAndMessaging`, tab or menu.
    private func openTheExchange(_ app: XCUIApplication) {
        let tab = labelled("Борса", in: app.tabBars.buttons)
        XCTAssertTrue(tab.waitForExistence(timeout: 10), "no «Борса» in the tab bar")
        tab.tap()
        XCTAssertTrue(app.navigationBars.firstMatch.waitForExistence(timeout: 20), "Борса showed nothing")
    }

    /// Борса's one search finds farms (2026-10-24; `farm-directory.json`):
    /// «Синтетично» typed and searched, and the «Ферми» section above the
    /// listings shows the farm — its name, tagline, oblast and crops, the
    /// long row wrapping at AX sizes. A GET only. No farm is tapped: its page
    /// is the real web's, loaded outside the seam. The search is cleared
    /// after, so the board is back as it was.
    private func captureFarmSearch(_ app: XCUIApplication) {
        // The search is «Обяви»'s; the step before this one leaves «Моите
        // обяви» open.
        let browse = labelled("Обяви", in: app.buttons)
        if browse.waitForExistence(timeout: 5) { browse.tap() }
        // By its label: a vertical-axis TextField reaches the tree as a text
        // VIEW, with the search-field trait, not as a text field.
        // Two can match — an off-screen copy has an infinite frame — so the
        // one on screen.
        let fields = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label == %@ AND elementType != %d", "Търсене",
                                  XCUIElement.ElementType.image.rawValue))
        _ = fields.firstMatch.waitForExistence(timeout: 5)
        guard let field = fields.allElementsBoundByIndex.first(where: { $0.isHittable }) else {
            XCTFail("no search field on Борса")
            return
        }
        field.tap()
        field.typeText("Синтетично\n")
        // A row is one element whose label is its spoken sentence, which
        // starts with the farm's name.
        let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Синтетично стопанство"))
        XCTAssertTrue(row.firstMatch.waitForExistence(timeout: 10),
                      "the search showed no farms — is social.public-profile on in auth-me.json?")
        capture("09d-farm-search", app: app)
        let clear = app.buttons["Изчисти търсенето"]
        if clear.waitForExistence(timeout: 3) { clear.tap() }
        if field.exists {
            field.tap()
            field.typeText("\n")
        }
    }

    /// «Моите обяви» (`exchange-my-listings.json`), the seller's own rows:
    /// the crop beside its status, which a plain `HStack` would break
    /// mid-word at AX5 as it broke the board's crop beside «ваша». A GET
    /// only. Put back on «Обяви» at once — the steps after this find the
    /// board's rows.
    private func captureMyListings(_ app: XCUIApplication) {
        let mine = app.buttons["Моите обяви"]
        guard mine.waitForExistence(timeout: 5) else {
            XCTFail("no «Моите обяви» on Борса")
            return
        }
        mine.tap()
        Thread.sleep(forTimeInterval: 2)
        capture("09c-exchange-mine", app: app)
        let browse = app.buttons["Обяви"]
        XCTAssertTrue(browse.waitForExistence(timeout: 5), "no «Обяви» to put Борса back")
        browse.tap()
        Thread.sleep(forTimeInterval: 1)
    }

    /// Борса's map (`ExchangeMapView`), for its oblast fills (#156). The
    /// toggle is `@AppStorage("exchange.showMap")`, which outlives the run,
    /// so it is flipped back at once: the steps after this find listing ROWS,
    /// and the owner's next launch should open on the list it opened on.
    private func captureExchangeMap(_ app: XCUIApplication) {
        let toMap = app.buttons["Покажи карта"]
        guard toMap.waitForExistence(timeout: 5) else {
            XCTFail("no «Покажи карта» on Борса")
            return
        }
        toMap.tap()
        Thread.sleep(forTimeInterval: 2)
        capture("09b-exchange-map", app: app)
        let toList = app.buttons["Покажи списък"]
        XCTAssertTrue(toList.waitForExistence(timeout: 5), "no «Покажи списък» to put Борса back")
        toList.tap()
        Thread.sleep(forTimeInterval: 1)
    }

    /// «Нов запис», the most-used of the app's `Form`s (#156) — since #293
    /// step one of the treatment record — opened and CANCELLED. «Напред»
    /// stays untouched, and nothing is saved before step three's «Добави»
    /// anyway.
    private func captureNewEntryForm(_ app: XCUIApplication) {
        let open = app.buttons["Нов запис"]
        guard open.waitForExistence(timeout: 5) else {
            XCTFail("no «Нов запис» on Дневник")
            return
        }
        open.tap()
        let cancel = app.buttons["Отказ"]
        XCTAssertTrue(cancel.waitForExistence(timeout: 10), "«Нов запис» did not present its form")
        // Two seconds, not one: the product field waits on items.json and the
        // dose on units-rate.json. Not awaited by name, because at AX5 they
        // are below the fold and a lazy form has not built its rows yet.
        Thread.sleep(forTimeInterval: 2)
        capture("17-new-entry", app: app)
        captureNewActivity(app)
        cancel.tap()
        XCTAssertTrue(app.tabBars.firstMatch.waitForExistence(timeout: 10),
                      "«Отказ» did not close «Нов запис»")
    }

    /// The same form with «Резитба» chosen (#439): no product, dose or period,
    /// then the one crop's parcels and «Проверка». Left from «Проверка» by
    /// «Отказ»: «Добави» writes a farm's register, and the seam refuses it.
    /// Ends on the form's «Отказ», which the caller taps.
    private func captureNewActivity(_ app: XCUIApplication) {
        let kind = app.buttons["Вид"]
        XCTAssertTrue(kind.waitForExistence(timeout: 5), "no «Вид» on «Нов запис»")
        kind.tap()
        let prune = app.buttons["Резитба"]
        XCTAssertTrue(prune.waitForExistence(timeout: 5), "no «Резитба» in «Вид»")
        prune.tap()
        XCTAssertFalse(app.textFields["Търговско наименование"].exists, "a product field on other work")
        Thread.sleep(forTimeInterval: 1)
        capture("17b-new-activity", app: app)

        let next = app.buttons["Напред"]
        XCTAssertTrue(next.waitForExistence(timeout: 5), "no «Напред»")
        XCTAssertTrue(next.isEnabled, "«Напред» dimmed on a pruning with its day")
        next.tap()
        let all = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Избери всички'")).firstMatch
        XCTAssertTrue(all.waitForExistence(timeout: 15), "no parcels on «Къде»")
        all.tap()
        let proceed = app.buttons["Продължи"]
        XCTAssertTrue(proceed.waitForExistence(timeout: 5), "no «Продължи»")
        proceed.tap()
        let add = app.buttons["Добави"]
        XCTAssertTrue(add.waitForExistence(timeout: 10), "no «Проверка» for the pruning")
        Thread.sleep(forTimeInterval: 1)
        capture("17c-new-activity-check", app: app)
        // Back to the form by the way back, not «Отказ», which would close
        // the sheet under the caller.
        app.buttons["Назад"].firstMatch.tap()
        app.buttons["Назад"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Вид"].waitForExistence(timeout: 5), "not back on the form")

        // «Сеитба» (agri-saas #2368): the seed and its rate, none of a
        // spraying's own fields.
        app.buttons["Вид"].tap()
        let sow = app.buttons["Сеитба"]
        XCTAssertTrue(sow.waitForExistence(timeout: 5), "no «Сеитба» in «Вид»")
        sow.tap()
        XCTAssertTrue(app.textFields["Сорт"].waitForExistence(timeout: 5), "no «Сорт» field on a sowing")
        XCTAssertFalse(app.staticTexts["Вредител"].exists, "a pest on a sowing")
        Thread.sleep(forTimeInterval: 1)
        capture("17d-new-sowing", app: app)
    }

    /// The listing detail with «Съобщение до продавача» on it — photographed,
    /// never tapped.
    private func captureListingWithMessageParty(_ app: XCUIApplication) {
        // The row's combined label is `A11y.sentence([crop, side, region])`, so
        // it BEGINS with the crop. `.any` because a SwiftUI List row is not
        // reliably a `.cell` with its label — see the Админ note below, where
        // assuming so photographed the wrong row.
        let row = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label BEGINSWITH %@", "Слънчоглед"))
            .firstMatch
        guard reveal(row, in: app, what: "the synthetic «Слънчоглед» listing") else { return }
        row.tap()

        let messageParty = app.buttons
            .matching(NSPredicate(format: "label BEGINSWITH %@", "Съобщение до"))
            .firstMatch
        XCTAssertTrue(app.navigationBars.firstMatch.waitForExistence(timeout: 10),
                      "the listing did not push a screen")
        if reveal(messageParty, in: app, what: "«Съобщение до продавача»") {
            capture("13-listing-message-party", app: app)
        }
        goBack(app, to: "Борса")
    }

    /// «Съобщения» on Борса's bar (2026-10-24; a section until then) → the
    /// inbox → `thr_synthetic_1`.
    private func captureInboxAndConversation(_ app: XCUIApplication) {
        // The count is the button's VALUE, so its label is «Съобщения».
        let section = labelled("Съобщения", in: app.buttons)
        XCTAssertTrue(section.waitForExistence(timeout: 10),
                      "no «Съобщения» on Борса's bar")
        section.tap()

        let thread = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS %@", "Синтетично стопанство"))
            .firstMatch
        XCTAssertTrue(thread.waitForExistence(timeout: 10),
                      "the inbox did not show thr_synthetic_1 — exchange-threads.json did not load")
        Thread.sleep(forTimeInterval: 1)
        capture("14-messages-inbox", app: app)

        guard reveal(thread, in: app, what: "the thr_synthetic_1 inbox row") else { return }
        thread.tap()

        // The tombstone is the one message whose label is known in advance
        // and unique to the conversation, so its arrival means the page
        // decoded — not merely that a screen was pushed.
        let tombstone = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS %@", "Съобщението е премахнато"))
            .firstMatch
        XCTAssertTrue(tombstone.waitForExistence(timeout: 10),
                      "the conversation did not render exchange-thread.json")
        // Long enough for the mark-read POST to be refused and swallowed, so
        // the capture is of the settled screen rather than of one mid-write.
        Thread.sleep(forTimeInterval: 2)
        capture("15-conversation", app: app)
    }

    /// Scroll until `element` is on screen, or say why not.
    ///
    /// At AX5 a list row can be several screens down and SwiftUI's `List` does
    /// not create a row that far below the fold, so "does not exist" can mean
    /// "not scrolled to yet". Six swipes — three was measured too few for the
    /// listing detail's last section at AX5 — then a verdict: at an
    /// ACCESSIBILITY size a miss is printed and the capture skipped — the
    /// lesson the Админ swipe taught, where one unreachable row cost a whole
    /// variant its screenshots — and at any other size it is a failure,
    /// because there the screen fits and a miss is a real regression.
    ///
    /// A swipe is safe here in a way it was not on Админ: nothing on these
    /// screens has a swipe action.
    private func reveal(_ element: XCUIElement, in app: XCUIApplication, what: String) -> Bool {
        _ = element.waitForExistence(timeout: 5)
        for _ in 0..<6 where !(element.exists && element.isHittable) {
            app.swipeUp()
            Thread.sleep(forTimeInterval: 1)
        }
        if element.exists && element.isHittable { return true }
        if UIApplication.shared.preferredContentSizeCategory.isAccessibilityCategory {
            print("SKIPPED \(what): not reachable at this text size after six swipes.")
        } else {
            XCTFail("\(what) is not on screen at a non-accessibility text size")
        }
        return false
    }

    /// Whether `element` became hittable within `timeout` — on screen and
    /// not covered, which `exists` does not promise.
    private func waitUntilHittable(_ element: XCUIElement, timeout: TimeInterval) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if element.isHittable { return true }
            Thread.sleep(forTimeInterval: 0.2)
        }
        return element.isHittable
    }

    /// Pop one screen by the back button, found by the title it returns to.
    ///
    /// NOT `navigationBars.buttons.firstMatch`: the conversation's bar also
    /// holds «Действия», and on this screen the only thing a mis-tap could
    /// open is a menu of writes. «Back» is the fallback the system uses when
    /// the title does not fit.
    ///
    /// Since #691 a pushed screen's way back is the FLOATING «Назад», lower
    /// left and outside the navigation bar, so the bar alone found nothing
    /// (#707). And since #704 that button steps aside while the page is
    /// scrolled down, so when neither is there a short drag up brings it back
    /// — the same gesture a person uses.
    private func goBack(_ app: XCUIApplication, to title: String) {
        let floating = app.buttons.matching(NSPredicate(format: "label == %@", "Назад")).firstMatch
        let bar = app.navigationBars.buttons
            .matching(NSPredicate(format: "label == %@ OR label == %@", title, "Back"))
            .firstMatch
        // Stepped aside, the floating button still EXISTS — off-screen,
        // below the bottom edge (#786) — so present means hittable.
        let floatingShown = floating.waitForExistence(timeout: 2) && floating.isHittable
        if !floatingShown && !bar.exists { revealCornerButtons(app) }
        let back = floating.waitForExistence(timeout: 3) && waitUntilHittable(floating, timeout: 3) ? floating : bar
        XCTAssertTrue(back.waitForExistence(timeout: 5), "no way back to «\(title)»")
        back.tap()
        Thread.sleep(forTimeInterval: 1)
    }

    /// Back one screen when no title matters: the floating «Назад» is found
    /// by its own label. These sites tapped a navigation bar's FIRST button,
    /// which since #691 is whatever the screen puts top left of its actions —
    /// on a list that can be «+», opening a form instead of going back.
    /// A sheet's first page has no «Назад» but «Затвори», which these old
    /// first-button taps also reached, so it is the fallback.
    private func goBack(_ app: XCUIApplication) {
        let floating = app.buttons.matching(NSPredicate(format: "label == %@", "Назад")).firstMatch
        // A pushed screen UNDER an open sheet keeps its «Назад», off-screen
        // when stepped aside — it exists, so only a hittable one says that
        // this screen is the pushed one (#786). Otherwise it is the sheet's
        // «Затвори», brought back by the drag if a scroll tucked it away.
        if !(floating.waitForExistence(timeout: 2) && floating.isHittable) {
            if sheetClose(app) == nil { revealCornerButtons(app) }
            if let close = sheetClose(app) {
                close.tap()
                Thread.sleep(forTimeInterval: 1)
                return
            }
        }
        goBack(app, to: "Back")
    }

    /// The short drag up a person makes to bring back the corner buttons a
    /// scroll down tucked away (#704).
    private func revealCornerButtons(_ app: XCUIApplication) {
        let window = app.windows.firstMatch
        window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.45))
            .press(forDuration: 0.05, thenDragTo: window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.6)))
        Thread.sleep(forTimeInterval: 0.5)
    }

    /// The sheet's own «Затвори», lower left (`floatingClose`): the lowest
    /// one, in the window's lower half; else one in a navigation bar; nil
    /// when the sheet's has stepped aside for a scroll (#704) or there is
    /// none. By place as well as name: the notifications card's ✕ was
    /// «Затвори» too until #714 named it «Скрий поканата», and a tap on it
    /// hides the card on this simulator for every later run.
    private func sheetClose(_ app: XCUIApplication) -> XCUIElement? {
        let window = app.windows.firstMatch.frame
        let named = NSPredicate(format: "label == %@", "Затвори")
        if let floating = app.buttons.matching(named).allElementsBoundByIndex
            .filter({ $0.exists && $0.isHittable && $0.frame.midY > window.midY })
            .max(by: { $0.frame.maxY < $1.frame.maxY }) {
            return floating
        }
        let inBar = app.navigationBars.buttons.matching(named).firstMatch
        return inBar.exists && inBar.isHittable ? inBar : nil
    }

    /// Tap the sheet's «Затвори» — the floating one, lower left, since
    /// 2026-11-19 (`floatingClose`), and in the bar only where a screen still
    /// has it there. A scroll down tucks the corner buttons away
    /// (`ScrollChrome`), so a short drag down brings them back first (#727:
    /// four tests still asked the bar, and failed on master).
    private func tapSheetClose(_ app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        if sheetClose(app) == nil {
            let window = app.windows.firstMatch
            window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.45))
                .press(forDuration: 0.05, thenDragTo: window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.6)))
            Thread.sleep(forTimeInterval: 1)
        }
        guard let close = sheetClose(app) else {
            return XCTFail("no «Затвори» on the sheet\n\(app.debugDescription)", file: file, line: line)
        }
        close.tap()
    }

    /// A card a List may not have built yet because it is below the fold:
    /// drags the page up from near the bottom, never on a map, until it is
    /// on screen.
    private func reveal(_ element: XCUIElement, in app: XCUIApplication) {
        for _ in 0..<3 where !(element.waitForExistence(timeout: 2) && element.isHittable) {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.85))
                .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.55)))
        }
    }

    /// «Затвори» when there is one, a drag when there is not.
    ///
    /// Since #120 every surface the menu presents gets «Затвори» from the
    /// presentation site (`closeWhenPresentedFromMenu`), Табло included — it
    /// used to have none, which is why this fallback exists. The drag stays
    /// for the case #120 does not cover: a screen PUSHED inside a menu sheet
    /// (a conversation inside a Борса sheet) has a back button, not «Затвори».
    ///
    /// Tries the button first and falls back to the drag, rather than choosing
    /// per screen: one path that works for both is less to keep true than a
    /// list of which screens have a button.
    private func dismissSheet(_ app: XCUIApplication, named label: String) {
        if let close = sheetClose(app) {
            close.tap()
        } else {
            // From just under the sheet's top edge to well down the screen. A
            // `swipeDown()` on the app window starts too low and scrolls the
            // sheet's own content instead of moving the sheet.
            let top = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.08))
            let bottom = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.9))
            top.press(forDuration: 0.1, thenDragTo: bottom)
        }
        XCTAssertTrue(app.tabBars.firstMatch.waitForExistence(timeout: 10),
                      "«\(label)» would not close — the run cannot continue from here")
    }

    /// Админ's three rows, the farm profile MASKED (page and editor), the
    /// members page, and the swipe that #99 is about.
    ///
    /// ── Since 2026-10-01 these are three screens, not one ──
    ///
    /// Админ is an index now: «Стопанство», «Долна лента», «Потребители» —
    /// under the account card, which this asserts before the capture and does
    /// not tap here: it opens Профил, and `captureProfile` goes through it —
    /// the one route to that page since 2026-10-07.
    /// The profile and the members each push their own page, so this walks
    /// into each and back rather than photographing one long list.
    ///
    /// ── The ЕГН is never revealed ──
    ///
    /// The farm profile carries a national identity number behind «Покажи».
    /// `FarmProfileView` and its editor draw dots until that is tapped, so
    /// simply never tapping it means no identity number is written to a PNG —
    /// the row's layout, contrast and Dynamic Type are all still visible, which
    /// is what the audit changed. The owner chose this over skipping the
    /// screen or revealing it. (On the seam the number is a synthetic run of
    /// zeros anyway; the rule is kept because it is the rule.)
    ///
    /// ── The editor is OPENED and never SAVED ──
    ///
    /// «Запази» is a PUT of the whole profile. On the seam it would get 501,
    /// but a suite that taps a write button and relies on the seam to catch
    /// it is one launch-argument typo from writing to production. Nothing
    /// here is typed into the form either, so «Отказ» closes it without the
    /// unsaved-changes question.
    ///
    /// There is no assertion that the digits are absent, and that is honest
    /// rather than lazy: the guarantee is that nothing taps «Покажи», which is
    /// a property of this code, not of the image.
    ///
    /// ── The swipe ──
    ///
    /// agrent-ios#99. On the last active owner the deactivate action is absent,
    /// so the row springs back with nothing revealed and no explanation. A
    /// probe could not settle what `.swipeActions` renders for a non-Button —
    /// its positive control came back empty, so it proved nothing — and a real
    /// swipe photographed is the only answer available here.
    private func captureAdmin(_ app: XCUIApplication) {
        XCTAssertTrue(openMenu(app), "no «Меню» button on the root for Админ")
        XCTAssertTrue(tapMenuRow("Админ", in: app), "«Админ» is not in the menu")
        XCTAssertTrue(app.navigationBars.firstMatch.waitForExistence(timeout: 20),
                      "Админ did not present a sheet")
        Thread.sleep(forTimeInterval: 4)

        // ── The account card, above «Стопанство» (2026-10-04) ──
        //
        // ONE element whose label is the whole sentence — asserted by its
        // exact text, so a card that split back into three VoiceOver stops
        // (picture, name, address) fails here rather than in a person's ear.
        // The fixture account is `auth-me.json`'s; its picture request has no
        // fixture on purpose, so the capture below shows the INITIALS circle.
        let card = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label == %@",
                                  "Вписан като Иван Фикстуров, owner@example.invalid"))
            .firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 10), "no account card on Админ")
        capture("10-admin", app: app)

        // ── «Стопанство» at the accessibility sizes (#150) ──
        //
        // At AX5 the card fills the first screen and the farm row's value —
        // the producer's name, which must WRAP rather than end «Синтети…» —
        // starts below the fold. One swipe brings it up; the list has no
        // swipe actions on these rows, so a swipe can only scroll.
        if UIApplication.shared.preferredContentSizeCategory.isAccessibilityCategory {
            app.swipeUp()
            Thread.sleep(forTimeInterval: 1)
            capture("10b-admin-farm-row", app: app)
        }

        // ── «Стопанство», the first row ──
        //
        // A NavigationLink's label is the row's combined text — «Стопанство,
        // Синтетично стопанство ЕООД» on the fixture — so BEGINSWITH, not ==.
        let farmRow = app.buttons
            .matching(NSPredicate(format: "label BEGINSWITH %@", "Стопанство"))
            .firstMatch
        XCTAssertTrue(farmRow.waitForExistence(timeout: 10), "no «Стопанство» row on Админ")
        farmRow.tap()
        XCTAssertTrue(app.navigationBars["Профил на стопанството"].waitForExistence(timeout: 10),
                      "«Стопанство» did not push the farm profile")
        Thread.sleep(forTimeInterval: 1)

        // No assertion that the digits are absent. `x && false` would have
        // been one that cannot fail, which is the defect this repo has spent a
        // week removing — and there is nothing honest to assert here anyway:
        // the guarantee is that this method never taps «Покажи», which is a
        // property of the code above and not of the image below.
        capture("13-admin-farm-profile-masked", app: app)

        // The editor, opened and photographed, then left by «Отказ». The
        // button is asserted rather than optional: the seam serves a profile
        // the server "sent", so an admin must be offered the edit — its
        // absence would be the regression.
        let edit = app.navigationBars.buttons["Редактирай"]
        XCTAssertTrue(edit.waitForExistence(timeout: 5),
                      "no «Редактирай» over a profile the server sent")
        edit.tap()
        let cancel = app.navigationBars.buttons["Отказ"]
        XCTAssertTrue(cancel.waitForExistence(timeout: 10), "the editor did not open")
        Thread.sleep(forTimeInterval: 1)
        capture("14-admin-farm-profile-edit", app: app)
        // NOT «Запази». See the doc comment: this suite never taps a write.
        cancel.tap()
        XCTAssertTrue(edit.waitForExistence(timeout: 10),
                      "«Отказ» on an untouched editor did not close it — the "
                      + "unsaved-changes guard is firing without changes")
        goBack(app, to: "Админ")

        // ── «Потребители», the last row ──
        let membersRow = app.buttons
            .matching(NSPredicate(format: "label BEGINSWITH %@", "Потребители"))
            .firstMatch
        // SCROLLED TO, since the account card went on top (2026-10-04). At
        // AX5 the card stacks — circle, name, a character-wrapped email — and
        // takes most of a screen, so «Потребители» is below the fold and a
        // lazy List has not built its cell: `waitForExistence` alone failed
        // there and only there. Vertical swipes on the list, never on a row
        // (a horizontal swipe on a row is what opens its actions), bounded so
        // a row that is really gone still fails below rather than looping.
        let list = app.collectionViews.firstMatch
        for _ in 0..<4 where !membersRow.waitForExistence(timeout: 2) {
            list.swipeUp()
        }
        XCTAssertTrue(membersRow.waitForExistence(timeout: 10), "no «Потребители» row on Админ")
        membersRow.tap()
        XCTAssertTrue(app.navigationBars["Потребители"].waitForExistence(timeout: 10),
                      "«Потребители» did not push the members page")
        Thread.sleep(forTimeInterval: 1)
        capture("15-admin-members", app: app)

        // THE SWIPE, AND WHY IT IS SAFE ONLY SINCE `allowsFullSwipe: false`.
        //
        // Until that landed, `.swipeActions(edge: .trailing)` had full swipe
        // ENABLED and the first action was `Button(role: .destructive)` calling
        // `store.setActive(member, active: false)`. `XCUIElement.swipeLeft()`
        // is a fast gesture that completes a full swipe, so photographing the
        // revealed actions would have DEACTIVATED A REAL MEMBER of the owner's
        // farm — a write, against production, from a suite whose whole premise
        // is that it only reads.
        //
        // Full swipe is off now, so the actions reveal and nothing fires until
        // a button is tapped. Nothing here taps one.
        //
        // Worth keeping as the general rule: a read-only suite is only
        // read-only if every GESTURE is read-only. A tap can be checked by
        // reading which button it lands on; a swipe can trigger an action
        // nobody named at the call site.
        // THE OWNER'S ROW, BY LABEL — not `cells.firstMatch`.
        //
        // The first cell on this screen USED TO BE «Долна лента» under
        // «Приложение», which has no swipe actions at all — the members shared
        // Админ with it until 2026-10-01. Swiping it photographed an untouched
        // screen and looked like a successful capture; only opening the image
        // showed the swipe had answered a different question. The members page
        // has no other rows now, and matching by label still holds.
        //
        // The row carries a combined label built by `A11y.sentence`, which
        // includes the role — so «Собственик» finds the owner, who is also the
        // LAST ACTIVE OWNER and therefore exactly the case #99 is about.
        // `.other`, NOT `.cells`. Measured: on this screen all 18 cells have
        // an EMPTY label, and the combined row label — «Eivo Ivanov,
        // Собственик, 11 активни сесии.», built by `A11y.sentence` — sits on
        // an `.other` element inside the cell. So `cells.matching(label ...)`
        // matches nothing, and `cells.firstMatch` is «Долна лента», which has
        // no swipe actions at all.
        //
        // That first attempt photographed an untouched screen and passed. The
        // capture is what showed it had answered a different question.
        // AT AX5 THE MEMBER ROWS ARE BELOW THE FOLD, and this used to cost the
        // whole variant.
        //
        // «Долна лента» alone filled most of an accessibility5 screen when it
        // shared the list, so the first member row started off-screen. On
        // its own page the «Поканен» section still comes first. The swipe checks then failed the
        // test, `continueAfterFailure` is false, and the run produced ZERO
        // screenshots for the one text size the Dynamic Type items are about.
        // A check that cannot run taking the captures down with it is the worst
        // of both.
        //
        // So: scroll toward them first, and if they are still not reachable,
        // skip the swipe pair and say so. The #99 assertions run at the other
        // three sizes, and what AX5 is FOR is the layout capture above.
        //
        // ONLY IF NEEDED. The unconditional swipe this used to be was tuned
        // to the live tenant, whose member rows started lower. On the fixture
        // (`admin-members.json`, four rows under an «Поканен» section) the
        // owner is mid-screen at the default size, and a blind swipe scrolled
        // it up under the navigation bar — unhittable, so the #99 pair was
        // skipped at the one size where it must run. Measured on the first
        // seam run, 2026-09-30.
        let ownerRow = app.descendants(matching: .other)
            .matching(NSPredicate(format: "label CONTAINS %@", "Собственик"))
            .firstMatch
        if !(ownerRow.waitForExistence(timeout: 5) && ownerRow.isHittable) {
            app.swipeUp()
            Thread.sleep(forTimeInterval: 1)
        }
        guard ownerRow.waitForExistence(timeout: 10), ownerRow.isHittable else {
            // NOT silent. The variant's output is short two files and this says
            // why, so a reader comparing directories is not left guessing.
            print("SKIPPED the #99 swipe checks: no hittable «Собственик» row at this "
                  + "text size. Expected at the accessibility sizes; if it happens at "
                  + "the default size, access is refused or the row label changed.")
            goBack(app, to: "Админ")
            dismissSheet(app, named: "Админ")
            return
        }
        ownerRow.swipeLeft()
        Thread.sleep(forTimeInterval: 1)
        // #99's answer is in this image: whether SwiftUI renders a non-Button
        // in a swipe slot at all. If the slot is empty, the `Label` in
        // `AdminView.actions(for:)` has to become a disabled Button.
        // ASSERTED, not just photographed. #99's answer is that a bare `Label`
        // in a swipe slot renders nothing and a disabled Button does — so if
        // somebody changes `AdminView.actions(for:)` back to a non-Button, the
        // explanation silently disappears again and only this fails.
        XCTAssertTrue(app.buttons["Последният собственик не може да се деактивира"].exists,
                      "the last owner's row revealed no explanation — a non-Button in a "
                      + "swipeActions slot renders nothing, see AdminView.actions(for:)")
        capture("11-admin-row-swiped", app: app)
        ownerRow.swipeRight()
        Thread.sleep(forTimeInterval: 1)

        // THE POSITIVE CONTROL, which is the whole reason this pair exists.
        //
        // An «Администратор» is not the last owner, so its slot holds a real
        // `Button(role: .destructive)`. If THIS swipe reveals «Деактивирай»
        // and the owner's does not, the gesture works and the difference is
        // the content — which answers #99. If neither reveals anything, the
        // swipe is not landing and the owner's empty slot proves nothing.
        //
        // An in-process probe failed to answer this exact question BECAUSE it
        // had no positive control: its known-good Button also came back empty,
        // so its empty results meant nothing. Same mistake is cheap to repeat.
        //
        // Safe only because `allowsFullSwipe: false`: the action reveals and
        // nothing fires until a button is tapped. Nothing here taps one.
        let adminRow = app.descendants(matching: .other)
            .matching(NSPredicate(format: "label CONTAINS %@", "Администратор"))
            .firstMatch
        if adminRow.waitForExistence(timeout: 5) {
            adminRow.swipeLeft()
            Thread.sleep(forTimeInterval: 1)
            // THE POSITIVE CONTROL, asserted. Without this the line above is
            // worthless: an empty slot and a swipe that never landed look
            // identical, which is precisely how the earlier probe went wrong.
            XCTAssertTrue(app.buttons["Деактивирай"].exists,
                          "the control swipe revealed nothing either — the gesture is not "
                          + "landing, so nothing can be concluded about the owner's row")
            capture("12-admin-control-swiped", app: app)
            adminRow.swipeRight()
            Thread.sleep(forTimeInterval: 1)
        } else {
            print("SKIPPED the positive control: no hittable «Администратор» row at this "
                  + "text size. The owner-row assertion above already passed, which it "
                  + "could not have done if the gesture were not landing.")
        }

        goBack(app, to: "Админ")
        dismissSheet(app, named: "Админ")
    }

    /// Профил (agri-saas#1193 P2.8): the shared account card, the person's
    /// farms (agrent-ios#179) and the «Изход» row — reached the one way there
    /// is since 2026-10-07, the menu's «Админ» and then the account card at
    /// its top.
    ///
    /// ── The farms are FOUND, never tapped ──
    ///
    /// `me-farms.json` lists the fixture farm and an invented second one. The
    /// second has no fixtures; a tap would rebuild every tab for a farm whose
    /// every path is `NO_FIXTURE`, and the rest of the run would photograph
    /// error states.
    ///
    /// ── «Изход» is FOUND, never tapped ──
    ///
    /// Its existence is asserted so the capture is known to show it; the tap
    /// would ask the confirmation, and the confirmation's answer clears the
    /// Keychain on a simulator that may be the owner's. `tapMenuRow` refuses
    /// the label outright, and nothing here calls `.tap()` on the row.
    ///
    /// The card is the same `AccountCard` Админ draws, so the same sentence is
    /// asserted: one VoiceOver stop, on the fixture account. It is tapped on
    /// Админ — the card is the row — and found again on Профил.
    private func captureProfile(_ app: XCUIApplication) {
        XCTAssertTrue(openMenu(app), "no «Меню» button on the root for Профил")
        XCTAssertTrue(tapMenuRow("Админ", in: app), "«Админ» is not in the menu")
        XCTAssertTrue(app.navigationBars["Админ"].waitForExistence(timeout: 20),
                      "Админ did not present a sheet")

        let card = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label == %@",
                                  "Вписан като Иван Фикстуров, owner@example.invalid"))
            .firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 10), "no account card on Админ")
        card.tap()
        XCTAssertTrue(app.navigationBars["Профил"].waitForExistence(timeout: 10),
                      "Админ's account card did not push Профил")

        XCTAssertTrue(card.waitForExistence(timeout: 10), "no account card on Профил")
        // The page as it opens, then the rows below it. At AX5 the farms and
        // «Изход» are below the fold and SwiftUI's `List` has not built them
        // yet, so each is REVEALED rather than expected — and photographed
        // from the top, as every other capture is.
        Thread.sleep(forTimeInterval: 2)
        capture("16-profile", app: app)
        let openFarm = app.buttons
            .matching(NSPredicate(format: "label BEGINSWITH %@", "Синтетично стопанство"))
            .firstMatch
        if reveal(openFarm, in: app, what: "the open farm on Профил") {
            XCTAssertTrue(openFarm.isSelected, "the open farm is not marked as the open one")
        }
        let secondFarm = app.buttons
            .matching(NSPredicate(format: "label BEGINSWITH %@", "Второ синтетично стопанство"))
            .firstMatch
        // At an accessibility size the farms were below the first capture's
        // fold, so they get one of their own — the rows' own layout, where a
        // long one-word role or name is what breaks first. At the other
        // sizes the first capture already shows them.
        if reveal(secondFarm, in: app, what: "the second fixture farm on Профил"),
           UIApplication.shared.preferredContentSizeCategory.isAccessibilityCategory {
            Thread.sleep(forTimeInterval: 1)
            capture("16b-profile-farms", app: app)
        }
        _ = reveal(app.buttons["Изход"], in: app, what: "«Изход» on Профил")
        goBack(app, to: "Админ")
        dismissSheet(app, named: "Админ")
    }

    /// «Добави стопанство» (agrent-ios#179): the wizard's first step and the
    /// физическо лице path's name step, reached as a person reaches them —
    /// Меню → Админ → the account card → Профил. The row shows because the
    /// fixture `/me` turns `social.farm-registration` on.
    ///
    /// ── «Готово» is NEVER tapped ──
    ///
    /// It creates a REAL farm. Under the seam the POST is a 501 that never
    /// leaves the process; the suite does not rely on that, as the header
    /// says. «Отказ» closes the sheet without a write.
    private func captureFarmWizard(_ app: XCUIApplication) {
        XCTAssertTrue(openMenu(app), "no «Меню» button on the root for the farm wizard")
        XCTAssertTrue(tapMenuRow("Админ", in: app), "«Админ» is not in the menu")
        XCTAssertTrue(app.navigationBars["Админ"].waitForExistence(timeout: 20),
                      "Админ did not present a sheet")
        let card = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label == %@",
                                  "Вписан като Иван Фикстуров, owner@example.invalid"))
            .firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 10), "no account card on Админ")
        card.tap()
        XCTAssertTrue(app.navigationBars["Профил"].waitForExistence(timeout: 10),
                      "Админ's account card did not push Профил")

        // REVEALED, not waited for (#204). Профил opens at its top, and at
        // AX5 the row is below the fold — a lazy List keeps it out of the
        // accessibility tree until scrolled to, so a wait alone failed the
        // whole variant. At a non-accessibility size a miss still fails.
        let add = app.buttons["Добави стопанство"]
        guard reveal(add, in: app, what: "«Добави стопанство» on Профил — is the fixture flag on?") else {
            goBack(app, to: "Админ")
            dismissSheet(app, named: "Админ")
            return
        }
        add.tap()
        XCTAssertTrue(app.staticTexts["Какво е стопанството Ви?"].waitForExistence(timeout: 10),
                      "the wizard did not open on its first step")
        Thread.sleep(forTimeInterval: 1)
        capture("17-farm-wizard", app: app)

        let individual = app.buttons
            .matching(NSPredicate(format: "label BEGINSWITH %@", "Земеделски стопанин"))
            .firstMatch
        XCTAssertTrue(individual.waitForExistence(timeout: 5), "no физическо лице choice")
        individual.tap()
        XCTAssertTrue(app.staticTexts["Име на стопанството"].waitForExistence(timeout: 10),
                      "the физическо лице path did not go straight to the name")
        Thread.sleep(forTimeInterval: 1)
        capture("17b-farm-wizard-name", app: app)

        let cancel = app.buttons["Отказ"]
        XCTAssertTrue(cancel.waitForExistence(timeout: 5), "the wizard sheet has no «Отказ»")
        cancel.tap()
        XCTAssertTrue(app.navigationBars["Профил"].waitForExistence(timeout: 10),
                      "«Отказ» did not close the wizard")
        goBack(app, to: "Админ")
        dismissSheet(app, named: "Админ")
    }

    // MARK: - helpers

    /// The seam is ON — checked from what is on screen, since this process
    /// cannot read the app's `UITestSeam.isActive`.
    ///
    /// Two signals, because each alone is ambiguous:
    ///
    ///   1. NOT `SignInView`. Under the seam `AgrentApp.openingState` is
    ///      `.signedIn` whatever the Keychain holds, so «Вход» on screen means
    ///      the argument did not arrive — most likely `seamArgument` has
    ///      drifted from `UITestSeam.launchArgument`.
    ///   2. The FIXTURE journal. A simulator that happens to hold the owner's
    ///      real token would pass (1) with the seam OFF and photograph
    ///      production — the exact thing #115 moved away from. `journal-list.
    ///      json` carries a type this build does not know, rendered «Друг вид»,
    ///      which the live tenant's journal does not contain. Seeing it is the
    ///      evidence this is the fixture world.
    /// Holding a finger on «Дом»'s temperature curve and sliding it froze
    /// the app until the watchdog killed it (owner's phone, 2026-12-04,
    /// 0x8BADF00D with the main thread inside SwiftUI's update loop). After a
    /// slow hold-and-slide across the chart, the app must still answer.
    func testScrubbingTheTemperatureChartKeepsTheAppResponsive() {
        let app = XCUIApplication()
        app.launchArguments.append(Self.seamArgument)
        app.launch()
        assertSeamActive(app)
        let chart = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label BEGINSWITH 'Температура през следващите 10 дни'")).firstMatch
        XCTAssertTrue(chart.waitForExistence(timeout: 20), "no temperature chart on «Дом»\n\(app.debugDescription)")
        // The chart is ten days wide and slides, so a tenth of it is about
        // what shows.
        let start = chart.coordinate(withNormalizedOffset: CGVector(dx: 0.02, dy: 0.5))
        let end = chart.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.5))
        start.press(forDuration: 0.6, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 1.0)
        // Responsive: the menu opens within a few seconds. A hung main thread
        // fails this rather than the run hanging silently.
        let menu = app.buttons["Меню"]
        XCTAssertTrue(menu.waitForExistence(timeout: 10), "the app stopped answering after the scrub")
        menu.tap()
        XCTAssertTrue(app.buttons["Админ"].waitForExistence(timeout: 10), "the menu did not open: the app is hung")
    }

    /// «Дом»'s curve slid back over the week that was, and forward, and home
    /// again five seconds after it is let go (owner, 2026-12-31). Measured by
    /// where the forecast's own chart stands.
    func testTheCurveSlidesBackAWeekAndReturns() {
        let app = XCUIApplication()
        app.launchArguments.append(Self.seamArgument)
        app.launch()
        assertSeamActive(app)
        func chart(_ start: String) -> XCUIElement {
            app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", start)).firstMatch
        }
        let ahead = chart("Температура през следващите 10 дни")
        XCTAssertTrue(ahead.waitForExistence(timeout: 20), "no temperature chart on «Дом»\n\(app.debugDescription)")
        XCTAssertTrue(chart("Температура през изминалите 7 дни").exists, "no week that was\n\(app.debugDescription)")
        Thread.sleep(forTimeInterval: 1)
        let home = ahead.frame.minX
        XCTAssertGreaterThanOrEqual(home, 0, "it does not open at now")
        XCTAssertLessThan(home, 60, "it does not open at now")
        capture("53a-curve-now", app: app)
        let y = ahead.frame.midY
        func drag(from: CGFloat, to: CGFloat) {
            let origin = app.coordinate(withNormalizedOffset: .zero)
            origin.withOffset(CGVector(dx: from, dy: y))
                .press(forDuration: 0.02, thenDragTo: origin.withOffset(CGVector(dx: to, dy: y)))
        }
        for (from, to, name) in [(60.0, 330.0, "53b-curve-past"), (330.0, 60.0, "53c-curve-ahead")] {
            drag(from: from, to: to)
            Thread.sleep(forTimeInterval: 1.5)
            let slid = ahead.frame.minX - home
            capture(name, app: app)
            XCTAssertGreaterThan(abs(slid), 100, "\(name): it did not slide")
            XCTAssertEqual(slid > 0, to > from, "\(name): the wrong way")
            Thread.sleep(forTimeInterval: 6)
            XCTAssertEqual(ahead.frame.minX, home, accuracy: 2, "\(name): it did not come back")
        }
    }

    private func assertSeamActive(_ app: XCUIApplication) {
        // A short wait ON PURPOSE: the thing being ruled out.
        if app.buttons["Вход с Google"].waitForExistence(timeout: 3) {
            XCTFail("""
            The app is on SignInView, so the UI test seam is OFF.

            This suite launches with `\(Self.seamArgument)`, which must equal \
            `UITestSeam.launchArgument` in Agrent/Debug/UITestSeam.swift, and \
            the app must be a DEBUG build — the seam is compiled out of Release.
            """)
        }
        XCTAssertTrue(app.tabBars.firstMatch.waitForExistence(timeout: 15),
                      "no tab bar appeared within 15s")
    }

    /// Signal (2) above, run AFTER the Дневник capture because it scrolls.
    ///
    /// The «Друг вид» row is the fifth of five, and at AX5 a SwiftUI `List`
    /// has not created a row that far below the fold — so it is looked for
    /// with up to six swipes rather than waited on. Дневник has no swipe
    /// actions, so a swipe here can only scroll. Left scrolled: every later
    /// step starts from the navigation bar or the tab bar, which do not move.
    private func assertFixtureWorld(_ app: XCUIApplication) {
        let fixtureRow = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS %@", "Друг вид"))
            .firstMatch
        _ = fixtureRow.waitForExistence(timeout: 5)
        for _ in 0..<6 where !fixtureRow.exists {
            app.swipeUp()
            Thread.sleep(forTimeInterval: 0.5)
        }
        XCTAssertTrue(fixtureRow.exists, """
            Дневник does not show journal-list.json's «Друг вид» row, so this may \
            be the LIVE tenant rather than the fixture seam. Stopping before \
            anything is opened: the messaging captures below are safe only \
            under the seam.
            """)
    }

    /// The ambient settings go in the NAME, read back from the runner rather
    /// than passed in by the script that set them.
    ///
    /// The script sets `simctl ui content_size` and `increase_contrast` and
    /// then names its output directory after what it asked for. If a set ever
    /// silently fails, a directory called `ax5` would fill up with default-size
    /// screenshots and nothing would say so. The runner is an app on the same
    /// device, so it reads the same settings the app under test reads, and a
    /// mismatch between the directory and the file name inside it IS the
    /// report.
    // MARK: - «Проверка» with no signal (agrent-ios#384)

    /// «Ново мероприятие» walked to «Проверка» twice: once with the fixtures
    /// answering, which also caches every read the flow makes, then on a
    /// second launch where every request fails as it does in Airplane mode.
    /// On the owner's phone the second walk ended on an empty page with only
    /// a back arrow (2026-10-21). Nothing is saved: «Отказ» on «Проверка»,
    /// and the seam refuses writes anyway.
    func testTreatmentCheckWithNoSignal() {
        let online = XCUIApplication()
        online.launchArguments.append(Self.seamArgument)
        online.launch()
        assertSeamActive(online)
        // The app opens on «Дом» (#714); «Нов запис» is Дневник's.
        openJournal(online)
        walkToCheck(online, named: "20-treatment-check-online")
        online.terminate()

        let offline = XCUIApplication()
        offline.launchArguments += [Self.seamArgument, Self.offlineArgument]
        offline.launch()
        XCTAssertTrue(offline.tabBars.firstMatch.waitForExistence(timeout: 20),
                      "no tab bar with no signal")
        openJournal(offline)
        // The seam's limit, not the phone's. Under the seam the identity is
        // memory-only and learned from the fixture `/me` after launch, so
        // Дневник's first read has no cache scope yet and fails. A phone has
        // its identity in the Keychain before the first read (the owner's
        // #113 check 1: cached data on a cold launch). One retry, once the
        // identity is known, reads the cache as the phone would at once.
        let retry = offline.buttons["Опитай пак"]
        if retry.waitForExistence(timeout: 5) { retry.tap() }
        walkToCheck(offline, named: "20b-treatment-check-offline")
    }

    /// The crop and its growth stage at the top of «Ново мероприятие»
    /// (agri-saas #4123): the farm's one crop is chosen by itself, a stage is
    /// picked from its list, and one's own opens a field.
    func testNewEntryCropAndGrowthStage() {
        let app = XCUIApplication()
        app.launchArguments.append(Self.seamArgument)
        app.launch()
        openJournal(app)
        let open = app.buttons["Нов запис"]
        XCTAssertTrue(open.waitForExistence(timeout: 30), "no «Нов запис»")
        open.tap()
        let crop = app.buttons.matching(NSPredicate(format: "label == %@ AND value == %@", "Култура", "Пшеница")).firstMatch
        XCTAssertTrue(crop.waitForExistence(timeout: 15), "the farm's one crop is not chosen\n\(app.debugDescription)")
        let stage = app.buttons["Фенофаза"]
        XCTAssertTrue(stage.waitForExistence(timeout: 5), "no «Фенофаза»")
        stage.tap()
        let tillering = app.buttons["Братене (BBCH\u{00A0}21–29)"]
        XCTAssertTrue(tillering.waitForExistence(timeout: 5), "no «Братене» in the list\n\(app.debugDescription)")
        Thread.sleep(forTimeInterval: 1)
        capture("20d-growth-stage-list", app: app)
        tillering.tap()
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label == %@ AND value == %@", "Фенофаза", "Братене (BBCH\u{00A0}21–29)"))
            .firstMatch.waitForExistence(timeout: 5), "the stage was not taken")
        Thread.sleep(forTimeInterval: 1)
        capture("20e-growth-stage", app: app)
    }

    /// The assistant's question with its answers to tap (agri-saas #4123).
    func testAssistantOffersAnswers() {
        let app = XCUIApplication()
        ask("Пръсках Север с Децис", in: app, answeredBy: Self.assistantRepliesArgument)
        XCTAssertTrue(app.buttons["Братене (BBCH 21–29)"].waitForExistence(timeout: 20), "no answers to tap\n\(app.debugDescription)")
        Thread.sleep(forTimeInterval: 1)
        capture("52e-assistant-replies", app: app)
    }

    /// A product the farm has: «Проверка» says what it takes from «Склад» and
    /// what it costs (agri-saas #4007), here more than there is.
    func testTreatmentCheckSaysWhatItTakes() {
        let app = XCUIApplication()
        app.launchArguments.append(Self.seamArgument)
        app.launch()
        assertSeamActive(app)
        openJournal(app)
        walkToCheck(app, named: "20c-treatment-check-stock", product: "Амониева селитра, синтетична") {
            app.swipeUp()
            let taken = app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'В склада са 3'")).firstMatch
            XCTAssertTrue(taken.waitForExistence(timeout: 5), "no «От склада» on «Проверка»\n\(app.debugDescription)")
            self.capture("20d-treatment-check-stock-rows", app: app)
        }
    }

    /// «Изтегли Excel» beside «Изтегли PDF» on a spraying's ⋯ (agri-saas #4146).
    func testASprayingOffersItsExcel() {
        let app = XCUIApplication()
        app.launchArguments.append(Self.seamArgument)
        app.launch()
        assertSeamActive(app)
        openJournal(app)
        let row = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", "Тестов хербицид")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 20), "no treatment row on Дневник")
        row.tap()
        XCTAssertTrue(barAction("Изтегли PDF", app: app).waitForExistence(timeout: 10), "positive control: no «Изтегли PDF»")
        XCTAssertTrue(app.buttons["Изтегли Excel"].firstMatch.exists, "no «Изтегли Excel»\n\(app.debugDescription)")
        capture("47-treatment-excel", app: app)
    }

    /// «Начален час» in the entry form (agri-saas #4146): off, then on with a time.
    func testStartTimeOnANewEntry() {
        let app = XCUIApplication()
        app.launchArguments.append(Self.seamArgument)
        app.launch()
        assertSeamActive(app)
        openJournal(app)
        let open = app.buttons["Нов запис"]
        XCTAssertTrue(open.waitForExistence(timeout: 30), "no «Нов запис» on Дневник")
        open.tap()
        let time = app.switches["Начален час"].firstMatch
        XCTAssertTrue(time.waitForExistence(timeout: 10), "no «Начален час» on a spraying")
        time.switches.firstMatch.exists ? time.switches.firstMatch.tap() : time.tap()
        XCTAssertTrue(app.buttons["Избиране на час"].firstMatch.waitForExistence(timeout: 5), "no time to pick\n\(app.debugDescription)")
        capture("46-start-time", app: app)
    }

    /// The БАБХ register on a spraying (agri-saas #4037): its names under the
    /// field from the third letter, one taken with its number, and what does not
    /// agree on «Проверка».
    func testRegisterUnderTheProductAndOnTheCheck() {
        let app = XCUIApplication()
        app.launchArguments.append(Self.seamArgument)
        app.launch()
        assertSeamActive(app)
        openJournal(app)
        let open = app.buttons["Нов запис"]
        XCTAssertTrue(open.waitForExistence(timeout: 30), "no «Нов запис» on Дневник")
        open.tap()
        let product = app.textFields["Търговско наименование"]
        XCTAssertTrue(product.waitForExistence(timeout: 10), "no product field")
        product.tap()
        let first = app.buttons["СИНТЕТИК 100 ЕК"]
        product.typeText("си")
        XCTAssertFalse(first.waitForExistence(timeout: 2), "names before the third letter")
        product.typeText("н")
        XCTAssertTrue(first.waitForExistence(timeout: 5), "no names at the third letter\n\(app.debugDescription)")
        XCTAssertTrue(app.buttons["СИНТЕТИК ПЛЮС"].exists)
        capture("20e-register-hints", app: app)
        product.typeText("тетик п")
        XCTAssertTrue(app.buttons["СИНТЕТИК ПЛЮС"].waitForExistence(timeout: 5))
        XCTAssertFalse(first.exists, "the row did not narrow")
        app.buttons["СИНТЕТИК ПЛЮС"].tap()
        XCTAssertEqual(product.value as? String, "СИНТЕТИК ПЛЮС")
        XCTAssertEqual(app.textFields["Номер"].firstMatch.value as? String, "90002-ПРЗ-1")
        capture("20f-register-taken", app: app)
    }

    /// Дневник → «Нов запис» → «Торене», a new fertiliser, a dose and a unit
    /// → «Напред» → the one crop's parcels, all chosen → «Продължи», then
    /// asserts that «Проверка» shows its read-back.
    private func walkToCheck(_ app: XCUIApplication, named name: String, product typed: String = "Синтетичен тор",
                             onCheck: () -> Void = {}) {
        let open = app.buttons["Нов запис"]
        let launched = Date()
        let found = open.waitForExistence(timeout: 30)
        capture("\(name)-start", app: app)
        XCTAssertTrue(found, "no «Нов запис» on Дневник\n\(app.debugDescription)")
        // How long Дневник took to offer it, in the log: #113 measured a
        // 16-second stall on a cold launch with no signal once.
        print("A11Y-TIMING \(name): «Нов запис» after \(Int(Date().timeIntervalSince(launched)))s")
        open.tap()

        // «Вид» is a menu since #439 (five kinds), named by its title as the
        // unit's is.
        let kind = app.buttons["Вид"]
        XCTAssertTrue(kind.waitForExistence(timeout: 10), "no «Вид» on step one\n\(app.debugDescription)")
        kind.tap()
        let fertilise = app.buttons["Торене"]
        XCTAssertTrue(fertilise.waitForExistence(timeout: 5), "no «Торене» in «Вид»")
        fertilise.tap()

        let product = app.textFields["Търговско наименование"]
        XCTAssertTrue(product.waitForExistence(timeout: 5), "no product field")
        product.tap()
        product.typeText(typed)

        let dose = app.textFields["Количество"].exists ? app.textFields["Количество"] : app.textFields["0"]
        XCTAssertTrue(dose.waitForExistence(timeout: 5), "no dose field\n\(app.debugDescription)")
        dose.tap()
        dose.typeText("10")

        let unit = app.buttons["Мерна единица"]
        // A product the farm has adds a line above it, and the keyboard is then
        // over the row though it counts as hittable.
        let keyboard = app.keyboards.firstMatch
        if !unit.isHittable || (keyboard.exists && unit.frame.maxY > keyboard.frame.minY) { app.swipeUp() }
        XCTAssertTrue(unit.waitForExistence(timeout: 5), "no unit picker\n\(app.debugDescription)")
        unit.tap()
        let kg = app.buttons["кг/дка"]
        XCTAssertTrue(kg.waitForExistence(timeout: 5), "no «кг/дка» in the unit menu\n\(app.debugDescription)")
        kg.tap()

        let next = app.buttons["Напред"]
        if !next.isHittable { app.swipeUp() }
        XCTAssertTrue(next.waitForExistence(timeout: 5), "no «Напред»")
        next.tap()

        let all = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Избери всички'")).firstMatch
        XCTAssertTrue(all.waitForExistence(timeout: 15), "no parcels on «Къде»\n\(app.debugDescription)")
        all.tap()
        // The target button on step two's map (#398): one press frames the
        // next parcel.
        let target = app.buttons["Следващ парцел"]
        XCTAssertTrue(target.waitForExistence(timeout: 5), "no target button on «Къде»")
        target.tap()
        capture("\(name)-place-target", app: app)

        let proceed = app.buttons["Продължи"]
        XCTAssertTrue(proceed.waitForExistence(timeout: 5), "no «Продължи»")
        proceed.tap()

        let add = app.buttons["Добави"]
        let shown = add.waitForExistence(timeout: 10)
        capture(name, app: app)
        XCTAssertTrue(shown, "«Проверка» is empty: no «Добави»\n\(app.debugDescription)")
        XCTAssertTrue(app.staticTexts["Изчислено"].exists || app.staticTexts["ИЗЧИСЛЕНО"].exists,
                      "«Проверка» has no read-back")
        onCheck()
        let cancel = app.navigationBars.buttons["Отказ"]
        if cancel.exists { cancel.tap() }
    }

    // MARK: - «Времето» on a block's map (#551)

    /// Карта → the first block → «Времето»: the wind and its gusts, the
    /// pressure and where it is heading, an alert, the 48-hour charts and ten
    /// days, from the seam's synthetic low. Nothing asks Apple.
    ///
    /// Three charts since #713, temperature first with the fixture's frost
    /// night, so the page is longer: a second swipe and 29c bring the
    /// pressure chart and «10 дни» into view. Where each chart lands in 29a
    /// and 29b depends on the screen's height (on a Pro Max the temperature
    /// chart is already in 29a).
    ///
    /// The way out is NOT in the navigation bar any more. Since #692 the
    /// sheet's «Затвори» is the floating button lower left, and since #704
    /// it steps aside while the page scrolls down, which is what the swipes
    /// did. A short drag back up brings it back, as a person's thumb does.
    func testWeatherSheet() {
        let app = XCUIApplication()
        app.launchArguments.append(Self.seamArgument)
        app.launch()
        assertSeamActive(app)
        app.tabBars.buttons["Карта"].tap()
        showBlocks(app)
        XCTAssertTrue(app.cells.firstMatch.waitForExistence(timeout: 20), "Карта showed no rows")
        app.cells.firstMatch.tap()
        let weather = barAction("Времето", app: app, timeout: 20)
        XCTAssertTrue(weather.waitForExistence(timeout: 5), "no «Времето» on the block's map\n\(app.debugDescription)")
        weather.tap()
        XCTAssertTrue(app.navigationBars["Времето"].waitForExistence(timeout: 10), "«Времето» opened no sheet")
        let wind = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Вятър 3 м/с'")).firstMatch
        XCTAssertTrue(wind.waitForExistence(timeout: 10), "no wind now\n\(app.debugDescription)")
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Налягането пада'")).firstMatch.exists,
                      "the falling pressure is not said")
        Thread.sleep(forTimeInterval: 1)
        capture("29a-weather-now", app: app)
        app.swipeUp()
        Thread.sleep(forTimeInterval: 1)
        // One swipe reaches the temperature chart at the default size. At an
        // accessibility size the text above it is several screens tall, and
        // SwiftUI's List builds no row that far below the fold, so there a
        // miss is printed and skipped, as `reveal` does: a failure here would
        // cost the AX5 variant 29b and 29c. Not `reveal` itself: it only
        // swipes up, and on a Pro Max the chart is past the top by now.
        let temperature = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label BEGINSWITH 'Температура през следващите 10 дни'")).firstMatch
        if temperature.waitForExistence(timeout: 10) {
            XCTAssertTrue(temperature.label.hasSuffix("най-ниско \u{2212}2°."),
                          "the fixture's frost night is not said: «\(temperature.label)»")
        } else if UIApplication.shared.preferredContentSizeCategory.isAccessibilityCategory {
            print("SKIPPED the temperature sentence: its chart is not built after one swipe at this text size.")
        } else {
            XCTFail("no temperature chart\n\(app.debugDescription)")
        }
        capture("29b-weather-charts", app: app)
        app.swipeUp()
        Thread.sleep(forTimeInterval: 1)
        capture("29c-weather-pressure", app: app)

        let window = app.windows.firstMatch
        window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.45))
            .press(forDuration: 0.05, thenDragTo: window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.6)))
        let close = app.buttons["Затвори"].firstMatch
        XCTAssertTrue(close.waitForExistence(timeout: 5), "no «Затвори» lower left\n\(app.debugDescription)")
        close.tap()
        XCTAssertTrue(app.navigationBars["Времето"].waitForNonExistence(timeout: 10), "«Затвори» left «Времето» open")
    }

    // MARK: - ✨ on a block's map (owner, 2026-12-21, #868)

    /// In the page ✨ keeps the page's bottom-right corner, below the map;
    /// in full screen it sits under the magnifier, and back again.
    func testAssistantOnTheBlockMap() {
        let app = XCUIApplication()
        app.launchArguments += [Self.seamArgument, "AGRENT_UITEST_ASSISTANT"]
        app.launch()
        assertSeamActive(app)
        app.tabBars.buttons["Карта"].tap()
        showBlocks(app)
        XCTAssertTrue(app.cells.firstMatch.waitForExistence(timeout: 20), "Карта showed no rows")
        app.cells.firstMatch.tap()
        let search = app.buttons["Търсене по номер"]
        XCTAssertTrue(search.waitForExistence(timeout: 20), "no magnifier on the block's map\n\(app.debugDescription)")
        let assistant = app.buttons["Агрент"]
        XCTAssertTrue(assistant.waitForExistence(timeout: 10), "no ✨ on the block's page")
        let fullScreen = app.buttons["Цял екран"]
        XCTAssertGreaterThan(assistant.frame.minY, app.maps.firstMatch.frame.maxY, "in the page ✨ is on the map")
        capture("31c-assistant-in-the-page", app: app)
        fullScreen.tap()
        let back = app.buttons["Обратно в страницата"]
        XCTAssertTrue(back.waitForExistence(timeout: 5), "the map did not go full screen")
        Thread.sleep(forTimeInterval: 1)
        XCTAssertGreaterThanOrEqual(assistant.frame.minY, search.frame.maxY - 1, "✨ is not under the magnifier")
        XCTAssertLessThan(assistant.frame.maxY, back.frame.minY, "✨ is not above the map's buttons")
        capture("31d-assistant-full-screen", app: app)
        back.tap()
        XCTAssertTrue(fullScreen.waitForExistence(timeout: 5), "the map did not go back into the page")
        Thread.sleep(forTimeInterval: 1)
        XCTAssertGreaterThan(assistant.frame.minY, app.maps.firstMatch.frame.maxY, "✨ stayed on the map")
    }

    // MARK: - The wind and clouds on a block's own map (owner, 2026-11-07)

    /// Карта → the first block → the wind disc above «Моето
    /// местоположение»: streaks and clouds over the parcels, and «Вятър
    /// сега» with the sky at the block. Nothing calls Open-Meteo.
    func testWindOnTheBlockMap() {
        let app = XCUIApplication()
        app.launchArguments.append(Self.seamArgument)
        app.launch()
        assertSeamActive(app)
        app.tabBars.buttons["Карта"].tap()
        showBlocks(app)
        XCTAssertTrue(app.cells.firstMatch.waitForExistence(timeout: 20), "Карта showed no rows")
        app.cells.firstMatch.tap()
        let toggle = app.buttons["Вятър на картата"]
        XCTAssertTrue(toggle.waitForExistence(timeout: 20), "no wind disc on the block's map\n\(app.debugDescription)")
        XCTAssertEqual(toggle.value as? String, "изключен")
        toggle.tap()
        let now = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Вятър сега'")).firstMatch
        XCTAssertTrue(now.waitForExistence(timeout: 10), "no «Вятър сега»\n\(app.debugDescription)")
        XCTAssertEqual(toggle.value as? String, "включен")
        // The slider, ▶ and the legend under the map (owner, 2026-11-07).
        let play = app.buttons["Пусни"]
        XCTAssertTrue(play.waitForExistence(timeout: 5), "no ▶ under the map\n\(app.debugDescription)")
        XCTAssertTrue(app.sliders["Час"].exists, "no hour slider")
        Thread.sleep(forTimeInterval: 3)
        capture("31a-wind-on-block-map", app: app)
        play.tap()
        Thread.sleep(forTimeInterval: 5)
        capture("31b-wind-on-block-map-later", app: app)
        app.buttons["Пауза"].tap()
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Вятър в '")).firstMatch.exists,
                      "▶ did not move the hour\n\(app.debugDescription)")
        // Zoomed out (owner, 2026-11-16: the clouds and the В/Н signs
        // stopped matching the map): the layers must stay on the land, and
        // the map stops short of the globe.
        let map = app.maps.firstMatch
        if map.exists {
            for _ in 0..<4 { map.pinch(withScale: 0.4, velocity: -1.5) }
            Thread.sleep(forTimeInterval: 3)
            capture("31c-wind-zoomed-out", app: app)
        }
        toggle.tap()
        let anyLine = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Вятър сега' OR label BEGINSWITH 'Вятър в '"))
        XCTAssertFalse(anyLine.firstMatch.waitForExistence(timeout: 2), "the wind stayed on")
        XCTAssertFalse(app.buttons["Пусни"].exists, "the hour bar stayed under the map")
    }

    // MARK: - Search by number on a block's map (#711, owner 2026-12-03)

    /// Карта → the block → the magnifier: four synthetic numbers — SYNTH-1's
    /// own (00000.1.1), one the cadastre fixture has (00000.2.5), one it has
    /// not (00000.9.9), and a field number the farm does not have (1234).
    /// The map jumps to the first result, the target button steps to the
    /// next, a trip to another tab and back leaves the keyboard down, and
    /// «Затвори» gives the button back to the parcels. Nothing is written:
    /// the cadastre's lookup is a GET, answered from `cadastre-lookup.json`.
    func testParcelMapSearchByNumber() {
        let app = XCUIApplication()
        app.launchArguments.append(Self.seamArgument)
        app.launch()
        assertSeamActive(app)
        app.tabBars.buttons["Карта"].tap()
        showBlocks(app)
        XCTAssertTrue(app.cells.firstMatch.waitForExistence(timeout: 20), "Карта showed no rows")
        app.cells.firstMatch.tap()
        let open = app.buttons["Търсене по номер"]
        XCTAssertTrue(open.waitForExistence(timeout: 20), "no magnifier on the block's map\n\(app.debugDescription)")
        open.tap()
        // By its label: a vertical-axis TextField reaches the tree as a text
        // view with the search-field trait (see `captureFarmSearch`).
        let fields = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label == %@ AND elementType != %d", "Номер на парцел",
                                  XCUIElement.ElementType.image.rawValue))
        _ = fields.firstMatch.waitForExistence(timeout: 5)
        guard let field = fields.allElementsBoundByIndex.first(where: { $0.isHittable }) else {
            XCTFail("no search field above the map\n\(app.debugDescription)")
            return
        }
        // Focused as it opens: a tap on a field that already has the keyboard
        // brings up the system's edit menu over the map.
        if !app.keyboards.firstMatch.waitForExistence(timeout: 3) { field.tap() }
        Thread.sleep(forTimeInterval: 1)
        capture("32a-parcel-map-search-open", app: app)
        field.typeText("00000.1.1; 00000.2.5; 00000.9.9; 1234\n")
        let summary = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Намерени са 2 парцела"))
        XCTAssertTrue(summary.firstMatch.waitForExistence(timeout: 15),
                      "the search did not find SYNTH-1 and the cadastre's parcel\n\(app.debugDescription)")
        let next = app.buttons["Следващ резултат"]
        XCTAssertTrue(next.waitForExistence(timeout: 5), "the target button does not walk the results")
        // The camera's flight to the first result.
        Thread.sleep(forTimeInterval: 3)
        capture("32b-parcel-map-search-first", app: app)
        next.tap()
        Thread.sleep(forTimeInterval: 3)
        capture("32c-parcel-map-search-next", app: app)
        // The notes below the results: the number the cadastre does not
        // have, and the one the farm does not. The list under the map is a
        // short window, so it is dragged up from the summary's own row,
        // slowly and held at the end: a swipe on the screen's first
        // collection view landed on the tab bar and opened Борса, and a fast
        // drag flung the list past the whole search section.
        let from = summary.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        from.press(forDuration: 0.05, thenDragTo: from.withOffset(CGVector(dx: 0, dy: -120)),
                   withVelocity: .slow, thenHoldForDuration: 0.3)
        let missing = app.staticTexts["Не е намерен: 00000.9.9."]
        XCTAssertTrue(missing.waitForExistence(timeout: 5),
                      "«Не е намерен» is not said for the number the cadastre lacks\n\(app.debugDescription)")
        XCTAssertTrue(app.staticTexts["Не е намерен в стопанството: 1234."].exists,
                      "the number the farm does not have is not said\n\(app.debugDescription)")
        capture("32d-parcel-map-search-notes", app: app)
        let close = app.buttons["Затвори търсенето"]
        XCTAssertTrue(close.waitForExistence(timeout: 5), "no «Затвори» on the search bar")
        // Another tab and back, the search still open: the field focused
        // once, as it opened, and must not pull the keyboard up again.
        app.tabBars.buttons["Борса"].tap()
        app.tabBars.buttons["Карта"].tap()
        XCTAssertTrue(close.waitForExistence(timeout: 10), "the search did not stay open on the way back")
        XCTAssertFalse(app.keyboards.firstMatch.waitForExistence(timeout: 2),
                       "the keyboard came up over the map again")
        close.tap()
        XCTAssertTrue(app.buttons["Следващ парцел"].waitForExistence(timeout: 5),
                      "closing the search did not give the target button back to the parcels")
        XCTAssertTrue(open.waitForExistence(timeout: 5), "the magnifier did not come back")
    }

    // MARK: - The assistant's analysis of a parcel's risk (owner, 2026-11-07)

    /// Карта → a block → SYNTH-1's history → its «Риск»: the assistant's
    /// sheet opens with the question already asked, and the seam's synthetic
    /// answer arrives. Nothing reaches the assistant.
    func testRiskAnalysisFromTheHistory() {
        let app = XCUIApplication()
        app.launchArguments += [Self.seamArgument, "AGRENT_UITEST_ASSISTANT"]
        app.launch()
        assertSeamActive(app)
        app.tabBars.buttons["Карта"].tap()
        showBlocks(app)
        XCTAssertTrue(app.cells.firstMatch.waitForExistence(timeout: 20), "Карта showed no rows")
        app.cells.firstMatch.tap()
        let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "SYNTH-1")).firstMatch
        for _ in 0..<4 where !(row.exists && row.isHittable) {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.85))
                .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.45)))
        }
        XCTAssertTrue(row.waitForExistence(timeout: 10), "no SYNTH-1 row")
        row.tap()
        let risk = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Риск,'")).firstMatch
        // In «Какво», under «Къде» (#801).
        _ = app.navigationBars["История"].waitForExistence(timeout: 15)
        // Folded until its title is pressed (owner, 2026-12-26).
        let folded = app.buttons["Риск"].firstMatch
        for _ in 0..<5 where !(folded.exists && folded.isHittable) { app.swipeUp(velocity: .slow) }
        folded.tap()
        for _ in 0..<5 where !risk.exists { app.swipeUp() }
        XCTAssertTrue(risk.waitForExistence(timeout: 15), "«Риск» is not a button\n\(app.debugDescription)")
        // The app's own words under the readings (owner, 2026-11-07).
        XCTAssertTrue(risk.label.contains("Културата е зелена"), "no app explanation: \(risk.label)")
        // How even the field is (#562 stage 2), over the visible part only.
        XCTAssertTrue(risk.label.contains("от видимата част на парцела"), "no evenness: \(risk.label)")
        XCTAssertTrue(risk.label.contains("Най-слаба е северозападната част"), "no weakest part: \(risk.label)")
        // What «Влага» measures is behind the title's «ⓘ» (owner, 2026-12-26);
        // the rain since the picture stays in the reading (2026-11-08).
        XCTAssertTrue(app.buttons["Пояснение: Риск"].exists, "no «ⓘ» by «Риск»\n\(app.debugDescription)")
        let rained = NSPredicate(format: "label CONTAINS %@", "е валяло 42")
        XCTAssertTrue(app.buttons.matching(rained).firstMatch.waitForExistence(timeout: 10),
                      "no rain since the picture\n\(risk.label)")
        Thread.sleep(forTimeInterval: 1)
        capture("32-risk-explanation", app: app)
        // The last 14 days under it (#562): the period picker, the chart as
        // one stop, and the change in words, from the fixture's passes.
        XCTAssertTrue(app.buttons["14 дни"].waitForExistence(timeout: 10), "no period picker\n\(app.debugDescription)")
        XCTAssertTrue(app.buttons["14 дни"].isSelected, "the trend did not open on 14 days")
        let chart = app.descendants(matching: .any)["Зеленина и влага за 14 дни"]
        XCTAssertTrue(chart.waitForExistence(timeout: 10), "no trend chart\n\(app.debugDescription)")
        let change = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "За 14 дни зеленината спадна")).firstMatch
        XCTAssertTrue(change.exists, "no change in words under the chart")
        app.swipeUp()
        Thread.sleep(forTimeInterval: 1)
        capture("32b-risk-trend", app: app)
        // The chart's menu (owner, 2026-11-16): rain per day, from the seam's
        // invented days, then back to the indices so the next run opens on them.
        let metric = app.buttons.matching(NSPredicate(format: "label CONTAINS %@ OR value CONTAINS %@",
                                                      "Зеленина и влага", "Зеленина и влага")).firstMatch
        XCTAssertTrue(metric.waitForExistence(timeout: 10), "no metric menu\n\(app.debugDescription)")
        metric.tap()
        let rainItem = app.buttons["Валежи, л/м²"]
        XCTAssertTrue(rainItem.waitForExistence(timeout: 10), "no rain in the menu\n\(app.debugDescription)")
        rainItem.tap()
        let rainChart = app.descendants(matching: .any)["Валежи за 14 дни"]
        XCTAssertTrue(rainChart.waitForExistence(timeout: 10), "no rain chart\n\(app.debugDescription)")
        Thread.sleep(forTimeInterval: 1)
        capture("32c-risk-rain", app: app)
        app.buttons.matching(NSPredicate(format: "label CONTAINS %@ OR value CONTAINS %@",
                                         "Валежи", "Валежи")).firstMatch.tap()
        let back = app.buttons["Зеленина и влага"]
        if back.waitForExistence(timeout: 5) { back.tap() }
        app.swipeDown()
        Thread.sleep(forTimeInterval: 1)
        risk.tap()
        Thread.sleep(forTimeInterval: 4)
        capture("32a-risk-analysis", app: app)
        // The assistant's sheet, answering: the question has scrolled above
        // the answer by now, so it is the sheet and its answer that are
        // looked for, not the question's row.
        XCTAssertTrue(app.navigationBars["Агрент"].waitForExistence(timeout: 10),
                      "«Риск» opened no assistant\n\(app.debugDescription)")
        XCTAssertTrue(app.textFields["Въпрос"].exists, "no composer to ask on")
        tapSheetClose(app)
    }

    // MARK: - «Машини» (#574)

    /// The farm's machines, as an owner opens them from the menu: the map,
    /// a row per machine, the tracker register, a machine's day, and the
    /// «Нов тракер» form, opened and left without saving (a write).
    func testMachines() {
        let app = XCUIApplication()
        app.launchArguments.append(Self.seamArgument)
        app.launch()
        assertSeamActive(app)
        XCTAssertTrue(openMenu(app), "no «Меню» button on the root")
        XCTAssertTrue(tapMenuRow("Машини", in: app), "no «Машини» row for the owner\n\(app.debugDescription)")
        let tractor = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Синтетичен трактор")).firstMatch
        XCTAssertTrue(tractor.waitForExistence(timeout: 15), "no machine rows\n\(app.debugDescription)")
        XCTAssertTrue(tractor.label.contains("Движи се"), "the moving state is not said: \(tractor.label)")
        XCTAssertTrue(tractor.label.contains("John Deere (JDLink)"), "the position source is not named: \(tractor.label)")
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Няма източник на местоположение"))
            .firstMatch.exists, "a machine with no source is not said so")
        Thread.sleep(forTimeInterval: 3)
        capture("40-machines", app: app)

        tractor.tap()
        XCTAssertTrue(app.staticTexts["Обработени парцели"].waitForExistence(timeout: 10)
                      || app.otherElements["Обработени парцели"].exists, "the day did not open\n\(app.debugDescription)")
        let weak = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "вероятно")).firstMatch
        XCTAssertTrue(weak.waitForExistence(timeout: 10), "a weak match is not offered as one")
        Thread.sleep(forTimeInterval: 3)
        capture("40a-machine-day", app: app)

        // The worked parcels offered as a «Нов запис»: the form opens, and is
        // left with «Отказ» (saving would be a write to the ДНЕВНИК).
        let record = app.buttons["Нов запис от тези парцели"]
        for _ in 0..<4 where !(record.exists && record.isHittable) { app.swipeUp() }
        XCTAssertTrue(record.waitForExistence(timeout: 5), "the worked parcels are not offered as a record")
        record.tap()
        XCTAssertTrue(app.navigationBars["Ново мероприятие"].waitForExistence(timeout: 10), "the entry form did not open")
        app.navigationBars["Ново мероприятие"].buttons["Отказ"].tap()
        XCTAssertTrue(app.navigationBars["Синтетичен трактор"].waitForExistence(timeout: 5), "the form did not close")
        goBack(app)

        let add = app.navigationBars["Машини"].buttons["Нов тракер"]
        XCTAssertTrue(add.waitForExistence(timeout: 5), "no «Нов тракер» in the bar")
        add.tap()
        XCTAssertTrue(app.navigationBars["Нов тракер"].waitForExistence(timeout: 5), "the form did not open")
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "gps.example.invalid"))
            .firstMatch.waitForExistence(timeout: 5), "the device setup is not the server's")
        XCTAssertFalse(app.navigationBars["Нов тракер"].buttons["Запази"].isEnabled,
                       "saving is open before the drivers were confirmed informed")
        capture("40b-new-tracker", app: app)
        app.navigationBars["Нов тракер"].buttons["Отказ"].tap()
    }

    // MARK: - «Канали» (P9.8, #583)

    /// The channels from the menu: the directory by group, a feed with a
    /// question, a deleted post and no ids, a thread, and the reply form,
    /// opened and left without sending (a post is a write).
    func testChannels() {
        let app = XCUIApplication()
        app.launchArguments.append(Self.seamArgument)
        app.launch()
        assertSeamActive(app)
        XCTAssertTrue(openMenu(app), "no «Меню» button on the root")
        XCTAssertTrue(tapMenuRow("Канали", in: app), "no «Канали» row\n\(app.debugDescription)")
        let wheat = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Пшеница")).firstMatch
        XCTAssertTrue(wheat.waitForExistence(timeout: 15), "the directory shows no channels\n\(app.debugDescription)")
        XCTAssertTrue(app.staticTexts["Моите канали"].exists || app.otherElements["Моите канали"].exists,
                      "joined channels are not first")
        capture("43-channels", app: app)
        wheat.tap()
        let question = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "житна пиявица")).firstMatch
        XCTAssertTrue(question.waitForExistence(timeout: 10), "the feed shows no posts\n\(app.debugDescription)")
        XCTAssertTrue(question.label.contains("Синтетичен Земеделец, Синтетична ферма"), "no name + farm: \(question.label)")
        XCTAssertTrue(app.staticTexts["Публикацията не е налична."].exists, "a deleted post is not shown as such")
        let removed = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Публикацията не е налична.")).firstMatch
        XCTAssertFalse(removed.label.contains("Член на канала"), "a removed post names its author: \(removed.label)")
        XCTAssertFalse(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "usr_")).firstMatch.exists,
                       "an internal user id is on screen")
        capture("43a-channel-feed", app: app)
        question.tap()
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Благодаря"))
            .firstMatch.waitForExistence(timeout: 10), "the thread shows no replies")
        capture("43b-channel-thread", app: app)
        let reply = app.navigationBars.buttons["Отговори"]
        XCTAssertTrue(reply.waitForExistence(timeout: 5), "no «Отговори» in the bar")
        reply.tap()
        XCTAssertTrue(app.navigationBars["Отговор"].waitForExistence(timeout: 5), "the reply form did not open")
        XCTAssertFalse(app.navigationBars["Отговор"].buttons["Изпрати"].isEnabled, "«Изпрати» is open with nothing typed")
        // No display name yet: asked first, optional, and «Запази» waits
        // for one (agri-saas #2989). Nothing is saved: that is a write.
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Как да Ви наричаме"))
            .firstMatch.waitForExistence(timeout: 5), "the name prompt did not show")
        XCTAssertTrue(app.buttons["Не сега"].exists, "the name is not optional")
        XCTAssertFalse(app.buttons["Запази"].isEnabled, "«Запази» is open with no name")
        capture("43c-channel-name-prompt", app: app)
        app.navigationBars["Отговор"].buttons["Отказ"].tap()
    }

    // MARK: - «Вдъхновение» (#580)

    /// The library from the menu: a shelf, a book with its notes, a chapter,
    /// and the way on to the next. An invented book only.
    func testInspirationLibrary() {
        let app = XCUIApplication()
        app.launchArguments.append(Self.seamArgument)
        app.launch()
        assertSeamActive(app)
        XCTAssertTrue(openMenu(app), "no «Меню» button on the root")
        XCTAssertTrue(tapMenuRow("Вдъхновение", in: app), "no «Вдъхновение» row\n\(app.debugDescription)")
        let book = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Синтетична книга")).firstMatch
        XCTAssertTrue(book.waitForExistence(timeout: 15), "the shelf shows no book\n\(app.debugDescription)")
        Thread.sleep(forTimeInterval: 1)
        capture("42-inspiration", app: app)
        book.tap()
        let first = app.buttons["Глава 1: Първа глава"]
        XCTAssertTrue(first.waitForExistence(timeout: 10), "the book shows no chapters in order\n\(app.debugDescription)")
        capture("42a-book", app: app)
        first.tap()
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Първият абзац на първата глава"))
            .firstMatch.waitForExistence(timeout: 10), "the chapter's text is not shown")
        let next = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Следваща глава")).firstMatch
        XCTAssertTrue(next.waitForExistence(timeout: 5), "no way on to the next chapter")
        capture("42b-chapter", app: app)
        next.tap()
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Първият абзац на втората глава"))
            .firstMatch.waitForExistence(timeout: 5), "«Следваща глава» did not move on")
    }

    // MARK: - «Почвен анализ» in a parcel's history (agri-saas #4012)

    func testSoilAnalysis() { walkSoilAnalysis(at: nil) }
    func testSoilAnalysisAtTheLargestText() { walkSoilAnalysis(at: "UICTContentSizeCategoryAccessibilityXXXL") }

    /// Риск → SYNTH-1's history → the folded title → the newest report, the
    /// earlier one by its day, and the correction's form. Nothing is saved.
    private func walkSoilAnalysis(at size: String?) {
        let app = XCUIApplication()
        app.launchArguments.append(Self.seamArgument)
        if let size { app.launchArguments += ["-UIPreferredContentSizeCategoryName", size] }
        app.launch()
        assertSeamActive(app)
        let suffix = size == nil ? "" : "-largest"
        XCTAssertTrue(openMenu(app), "no «Меню» button on the root")
        XCTAssertTrue(tapMenuRow("Риск", in: app), "«Риск» is not in the menu")
        // SYNTH-1: the parcel the fixtures have a history of.
        let history = app.buttons["История на парцел SYNTH-1"]
        _ = history.waitForExistence(timeout: 20)
        for _ in 0..<8 where !(history.exists && history.isHittable) { drag(app, from: 0.85, to: 0.45) }
        XCTAssertTrue(history.exists, "no «История» on SYNTH-1's row\n\(app.debugDescription)")
        history.tap()
        XCTAssertTrue(app.navigationBars["История"].waitForExistence(timeout: 10), "no history")
        let title = app.buttons["Почвен анализ"]
        for _ in 0..<14 where !(title.exists && title.isHittable) { drag(app, from: 0.85, to: 0.45) }
        XCTAssertTrue(title.waitForExistence(timeout: 5), "no «Почвен анализ» in «Грижа»\n\(app.debugDescription)")
        title.tap()
        // By the day alone: the space before «г.» is one that does not break.
        let earlier = app.buttons.matching(NSPredicate(format: "label BEGINSWITH '2 октомври 2023'")).firstMatch
        for _ in 0..<6 where title.frame.minY > app.frame.height * 0.3 { drag(app, from: 0.75, to: 0.55) }
        Thread.sleep(forTimeInterval: 1)
        capture("56a-soil-analysis\(suffix)", app: app)
        for _ in 0..<12 where !(earlier.exists && earlier.isHittable) { drag(app, from: 0.85, to: 0.55) }
        XCTAssertTrue(earlier.exists, "the earlier report is not there\n\(app.debugDescription)")
        let correct = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Коригирай анализа от 14 септември 2026'")).firstMatch
        for _ in 0..<12 where !(correct.exists && correct.isHittable) { drag(app, from: 0.5, to: 0.75) }
        correct.tap()
        XCTAssertTrue(app.navigationBars["Промени анализа"].waitForExistence(timeout: 10), "no form\n\(app.debugDescription)")
        Thread.sleep(forTimeInterval: 1)
        capture("56b-soil-analysis-form\(suffix)", app: app)
        app.swipeUp()
        Thread.sleep(forTimeInterval: 1)
        capture("56c-soil-analysis-form-end\(suffix)", app: app)
        app.buttons["Отказ"].firstMatch.tap()
        // A new one, which may be read from the paper.
        app.navigationBars["История"].buttons["Добави"].tap()
        app.buttons["Запиши почвен анализ"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Прочети от снимка или PDF"].waitForExistence(timeout: 10), "no reading from the paper\n\(app.debugDescription)")
        Thread.sleep(forTimeInterval: 1)
        capture("56d-soil-analysis-new\(suffix)", app: app)
    }

    /// From low on the page: a swipe from the middle lands on a map and pans it.
    private func drag(_ app: XCUIApplication, from start: Double, to end: Double) {
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: start))
            .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: end)))
    }

    // MARK: - Риск: «История» opens the history (agrent-ios#386)

    /// What follows from a field's records, and «Защо?» (agri-saas #4041): a
    /// planned harvest too early, with the task and the diary record behind it.
    func testWhatFollowsOnTheParcel() {
        let app = XCUIApplication()
        app.launchArguments += [Self.seamArgument, "AGRENT_UITEST_ASSISTANT"]
        app.launch()
        assertSeamActive(app)
        app.tabBars.buttons["Карта"].tap()
        showBlocks(app)
        XCTAssertTrue(app.cells.firstMatch.waitForExistence(timeout: 20), "Карта showed no rows")
        app.cells.firstMatch.tap()
        let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "SYNTH-1")).firstMatch
        for _ in 0..<4 where !(row.exists && row.isHittable) {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.85))
                .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.45)))
        }
        XCTAssertTrue(row.waitForExistence(timeout: 10), "no SYNTH-1 row")
        row.tap()
        XCTAssertTrue(app.navigationBars["История"].waitForExistence(timeout: 10))
        let plan = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Планираното за'")).firstMatch
        for _ in 0..<4 where !(plan.exists && plan.isHittable) { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(plan.exists, "no conclusion on the parcel\n\(app.debugDescription)")
        capture("05e-what-follows", app: app)
        app.buttons.matching(NSPredicate(format: "label == 'Защо?'")).firstMatch.tap()
        let task = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Задача „Жътва'")).firstMatch
        XCTAssertTrue(task.waitForExistence(timeout: 5), "«Защо?» opened nothing\n\(app.debugDescription)")
        capture("05f-what-follows-why", app: app)
    }

    /// The owner tapped «История» on a risk row and nothing happened
    /// (2026-10-21). The button pushed through a `pushRoute` read from
    /// outside the stack. This opens Риск from the menu, as the owner does,
    /// taps the first row's «История», and asserts that the history screen
    /// came up.
    func testRiskHistoryOpens() {
        let app = XCUIApplication()
        app.launchArguments.append(Self.seamArgument)
        app.launch()
        assertSeamActive(app)
        XCTAssertTrue(openMenu(app), "no «Меню» button on the root")
        XCTAssertTrue(tapMenuRow("Риск", in: app), "«Риск» is not in the menu")
        let history = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'История на парцел'")).firstMatch
        XCTAssertTrue(history.waitForExistence(timeout: 20), "no «История» on a risk row\n\(app.debugDescription)")
        let parcelName = history.label.replacingOccurrences(of: "История на парцел ", with: "")
        XCTAssertTrue(app.navigationBars["Риск по парцели"].exists, "positive control: Риск's bar is named so")
        history.tap()
        let opened = app.navigationBars["История"].waitForExistence(timeout: 10)
        Thread.sleep(forTimeInterval: 2)
        capture("05b-risk-history", app: app)
        XCTAssertTrue(opened, "«История» did not open the parcel's history\n\(app.debugDescription)")
        XCTAssertFalse(app.navigationBars["Риск по парцели"].exists, "«История» opened behind Риск")
        // Its «+», as from Карта: Риск passes the block it shows (owner,
        // 2026-11-06), and the risk card too: the same screen either way
        // (owner, 2026-11-07).
        XCTAssertTrue(app.navigationBars["История"].buttons["Добави"].waitForExistence(timeout: 5),
                      "no «+» on the history from Риск")
        app.buttons["Риск"].firstMatch.tap()
        XCTAssertTrue(app.descendants(matching: .any)
            .matching(NSPredicate(format: "label BEGINSWITH 'Риск,'")).firstMatch.waitForExistence(timeout: 10),
                      "no risk card on the history from Риск\n\(app.debugDescription)")
        // The parcel on the map at the top (owner, 2026-11-06).
        XCTAssertTrue(app.descendants(matching: .any)["\(parcelName) на картата"].waitForExistence(timeout: 5),
                      "no map of the parcel on its history\n\(app.debugDescription)")
        goBack(app)

        // The row itself opens the history too (owner, 2026-11-06).
        let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", parcelName)).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10), "the risk row is not a button\n\(app.debugDescription)")
        row.tap()
        XCTAssertTrue(app.navigationBars["История"].waitForExistence(timeout: 10), "the row did not open the history")
        // ON TOP of Риск, in its sheet: a history pushed on the tab behind
        // the sheet has a bar too, under Риск's (owner, 2026-11-06).
        XCTAssertFalse(app.navigationBars["Риск по парцели"].exists,
                       "the history opened behind Риск\n\(app.debugDescription)")
        Thread.sleep(forTimeInterval: 2)
        capture("05b2-risk-row-history", app: app)
        // «Застраховай», the bar's rightmost (owner, 2026-11-06).
        goBack(app)
        assertRightmostInBar("Застраховай", app: app)
        capture("05c-risk-insure", app: app)
    }

    // MARK: - Борса: the map filters the board (agrent-ios#417)

    /// Борса → «Покажи карта» → Плевен: the oblast turns green, the summary
    /// says «Област: Плевен», and the board under the map is the filter's
    /// answer. Ends on the list with no filter, since the view is remembered.
    func testExchangeMapFiltersByRegion() {
        let app = XCUIApplication()
        app.launchArguments.append(Self.seamArgument)
        app.launch()
        assertSeamActive(app)
        let tab = labelled("Борса", in: app.tabBars.buttons)
        XCTAssertTrue(tab.waitForExistence(timeout: 10), "no «Борса» tab")
        tab.tap()
        let toMap = app.buttons["Покажи карта"]
        if toMap.waitForExistence(timeout: 10) { toMap.tap() }
        // The map's proxy is the Button; the region row under the map has
        // the same words and no action.
        let pleven = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Плевен'")).firstMatch
        XCTAssertTrue(pleven.waitForExistence(timeout: 15), "no Плевен on the map\n\(app.debugDescription)")
        pleven.tap()
        let summary = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Област: Плевен'")).firstMatch
        XCTAssertTrue(summary.waitForExistence(timeout: 10), "the tap did not filter\n\(app.debugDescription)")
        Thread.sleep(forTimeInterval: 1)
        capture("06b-exchange-map-filtered", app: app)

        app.buttons["Изчисти областите"].firstMatch.tap()
        XCTAssertFalse(summary.waitForExistence(timeout: 3), "«Изчисти» left the filter on")
        let toList = app.buttons["Покажи списък"]
        if toList.waitForExistence(timeout: 5) { toList.tap() }
    }

    // MARK: - Калкулатор: «Всички» or one crop (owner 2026-10-24)

    /// The dropdown, «Всички» with the farm block on top and every crop under
    /// it, then one crop alone. Ends back on «Всички», since the choice is
    /// remembered across launches and the next run should start where this
    /// one did.
    func testCalculatorAllAndOneCrop() {
        let app = XCUIApplication()
        app.launchArguments.append(Self.seamArgument)
        app.launch()
        assertSeamActive(app)
        let tab = labelled("Калкулатор", in: app.tabBars.buttons)
        XCTAssertTrue(tab.waitForExistence(timeout: 10), "no «Калкулатор» tab")
        tab.tap()
        let picker = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Култура:'")).firstMatch
        XCTAssertTrue(picker.waitForExistence(timeout: 20), "no crop dropdown\n\(app.debugDescription)")

        choose("Всички", from: picker, in: app)
        XCTAssertTrue(app.staticTexts["Общо за стопанството"].waitForExistence(timeout: 5),
                      "«Всички» has no farm block\n\(app.debugDescription)")
        Thread.sleep(forTimeInterval: 1)
        capture("09c-calculator-all", app: app)
        // How much of it is subsidies, behind «ⓘ» (#1017).
        let info = app.buttons["Пояснение: Нетна стойност"]
        XCTAssertTrue(info.exists, "no «ⓘ» at the net worth\n\(app.debugDescription)")
        let inside = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'В това число очаквани субсидии'")).firstMatch
        XCTAssertFalse(inside.exists, "the subsidies stand open")
        info.tap()
        XCTAssertTrue(inside.waitForExistence(timeout: 5), "«ⓘ» opened nothing")
        Thread.sleep(forTimeInterval: 1)
        capture("09c1-calculator-subsidies", app: app)
        info.tap()

        // Each crop folded under «Всички» (owner, 2026-11-06): one line, a
        // tap opens its figures.
        let wheat = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Пшеница'")).firstMatch
        XCTAssertTrue(reveal(wheat, in: app, what: "the folded «Пшеница»"), "no folded crop\n\(app.debugDescription)")
        XCTAssertFalse(app.staticTexts["Очаквана реколта"].exists, "a crop is open before it is tapped")
        Thread.sleep(forTimeInterval: 1)
        capture("09c2-calculator-crops-folded", app: app)
        wheat.tap()
        XCTAssertTrue(app.staticTexts["Очаквана реколта"].waitForExistence(timeout: 5), "the tap did not open the crop")
        Thread.sleep(forTimeInterval: 1)
        capture("09c3-calculator-crop-open", app: app)
        wheat.tap()
        app.swipeDown()

        choose("Пшеница", from: picker, in: app)
        XCTAssertTrue(app.buttons["Култура: Пшеница"].waitForExistence(timeout: 5),
                      "the dropdown does not say «Пшеница»\n\(app.debugDescription)")
        XCTAssertFalse(app.staticTexts["Общо за стопанството"].exists, "one crop shows no farm block")
        Thread.sleep(forTimeInterval: 1)
        capture("09d-calculator-one-crop", app: app)

        // The number the harvest comes from (agri-saas #4085).
        let expected = app.buttons["expectedYield.WHEAT"]
        XCTAssertTrue(expected.waitForExistence(timeout: 5), "no expected yield on the crop\n\(app.debugDescription)")
        expected.tap()
        let field = app.textFields["expectedYield.field"]
        XCTAssertTrue(field.waitForExistence(timeout: 5), "the row opened no field\n\(app.debugDescription)")
        XCTAssertEqual(field.value as? String, "500")
        Thread.sleep(forTimeInterval: 1)
        capture("09e-expected-yield", app: app)
        app.buttons["Отказ"].tap()

        choose("Всички", from: app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Култура:'")).firstMatch,
               in: app)
    }

    /// Opens a SwiftUI `Menu` and taps one of its items, waiting for the menu
    /// to animate in — an immediate tap finds nothing.
    private func choose(_ item: String, from menu: XCUIElement, in app: XCUIApplication) {
        menu.tap()
        let entry = app.buttons.matching(NSPredicate(format: "label == %@", item)).firstMatch
        XCTAssertTrue(entry.waitForExistence(timeout: 5), "the menu has no «\(item)»\n\(app.debugDescription)")
        entry.tap()
    }

    // MARK: - Тенденции: one price, one line, one row (agrent-ios#409)

    /// The owner's screenshot had a chart with no number above it and a
    /// quotation list under it. Now: the price large, its change, the line,
    /// and one row saying whose price it is.
    func testTrendsShowsOnePrice() {
        let app = XCUIApplication()
        app.launchArguments.append(Self.seamArgument)
        app.launch()
        assertSeamActive(app)
        XCTAssertTrue(openMenu(app), "no «Меню» button on the root")
        XCTAssertTrue(tapMenuRow("Тенденции", in: app), "«Тенденции» is not in the menu")
        let price = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label BEGINSWITH '208,62' AND label CONTAINS 'евро на тон'")).firstMatch
        XCTAssertTrue(price.waitForExistence(timeout: 20), "no headline price\n\(app.debugDescription)")
        let source = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'България'")).count
        XCTAssertEqual(source, 1, "one info row under the chart, not a legend\n\(app.debugDescription)")
        Thread.sleep(forTimeInterval: 1)
        capture("07a-trends-one-price", app: app)

        // Slid back over the older prices, and home again by itself (#1017).
        let chart = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Графика на цената'")).firstMatch
        XCTAssertTrue(chart.waitForExistence(timeout: 10), "no curve\n\(app.debugDescription)")
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'По-стари цени'")).firstMatch.exists,
                      "nothing to slide back over\n\(app.debugDescription)")
        let home = chart.frame.minX, y = chart.frame.midY
        XCTAssertLessThan(abs(home), 60, "it does not rest at the last price")
        let origin = app.coordinate(withNormalizedOffset: .zero)
        origin.withOffset(CGVector(dx: 60, dy: y)).press(forDuration: 0.02, thenDragTo: origin.withOffset(CGVector(dx: 330, dy: y)))
        Thread.sleep(forTimeInterval: 1.5)
        capture("07b-trends-slid", app: app)
        XCTAssertGreaterThan(chart.frame.minX - home, 100, "it did not slide")
        Thread.sleep(forTimeInterval: 6)
        XCTAssertEqual(chart.frame.minX, home, accuracy: 2, "it did not come back")
    }

    // MARK: - «Нова задача» → «Парцели» (agrent-ios#388)

    /// Задачи → + → a title → «Напред» → «Парцели»: the fixture farm's one
    /// block is chosen for the person, its parcels are listed, and choosing
    /// all of them is counted at the bottom. Stops before «Създай»: nothing
    /// is written, and the seam refuses writes anyway.
    func testNewTaskParcelsStep() {
        let app = XCUIApplication()
        app.launchArguments.append(Self.seamArgument)
        app.launch()
        assertSeamActive(app)
        // From the menu: «Задачи» is never on the phone's bar (#714).
        openTasksFromMenu(app)
        let plus = app.buttons["Нова задача"]
        XCTAssertTrue(plus.waitForExistence(timeout: 15), "no + on Задачи")
        plus.tap()
        chooseBlankTask(app)
        // The sheet has to be IN the accessibility tree, which it wasn't
        // while the + sat in an `.overlay` (#388): this is the assertion
        // that caught it.
        XCTAssertTrue(app.navigationBars["Нова задача"].waitForExistence(timeout: 10),
                      "«Нова задача» is not in the accessibility tree")
        // The first field on the form; the description is the second.
        let title = app.textFields.firstMatch
        XCTAssertTrue(title.waitForExistence(timeout: 10), "no «Заглавие»\n\(app.debugDescription)")
        title.tap()
        title.typeText("Синтетична задача")
        // The page's four boxes (#886): «Къде» opens the parcels as «Напред»
        // does, and says how many are chosen once back.
        let place = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Парцели'")).firstMatch
        capture("08d-new-task-form", app: app)
        // At the largest text the row is under the keyboard, or not built yet.
        // By the page's margin: a swipe that starts on the focused title
        // moves its cursor, not the page.
        func scrollForm() {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.02, dy: 0.56))
                .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.02, dy: 0.2)))
            Thread.sleep(forTimeInterval: 0.5)
        }
        // Under the keyboard a row still says it is hittable, and the tap
        // types a letter.
        func aboveKeyboard(_ element: XCUIElement) -> Bool {
            let keys = app.keyboards.firstMatch
            return element.exists && element.isHittable && (!keys.exists || element.frame.maxY < keys.frame.minY)
        }
        for _ in 0..<8 where !aboveKeyboard(place) { scrollForm() }
        XCTAssertTrue(place.waitForExistence(timeout: 5), "the form has no «Парцели» row\n\(app.debugDescription)")
        XCTAssertTrue(place.isEnabled, "«Парцели» dimmed on a titled task")
        capture("08d2-new-task-form-place", app: app)
        place.tap()
        XCTAssertTrue(app.navigationBars["Парцели"].waitForExistence(timeout: 10), "«Парцели» opened no parcels")
        let all = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Избери всички'")).firstMatch
        XCTAssertTrue(all.waitForExistence(timeout: 15), "the one block's parcels weren't listed\n\(app.debugDescription)")
        all.tap()
        let counted = app.staticTexts.matching(NSPredicate(format: "label ENDSWITH 'към задачата.'")).firstMatch
        XCTAssertTrue(counted.waitForExistence(timeout: 5), "the chosen parcels aren't counted")
        XCTAssertTrue(app.buttons["Създай"].exists, "no «Създай» on «Парцели»")
        capture("08e-new-task-parcels", app: app)
        // Back on the form, «Къде» counts them, and «Кой» is under it.
        goBack(app, to: "Нова задача")
        XCTAssertTrue(app.navigationBars["Нова задача"].waitForExistence(timeout: 10), "no way back to the form")
        let counting = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Парцели' AND label MATCHES '.*[0-9]+ парцел.*'")).firstMatch
        for _ in 0..<8 where !counting.exists { scrollForm() }
        XCTAssertTrue(counting.exists, "«Къде» doesn't count the chosen parcels\n\(app.debugDescription)")
        for _ in 0..<3 { scrollForm() }
        capture("08f-new-task-form-who", app: app)
    }

    // MARK: - «Виж на картата» on a recorded treatment (agrent-ios#399)

    /// Дневник → the fixture treatment («Тестов хербицид») → «Виж на картата»:
    /// its three parcels on a map and in a list, then one press of the
    /// target button.
    func testTreatmentMapFromTheJournal() {
        let app = XCUIApplication()
        app.launchArguments.append(Self.seamArgument)
        app.launch()
        assertSeamActive(app)
        openJournal(app)
        let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Тестов хербицид'")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 15), "no fixture treatment on Дневник")
        Thread.sleep(forTimeInterval: 1)
        capture("01d-journal", app: app)
        row.tap()
        Thread.sleep(forTimeInterval: 2)
        capture("01e-journal-entry", app: app)
        let open = app.buttons["Виж на картата"]
        XCTAssertTrue(open.waitForExistence(timeout: 10), "the treatment has no «Виж на картата»\n\(app.debugDescription)")
        open.tap()
        XCTAssertTrue(app.navigationBars["Третирани парцели"].waitForExistence(timeout: 10),
                      "«Виж на картата» opened no map\n\(app.debugDescription)")
        let parcel = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'SYNTH-1'")).firstMatch
        XCTAssertTrue(parcel.waitForExistence(timeout: 10), "the treated parcels aren't listed\n\(app.debugDescription)")
        Thread.sleep(forTimeInterval: 2)
        capture("01f-treatment-map", app: app)
        let target = app.buttons["Следващ парцел"]
        XCTAssertTrue(target.exists, "no target button on the treatment's map")
        target.tap()
        Thread.sleep(forTimeInterval: 1)
        capture("01g-treatment-map-target", app: app)
    }

    /// #395: a treatment's «Изтрий», the question before it (owner,
    /// 2026-10-26), and the bar's «Отмени» (no «Кошче» since #411: what's
    /// deleted is deleted). The
    /// undo comes inside the window, so no delete is ever built; one that
    /// were would meet the seam's refusal of every write, never a server.
    func testSwipeDeleteAndUndo() {
        let app = XCUIApplication()
        app.launchArguments.append(Self.seamArgument)
        app.launch()
        assertSeamActive(app)
        openJournal(app)
        let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Тестов хербицид'")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 15), "no fixture treatment on Дневник")
        row.swipeLeft()
        let delete = app.buttons["Изтрий"]
        XCTAssertTrue(delete.waitForExistence(timeout: 5), "the swipe offered no «Изтрий»\n\(app.debugDescription)")
        capture("01h-journal-swipe", app: app)
        delete.tap()
        // Asked first (owner, 2026-10-26): nothing goes until the question's
        // own «Изтрий».
        let question = app.alerts["Сигурни ли сте, че искате да изтриете записа?"]
        XCTAssertTrue(question.waitForExistence(timeout: 3), "«Изтрий» asked nothing\n\(app.debugDescription)")
        XCTAssertTrue(row.exists, "the row went before the question was answered")
        capture("01h2-journal-swipe-confirm", app: app)
        question.buttons["Отказ"].tap()
        XCTAssertTrue(row.waitForExistence(timeout: 3), "«Отказ» removed the row")
        XCTAssertFalse(app.buttons["Отмени"].exists, "«Отказ» started the five seconds")
        row.swipeLeft()
        XCTAssertTrue(delete.waitForExistence(timeout: 5), "the second swipe offered no «Изтрий»")
        delete.tap()
        XCTAssertTrue(question.waitForExistence(timeout: 3), "the second «Изтрий» asked nothing")
        question.buttons["Изтрий"].tap()
        let undo = app.buttons["Отмени"]
        XCTAssertTrue(undo.waitForExistence(timeout: 3), "no «Отмени» after «Изтрий»\n\(app.debugDescription)")
        XCTAssertFalse(row.exists, "the row stayed in the list")
        capture("01i-journal-undo", app: app)
        undo.tap()
        XCTAssertTrue(row.waitForExistence(timeout: 5), "«Отмени» did not bring the row back")

        XCTAssertFalse(app.buttons["Кошче"].exists, "«Кошче» was removed (#411)")
    }

    /// «Пчелари (ЕПОРД)» (#780) from the journal: a new notice's «Кога» and
    /// «Какво», «Напред», «Къде» with the crop's parcels, «Продължи», and the
    /// PREVIEW — the page that came up blank on the owner's phone
    /// (2026-12-21). The preview is a read the seam answers; saving it is a
    /// write and is never pressed.
    func testEpordNewNoticeReachesItsPreview() {
        let app = XCUIApplication()
        app.launchArguments.append(Self.seamArgument)
        app.launch()
        assertSeamActive(app)
        openJournal(app)
        let epord = barAction("Пчелари (ЕПОРД)", app: app).firstMatch
        XCTAssertTrue(epord.waitForExistence(timeout: 10), "no «Пчелари (ЕПОРД)» on Дневник")
        epord.tap()
        let new = app.buttons["Ново уведомление"].firstMatch
        XCTAssertTrue(new.waitForExistence(timeout: 10), "no «Ново уведомление» on the ЕПОРД page")
        new.tap()
        let product = app.textFields["Препарат"].firstMatch
        XCTAssertTrue(product.waitForExistence(timeout: 10), "no «Препарат» on the new notice")
        product.tap()
        product.typeText("Синтетичен препарат 100 ЕК")
        let dose = app.textFields["Доза на декар"].firstMatch
        dose.tap()
        dose.typeText("7,5")
        let next = app.buttons["Напред"].firstMatch
        XCTAssertTrue(next.waitForExistence(timeout: 5) && next.isEnabled, "«Напред» dimmed on a filled notice")
        next.tap()
        let all = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Избери всички'")).firstMatch
        // A farm with several crops picks one from «Култура» first; one crop
        // is chosen on arrival.
        if !all.waitForExistence(timeout: 8) {
            let crop = app.buttons["Култура"].firstMatch
            XCTAssertTrue(crop.waitForExistence(timeout: 5), "no «Култура» on «Къде»")
            crop.tap()
            let first = app.buttons.matching(NSPredicate(format: "label != 'Култура'")).element(boundBy: 0)
            let option = app.collectionViews.buttons.firstMatch.exists ? app.collectionViews.buttons.firstMatch : first
            option.tap()
        }
        XCTAssertTrue(all.waitForExistence(timeout: 15), "no parcels on «Къде»\n\(app.debugDescription)")
        all.tap()
        let proceed = app.buttons["Продължи"].firstMatch
        XCTAssertTrue(proceed.waitForExistence(timeout: 5), "no «Продължи» on «Къде»")
        proceed.tap()
        // The preview's own content, not merely a page: the blank page had a
        // back arrow too.
        let block = app.staticTexts["ФБ 00000-11"].firstMatch
        XCTAssertTrue(block.waitForExistence(timeout: 10),
                      "«Продължи» did not reach the notice's preview\n\(app.debugDescription)")
        Thread.sleep(forTimeInterval: 1)
        capture("44-epord-preview", app: app)
    }

    /// «Дневник (Excel)» from the journal's ⋯: how many, and what is missing
    /// from which. The file itself is not fetched.
    func testSprayRecordsSayWhatIsMissing() {
        let app = XCUIApplication()
        app.launchArguments.append(Self.seamArgument)
        app.launch()
        assertSeamActive(app)
        openJournal(app)
        let open = barAction("Дневник (Excel)", app: app).firstMatch
        XCTAssertTrue(open.waitForExistence(timeout: 10), "no «Дневник (Excel)» on Дневник")
        open.tap()
        XCTAssertTrue(app.staticTexts["6 записа"].firstMatch.waitForExistence(timeout: 10), "no count\n\(app.debugDescription)")
        XCTAssertTrue(app.buttons["Изтегли"].firstMatch.isEnabled, "what is missing stops the file")
        capture("45-spray-records", app: app)
    }

    /// A manual entry's «Изтрий» (owner, 2026-11-02: "add a swipe to delete
    /// for manual entries after all"): the same question and five seconds
    /// as a treatment. Nothing is sent: «Отмени» inside the window, and
    /// under the seam a write is refused besides.
    func testManualEntrySwipeDeleteAndUndo() {
        let app = XCUIApplication()
        app.launchArguments.append(Self.seamArgument)
        app.launch()
        assertSeamActive(app)
        openJournal(app)
        let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Поява на житна дървеница'")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 15), "no fixture observation on Дневник\n\(app.debugDescription)")
        row.swipeLeft()
        let delete = app.buttons["Изтрий"]
        XCTAssertTrue(delete.waitForExistence(timeout: 5), "a manual entry offered no «Изтрий»\n\(app.debugDescription)")
        capture("01j-journal-manual-swipe", app: app)
        delete.tap()
        let question = app.alerts["Сигурни ли сте, че искате да изтриете записа?"]
        XCTAssertTrue(question.waitForExistence(timeout: 3), "«Изтрий» asked nothing\n\(app.debugDescription)")
        question.buttons["Изтрий"].tap()
        let undo = app.buttons["Отмени"]
        XCTAssertTrue(undo.waitForExistence(timeout: 3), "no «Отмени» after «Изтрий»\n\(app.debugDescription)")
        XCTAssertFalse(row.exists, "the entry stayed in the list")
        capture("01k-journal-manual-undo", app: app)
        undo.tap()
        XCTAssertTrue(row.waitForExistence(timeout: 5), "«Отмени» did not bring the entry back")
    }

    /// «Документи» (#468, owner 2026-10-30), from the menu: a synthetic
    /// library in every state a row can be in, the upload's choices, a
    /// document's «Изтрий» with its question and «Отмени» (inside the
    /// window, so no delete is built), and the settings at the bottom.
    func testDocuments() {
        let app = XCUIApplication()
        app.launchArguments.append(Self.seamArgument)
        app.launch()
        assertSeamActive(app)
        XCTAssertTrue(openMenu(app), "no «Меню» on the root")
        XCTAssertTrue(tapMenuRow("Документи", in: app), "«Документи» is not in the menu")
        XCTAssertTrue(app.navigationBars["Документи"].waitForExistence(timeout: 15), "the menu opened no «Документи»")
        let live = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Сертификат за семена'")).firstMatch
        XCTAssertTrue(live.waitForExistence(timeout: 15), "no fixture document\n\(app.debugDescription)")
        XCTAssertTrue(app.descendants(matching: .any)
            .matching(NSPredicate(format: "label BEGINSWITH 'Изтрит документ'")).firstMatch.exists,
                      "the deleted document's tombstone is not listed")
        XCTAssertTrue(app.buttons["Сканирай"].exists, "no camera button at the top right")
        Thread.sleep(forTimeInterval: 1)
        capture("21-documents", app: app)

        app.buttons["Качи документ"].tap()
        XCTAssertTrue(app.buttons["От файловете"].waitForExistence(timeout: 5), "the upload offers no choices")
        capture("21b-documents-upload", app: app)
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.15)).tap()

        live.swipeLeft()
        let delete = app.buttons["Изтрий"]
        XCTAssertTrue(delete.waitForExistence(timeout: 5), "the document offered no «Изтрий»")
        delete.tap()
        let question = app.alerts["Сигурни ли сте, че искате да изтриете документа?"]
        XCTAssertTrue(question.waitForExistence(timeout: 3), "«Изтрий» asked nothing")
        question.buttons["Изтрий"].tap()
        let undo = app.buttons["Отмени"]
        XCTAssertTrue(undo.waitForExistence(timeout: 3), "no «Отмени» after «Изтрий»")
        capture("21c-documents-undo", app: app)
        undo.tap()
        XCTAssertTrue(live.waitForExistence(timeout: 5), "«Отмени» did not bring the document back")

        // Down to the settings: a List reports a row past the fold as
        // hittable, so the swipes are not conditional on it.
        for _ in 0..<3 {
            app.swipeUp()
            Thread.sleep(forTimeInterval: 0.5)
        }
        let settings = app.switches.matching(NSPredicate(format: "label BEGINSWITH 'Копие в Google Drive'")).firstMatch
        XCTAssertTrue(settings.waitForExistence(timeout: 5), "no Drive switch under the list\n\(app.debugDescription)")
        Thread.sleep(forTimeInterval: 1)
        capture("21d-documents-settings", app: app)
    }

    /// «Известия» (#471, owner 2026-10-30), from the menu, whose row carries
    /// the unread count: the list, then a task's notification opening the
    /// task. Marking it read is a write, which the seam refuses, so the list
    /// reads again and keeps it unread: no write is ever made.
    func testNotifications() {
        let app = XCUIApplication()
        app.launchArguments.append(Self.seamArgument)
        app.launch()
        assertSeamActive(app)
        XCTAssertTrue(openMenu(app), "no «Меню» on the root")
        // The count rides on the closed group too, so it is not hidden
        // (owner, 2026-11-16: the menu in dropdowns).
        let group = labelled("Връзка", in: app.buttons)
        XCTAssertTrue(group.waitForExistence(timeout: 15), "no «Връзка» group\n\(app.debugDescription)")
        XCTAssertTrue(group.label.contains("("), "the group hides the unread count: \(group.label)")
        group.tap()
        let row = app.buttons["Известия (2)"]
        XCTAssertTrue(row.waitForExistence(timeout: 15), "the menu has no «Известия (2)»\n\(app.debugDescription)")
        capture("22-notifications-menu", app: app)
        row.tap()
        XCTAssertTrue(app.navigationBars["Известия"].waitForExistence(timeout: 15), "the menu opened no «Известия»")
        let task = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Ново, Възложена ви е задача'")).firstMatch
        XCTAssertTrue(task.waitForExistence(timeout: 10), "no unread task notification\n\(app.debugDescription)")
        Thread.sleep(forTimeInterval: 1)
        capture("22b-notifications", app: app)
        task.tap()
        XCTAssertTrue(app.staticTexts["Заявка за анализ на почвата"].waitForExistence(timeout: 15),
                      "the task notification opened no task\n\(app.debugDescription)")

        // A Борса message opens its conversation (#473).
        goBack(app)
        let message = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Ново съобщение в Борса'")).firstMatch
        XCTAssertTrue(message.waitForExistence(timeout: 10), "no Борса notification\n\(app.debugDescription)")
        message.tap()
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'пшеницата още ли е налична'")).firstMatch
            .waitForExistence(timeout: 15), "the Борса notification opened no conversation\n\(app.debugDescription)")
        Thread.sleep(forTimeInterval: 1)
        capture("22c-notification-thread", app: app)
    }

    /// Your own listing from «Моите обяви» (#478, owner 2026-10-31): the
    /// active row opens the listing's screen, which offers «Изпълнена» and
    /// «Оттегли»; «Оттегли» asks first. The question is photographed and
    /// answered «Отказ» — confirming is a write that takes a listing off the
    /// board, and the first real one is the owner's.
    func testMyListingOpensWithItsMoves() {
        let app = XCUIApplication()
        app.launchArguments.append(Self.seamArgument)
        app.launch()
        assertSeamActive(app)
        XCTAssertTrue(app.tabBars.buttons["Борса"].waitForExistence(timeout: 15), "no «Борса» in the tab bar")
        app.tabBars.buttons["Борса"].tap()
        let mine = app.buttons["Моите обяви"]
        XCTAssertTrue(mine.waitForExistence(timeout: 10), "no «Моите обяви» on Борса")
        mine.tap()
        let active = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Активна'")).firstMatch
        XCTAssertTrue(active.waitForExistence(timeout: 15), "no active row in «Моите обяви»\n\(app.debugDescription)")
        active.tap()
        let withdraw = app.buttons["Оттегли"]
        // The interests stand above it (#1002), and a list draws a row only
        // near the screen.
        if !withdraw.waitForExistence(timeout: 5) { app.swipeUp() }
        XCTAssertTrue(withdraw.waitForExistence(timeout: 10), "the listing offers no «Оттегли»\n\(app.debugDescription)")
        XCTAssertTrue(app.buttons["Изпълнена"].exists, "the listing offers no «Изпълнена»")
        // Below the fold, under the tab bar: the facts come first.
        for _ in 0..<4 where !withdraw.isHittable { app.swipeUp() }
        Thread.sleep(forTimeInterval: 1)
        capture("09d-my-listing", app: app)
        withdraw.tap()
        // iOS 26 draws the question as a popover on the button, without
        // «Отказ»: a tap outside it is the way out, and the only one taken.
        let question = app.sheets["Да се оттегли ли обявата?"]
        XCTAssertTrue(question.waitForExistence(timeout: 5), "«Оттегли» asked nothing\n\(app.debugDescription)")
        Thread.sleep(forTimeInterval: 1)
        capture("09e-my-listing-withdraw", app: app)
        let outside = app.otherElements["PopoverDismissRegion"]
        if outside.exists { outside.tap() } else { app.buttons["Отказ"].tap() }
        XCTAssertTrue(question.waitForNonExistence(timeout: 5), "the question did not go away")
        XCTAssertTrue(withdraw.exists, "leaving the question left the listing")

        // The pencil (#478): the form with the listing's stored values,
        // photographed and left with «Отказ» — «Запази» is a write.
        let pencil = app.buttons["Редактирай"]
        XCTAssertTrue(pencil.waitForExistence(timeout: 5), "no pencil on your own listing\n\(app.debugDescription)")
        pencil.tap()
        XCTAssertTrue(app.navigationBars["Редактиране"].waitForExistence(timeout: 10)
                      || app.staticTexts["Редактиране"].waitForExistence(timeout: 2),
                      "the pencil opened no form\n\(app.debugDescription)")
        XCTAssertTrue(app.buttons["Запази"].exists, "the form has no «Запази»")
        Thread.sleep(forTimeInterval: 1)
        capture("09f-my-listing-edit", app: app)
        app.buttons["Отказ"].firstMatch.tap()
        XCTAssertTrue(pencil.waitForExistence(timeout: 5), "«Отказ» did not close the form")
    }

    /// A MECHANISATOR's one screen (#465, owner 2026-10-29): no tab bar, the
    /// farm's map with the person's task count on SYNTH-1, their current
    /// tasks under it (the queue fixture's closed row left out), the
    /// parcels list, and a parcel opened from it onto its risk and tasks.
    /// Then the menu: Риск and Админ, no Карта or Задачи.
    /// A mechanisator is told which machines are GPS-tracked and who sees
    /// them, and finds the machine on their own task (#574). They can't add
    /// or remove one.
    func testMechanisatorSeesTrackingAndTheTaskMachine() {
        let app = XCUIApplication()
        app.launchArguments += [Self.seamArgument, Self.operatorArgument]
        app.launch()
        XCTAssertTrue(app.navigationBars["Моите задачи"].waitForExistence(timeout: 20),
                      "a mechanisator did not open on «Моите задачи»")
        let notice = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label BEGINSWITH %@", "Проследяват се (GPS тракер или телематика на производителя): Синтетичен трактор")).firstMatch
        for _ in 0..<6 where !(notice.exists && notice.isHittable) {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.9))
                .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.55)))
        }
        XCTAssertTrue(notice.waitForExistence(timeout: 10), "no GPS notice for the mechanisator\n\(app.debugDescription)")
        XCTAssertTrue(notice.label.contains("собствениците и администраторите"), "who sees is not said: \(notice.label)")
        XCTAssertTrue(notice.label.contains("Вашият телефон не се проследява"), notice.label)
        capture("41-mechanisator-tracking-notice", app: app)

        // Back up on the LIST: a swipe from the middle could land on the map.
        let task = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Заявка за анализ на почвата")).firstMatch
        for _ in 0..<6 where !(task.exists && task.isHittable) {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.55))
                .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.95)))
        }
        XCTAssertTrue(task.waitForExistence(timeout: 10), "the plain task is not in the queue")
        task.tap()
        let machine = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Синтетичен трактор")).firstMatch
        for _ in 0..<6 where !(machine.exists && machine.isHittable) { app.swipeUp() }
        XCTAssertTrue(machine.waitForExistence(timeout: 10), "the task shows no machine\n\(app.debugDescription)")
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "Движи се"))
            .firstMatch.exists, "where the machine is is not said")
        XCTAssertFalse(app.buttons["Добави машина"].exists, "a mechanisator may not choose the task's machines")
        XCTAssertFalse(app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Махни")).firstMatch.exists,
                       "a mechanisator may not remove the task's machine")
        Thread.sleep(forTimeInterval: 2)
        capture("41a-mechanisator-task-machine", app: app)
    }

    func testMechanisatorHome() {
        let app = XCUIApplication()
        app.launchArguments += [Self.seamArgument, Self.operatorArgument]
        app.launch()
        XCTAssertFalse(app.buttons["Вход с Google"].waitForExistence(timeout: 3), "the seam is off")
        XCTAssertTrue(app.navigationBars["Моите задачи"].waitForExistence(timeout: 20),
                      "a mechanisator did not open on «Моите задачи»\n\(app.debugDescription)")
        XCTAssertFalse(app.tabBars.firstMatch.exists, "a mechanisator has no tab bar")

        let task = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label BEGINSWITH %@", "Пръскане срещу плевели")).firstMatch
        XCTAssertTrue(task.waitForExistence(timeout: 15), "the queue's current task is not listed")
        XCTAssertFalse(app.descendants(matching: .any)
            .matching(NSPredicate(format: "label BEGINSWITH %@", "Почистване на синтетичен канал")).firstMatch.exists,
                       "a closed task is listed as current")
        // On the MAP, not the parcels row with the same words: the row is a
        // button and the number on the map is not.
        let badge = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label BEGINSWITH %@ AND elementType != %d",
                                  "SYNTH-1, 2 задачи", XCUIElement.ElementType.button.rawValue)).firstMatch
        XCTAssertTrue(badge.waitForExistence(timeout: 15),
                      "SYNTH-1 carries no «2 задачи» on the map\n\(app.debugDescription)")
        Thread.sleep(forTimeInterval: 2)
        capture("20-mechanisator-home", app: app)

        // The parcels list, under the tasks: dragged on the list, as a swipe
        // from the middle could land on the map and pan it.
        let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "SYNTH-1, 2 задачи")).firstMatch
        for _ in 0..<4 where !(row.exists && row.isHittable) {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.9))
                .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.6)))
        }
        XCTAssertTrue(row.waitForExistence(timeout: 10), "no «Парцели» row for SYNTH-1")
        capture("20b-mechanisator-parcels", app: app)
        row.tap()
        XCTAssertTrue(app.navigationBars["История"].waitForExistence(timeout: 10), "the parcel row opened no screen")
        let tasksCard = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label BEGINSWITH %@", "Задачи, 2 текущи")).firstMatch
        // «Риск» above it is taller than half a Pro Max screen (#707).
        reveal(tasksCard, in: app)
        XCTAssertTrue(tasksCard.waitForExistence(timeout: 10), "the parcel's screen has no «Задачи»")
        // Under «Задачи», so below the fold too: the List builds no row
        // there until it is scrolled to (#727).
        let commentsCard = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label BEGINSWITH %@", "Коментари, 2 коментара")).firstMatch
        reveal(commentsCard, in: app)
        XCTAssertTrue(commentsCard.waitForExistence(timeout: 10), "the parcel's screen has no «Коментари»")
        Thread.sleep(forTimeInterval: 1)
        capture("20c-mechanisator-parcel", app: app)
        goBack(app)

        XCTAssertTrue(openMenu(app), "no «Меню» on the mechanisator's screen")
        XCTAssertTrue(labelled("Админ", in: app.buttons).waitForExistence(timeout: 5), "«Админ» is not in the menu")
        // The rows sit in dropdowns since 2026-11-16: «Риск», «Карта» and
        // «Документи» are all «Стопанство»'s, so that group is opened before
        // any of them is asked for (#727).
        let farm = labelled("Стопанство", in: app.buttons)
        XCTAssertTrue(farm.waitForExistence(timeout: 5), "no «Стопанство» in the mechanisator's menu")
        farm.tap()
        XCTAssertTrue(labelled("Риск", in: app.buttons).waitForExistence(timeout: 5), "«Риск» is not in the menu")
        XCTAssertFalse(labelled("Карта", in: app.buttons).exists, "«Карта» is in the menu")
        XCTAssertFalse(labelled("Известия", in: app.buttons).exists, "a mechanisator has «Известия» (#471: outside the operator allowlist)")
        XCTAssertFalse(labelled("Документи", in: app.buttons).exists, "a mechanisator has «Документи» (#468: no access)")
        Thread.sleep(forTimeInterval: 1)
        capture("20d-mechanisator-menu", app: app)
    }

    /// «Импорт на граници» on «Карта» (owner, 2026-12-03, #712): the bar's
    /// rightmost button, and the window it opens — the fixture farm's one
    /// block already chosen, then «Нов блок» with its titled name field,
    /// empty and then with a name typed.
    ///
    /// NOTHING IS SENT. No file is picked and «Импортирай» is never tapped:
    /// making a block and uploading a file are writes, and the first real
    /// ones are the owner's. A name typed into the field is not one. The test
    /// checks the button is not even available with no file, and leaves
    /// through «Отказ». Under the seam either write would be a 501
    /// regardless, which this suite does not rely on (see the header).
    func testImportWindowFromTheMap() {
        let app = XCUIApplication()
        app.launchArguments.append(Self.seamArgument)
        app.launch()
        assertSeamActive(app)

        // On the default bar; from the menu for a bar arranged without it.
        let tab = labelled("Карта", in: app.tabBars.buttons)
        if tab.waitForExistence(timeout: 5) {
            tab.tap()
        } else {
            XCTAssertTrue(openMenu(app), "no «Меню»")
            XCTAssertTrue(tapMenuRow("Карта", in: app), "«Карта» is neither on the bar nor in the menu")
        }
        showBlocks(app)
        XCTAssertTrue(app.cells.firstMatch.waitForExistence(timeout: 20),
                      "«Карта» showed no block — locations-list.json did not load")
        // In ⋯ with the farm's files (#846).
        let importing = barAction("Импорт на граници", app: app)
        XCTAssertTrue(importing.waitForExistence(timeout: 5), "no «Импорт на граници» on «Карта»")
        Thread.sleep(forTimeInterval: 1)
        capture("import-1-map-button", app: app)

        importing.tap()
        let window = app.navigationBars["Импорт на граници"]
        XCTAssertTrue(window.waitForExistence(timeout: 10), "the button opened no import window")
        let block = app.buttons["Блок"]
        XCTAssertTrue(block.waitForExistence(timeout: 5), "the window asks for no block\n\(app.debugDescription)")
        XCTAssertEqual(block.value as? String, "Synthetic Land", "the farm's only block is not chosen")
        let send = window.buttons["Импортирай"]
        XCTAssertTrue(send.exists, "positive control: «Импортирай» is in the window's bar")
        XCTAssertFalse(send.isEnabled, "«Импортирай» is available with no file chosen")
        Thread.sleep(forTimeInterval: 1)
        capture("import-2-window", app: app)

        // «Нов блок»: the name field under a title of its own, empty until a
        // file names it, its prompt whole at every text size (#164). Below
        // the fold at AX5, so revealed first.
        block.tap()
        let newBlock = app.buttons["Нов блок"]
        XCTAssertTrue(newBlock.waitForExistence(timeout: 5), "«Нов блок» is not among the choices")
        newBlock.tap()
        XCTAssertEqual(block.value as? String, "Нов блок")
        let name = app.textFields["Име на блока"]
        if reveal(name, in: app, what: "«Нов блок»'s name field «Име на блока»") {
            XCTAssertTrue(app.staticTexts["Име на блока"].exists, "the name field has no title of its own")
            XCTAssertFalse(send.isEnabled, "«Импортирай» is available with no file and no name")
            Thread.sleep(forTimeInterval: 1)
            capture("import-3-new-block", app: app)

            // A name, typed and never sent. One line: Return closes the
            // keyboard and leaves no line break behind.
            name.tap()
            name.typeText("Синтетичен север\n")
            XCTAssertEqual(name.value as? String, "Синтетичен север", "Return left a line break in the name")
            XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 3), "Return did not close the keyboard")
            XCTAssertFalse(send.isEnabled, "«Импортирай» is available with no file")
            Thread.sleep(forTimeInterval: 1)
            capture("import-3b-new-block-named", app: app)
        }

        window.buttons["Отказ"].tap()
        XCTAssertTrue(window.waitForNonExistence(timeout: 10), "«Отказ» did not close the window")
        XCTAssertTrue(app.navigationBars.buttons["Още"].exists, "the window did not go back to «Карта»")
    }

    /// «Тема» in Админ, light then dark then back (owner, 2026-10-29), and the
    /// section titles in gold, «Разходи» on Калкулатор with the cost names
    /// under it in the row's own colour. Ends on «Автоматично», as the
    /// choice is remembered across launches and the next run should start
    /// where this one did.
    func testThemeAndGoldSectionTitles() {
        let app = XCUIApplication()
        app.launchArguments.append(Self.seamArgument)
        app.launch()
        assertSeamActive(app)
        XCTAssertTrue(openMenu(app), "no «Меню» button on the root for Админ")
        XCTAssertTrue(tapMenuRow("Админ", in: app), "«Админ» is not in the menu")
        let dark = app.buttons["Тъмна"]
        XCTAssertTrue(dark.waitForExistence(timeout: 15), "Админ has no «Тема»\n\(app.debugDescription)")
        XCTAssertTrue(app.buttons["Светла"].exists && app.buttons["Автоматично"].exists)
        app.buttons["Светла"].tap()
        Thread.sleep(forTimeInterval: 1)
        capture("10c-admin-theme-light", app: app)
        dark.tap()
        Thread.sleep(forTimeInterval: 1)
        capture("10d-admin-theme-dark", app: app)
        app.buttons["Автоматично"].tap()
        Thread.sleep(forTimeInterval: 1)
        // Out of Админ by its own «Затвори»: a swipe-down dismissal is still
        // animating when the tab is tapped, and that tap is dropped.
        tapSheetClose(app)
        let tab = labelled("Калкулатор", in: app.tabBars.buttons)
        XCTAssertTrue(tab.waitForExistence(timeout: 10), "no «Калкулатор» tab")
        Thread.sleep(forTimeInterval: 1)
        tab.tap()
        let fertiliser = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label BEGINSWITH %@", "Торове")).firstMatch
        var swipes = 0
        while !fertiliser.exists, swipes < 8 { app.swipeUp(); Thread.sleep(forTimeInterval: 0.5); swipes += 1 }
        XCTAssertTrue(fertiliser.exists, "the calculator lists no costs\n\(app.debugDescription)")
        Thread.sleep(forTimeInterval: 1)
        capture("09f-calculator-section-titles-gold", app: app)
    }

    /// «Дом» and «Задачи» (owner, 2026-12-03, #714): the app opens on
    /// «Дом», first on the bar; «Задачи» is in the menu, not on the bar;
    /// and «Долна лента» shows «Дом» fixed first and offers no «Задачи».
    /// The editor is opened, photographed and left by «Отказ» — «Запази» is
    /// a PUT, and the first real one is the owner's.
    func testStartIsPinnedAndTasksIsInTheMenu() {
        let app = XCUIApplication()
        app.launchArguments.append(Self.seamArgument)
        // The notifications card as a new phone has it: in the argument
        // domain, so a ✕ tapped on this simulator before cannot hide it from
        // this run, and nothing is written to the app's defaults.
        app.launchArguments += ["-push.cardClosed", "NO"]
        app.launch()
        assertSeamActive(app)
        assertOpensOnStart(app)
        XCTAssertTrue(app.navigationBars["Дом"].waitForExistence(timeout: 15),
                      "the first screen is not «Дом»\n\(app.debugDescription)")
        // The card at the top of «Дом» (#714) — shown while this
        // simulator has never answered iOS's question for the app.
        let hide = app.buttons["Скрий поканата"]
        XCTAssertTrue(hide.waitForExistence(timeout: 10),
                      "no notifications card on «Дом» — or this simulator answered iOS's question\n\(app.debugDescription)")
        capture("07b-start-at-launch", app: app)

        // «Задачи» from the menu, under «Стопанство», and back. The card is
        // there too, and only the sheet's way out answers to «Затвори».
        openTasksFromMenu(app)
        XCTAssertTrue(hide.waitForExistence(timeout: 10), "no notifications card on «Задачи»")
        let closes = app.buttons.matching(NSPredicate(format: "label == %@", "Затвори"))
        XCTAssertEqual(closes.count, 1, "two buttons answer to «Затвори» on «Задачи»\n\(app.debugDescription)")
        dismissSheet(app, named: "Задачи")
        XCTAssertTrue(app.navigationBars["Задачи"].waitForNonExistence(timeout: 10), "«Задачи» did not close")

        XCTAssertTrue(openMenu(app), "no «Меню» button for Админ")
        XCTAssertTrue(tapMenuRow("Админ", in: app), "«Админ» is not in the menu")
        // Well above the foot of the screen, not merely on it: at its very
        // edge the row counts as hittable and the tap goes to the system's
        // bottom edge instead (measured on an iPhone 17 Pro Max).
        let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Долна лента")).firstMatch
        let window = app.windows.firstMatch.frame
        for _ in 0..<8 where !(row.exists && row.frame.maxY < window.maxY * 0.8) {
            app.swipeUp()
            Thread.sleep(forTimeInterval: 0.5)
        }
        XCTAssertTrue(row.waitForExistence(timeout: 10), "Админ has no «Долна лента»\n\(app.debugDescription)")
        // Still: a tap while the list coasts only stops it.
        Thread.sleep(forTimeInterval: 1)
        row.tap()
        XCTAssertTrue(app.navigationBars["Раздели"].waitForExistence(timeout: 10), "«Долна лента» opened no editor")

        // By the words the row adds: the tab bar under the sheets has a
        // «Дом» of its own.
        let pinned = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS %@", "Винаги първо")).firstMatch
        XCTAssertTrue(pinned.waitForExistence(timeout: 5), "no fixed row\n\(app.debugDescription)")
        XCTAssertTrue(pinned.label.hasPrefix("Дом"), "the fixed row is not «Дом»: \(pinned.label)")
        XCTAssertFalse(app.buttons["Премахни Дом от долната лента"].exists, "«Дом» can be removed")
        XCTAssertTrue(app.buttons["Премахни Дневник от долната лента"].exists,
                      "positive control: a chosen tab can be removed")
        Thread.sleep(forTimeInterval: 1)
        capture("10e-admin-bottom-bar", app: app)

        // «Задачи» is offered nowhere: looked for at the top and again at the
        // foot of «В менюто», whose last row is the positive control that the
        // list was read to its end.
        let tasksOffered = app.buttons["Добави Задачи в долната лента"]
        XCTAssertFalse(tasksOffered.exists, "«Задачи» is offered for the bar")
        let lastOffered = app.buttons["Добави Промоции в долната лента"]
        for _ in 0..<6 where !(lastOffered.exists && lastOffered.isHittable) { app.swipeUp() }
        XCTAssertTrue(lastOffered.exists, "positive control: «В менюто» was read to its last row")
        XCTAssertFalse(tasksOffered.exists, "«Задачи» is offered for the bar")
        XCTAssertFalse(app.buttons["Добави Дом в долната лента"].exists, "«Дом» is offered twice")
        capture("10f-admin-bottom-bar-menu", app: app)

        // NOT «Запази».
        app.navigationBars["Раздели"].buttons["Отказ"].tap()
        // Gone, not merely covered: Админ's row is still in the tree under
        // the editor, so finding it proves nothing.
        XCTAssertTrue(app.navigationBars["Раздели"].waitForNonExistence(timeout: 10),
                      "«Отказ» did not close «Долна лента»")
        XCTAssertTrue(row.waitForExistence(timeout: 10), "«Отказ» closed Админ as well")
    }

    /// A notification tapped while Админ is up (#714, the reviewer's case):
    /// Админ closes, and «Задачи» opens with the task on top. Before, the
    /// task was set under Админ, out of sight, and «Задачи» could appear only
    /// once the person had closed Админ themselves. The link comes in as the
    /// app comes back from Home (`UITestSeam.linkOnReturnPrefix`), which is
    /// when a person taps a banner too.
    func testANotificationOverAdminOpensTheTask() {
        let app = XCUIApplication()
        app.launchArguments += [Self.seamArgument, Self.linkOnReturnPrefix + Self.fixtureTaskLink]
        app.launch()
        assertSeamActive(app)
        XCTAssertTrue(openMenu(app), "no «Меню» button for Админ")
        XCTAssertTrue(tapMenuRow("Админ", in: app), "«Админ» is not in the menu")
        XCTAssertTrue(app.navigationBars["Админ"].waitForExistence(timeout: 10), "Админ did not open")

        tapTheNotification(app)
        XCTAssertTrue(app.navigationBars["Админ"].waitForNonExistence(timeout: 10),
                      "Админ stayed over the notification's task\n\(app.debugDescription)")
        // The task's own screen, «Задача» (it has no key) — not the list,
        // which names the same task in a row.
        XCTAssertTrue(app.navigationBars["Задача"].waitForExistence(timeout: 20),
                      "the task did not open\n\(app.debugDescription)")
        Thread.sleep(forTimeInterval: 1)
        capture("08g-task-from-a-notification-over-admin", app: app)
        // On «Задачи», as the menu opens it: back from the task is the list.
        goBack(app)
        XCTAssertTrue(app.navigationBars["Задачи"].waitForExistence(timeout: 10),
                      "the task was not on «Задачи»\n\(app.debugDescription)")
    }

    /// A notification tapped while a form is up — «Нова задача» over
    /// «Задачи», with a title typed (#714): the form is NOT closed for it,
    /// which would lose what was typed (the owner has not ruled otherwise).
    /// The task waits, and opens on «Задачи» as soon as the form is left.
    /// Nothing is saved: the form is left by «Отказ».
    ///
    /// «Задачи» is opened the ROUTER's way — by the first notification, on
    /// the first return — and not from the menu. A form inside a sheet the
    /// menu opened loses what was typed in it across Home with no
    /// notification at all (measured here, 2026-12-03; #722), which would
    /// make the typed-text check below fail for a reason that is not the
    /// router's.
    func testANotificationWaitsForAForm() {
        let app = XCUIApplication()
        app.launchArguments += [Self.seamArgument, Self.linkOnReturnPrefix + Self.fixtureTaskLink]
        app.launch()
        assertSeamActive(app)
        tapTheNotification(app)
        XCTAssertTrue(app.navigationBars["Задача"].waitForExistence(timeout: 20),
                      "the first notification opened no task\n\(app.debugDescription)")
        goBack(app)
        XCTAssertTrue(app.navigationBars["Задачи"].waitForExistence(timeout: 10),
                      "the task was not on «Задачи»\n\(app.debugDescription)")
        let plus = app.buttons["Нова задача"]
        XCTAssertTrue(plus.waitForExistence(timeout: 15), "no + on Задачи")
        plus.tap()
        chooseBlankTask(app)
        let form = app.navigationBars["Нова задача"]
        XCTAssertTrue(form.waitForExistence(timeout: 10), "«Нова задача» did not open")
        let title = app.textFields.firstMatch
        XCTAssertTrue(title.waitForExistence(timeout: 10), "no «Заглавие»\n\(app.debugDescription)")
        title.tap()
        title.typeText("Синтетична задача")

        tapTheNotification(app)
        // Long enough for several of the router's looks again.
        Thread.sleep(forTimeInterval: 3)
        XCTAssertTrue(form.exists, "the form was closed for the notification")
        XCTAssertEqual(app.textFields.firstMatch.value as? String, "Синтетична задача", "what was typed is gone")
        XCTAssertFalse(app.navigationBars["Задача"].exists, "the task opened under the form")
        capture("08h-notification-waits-for-a-form", app: app)

        form.buttons["Отказ"].tap()
        XCTAssertTrue(app.navigationBars["Задача"].waitForExistence(timeout: 20),
                      "the task did not open once the form was left\n\(app.debugDescription)")
        goBack(app)
        XCTAssertTrue(app.navigationBars["Задачи"].waitForExistence(timeout: 10),
                      "the task was not on «Задачи»\n\(app.debugDescription)")
    }

    /// Home and back: the seam hands the app its link as it returns
    /// (`UITestSeam.cameBack`), as a tapped banner would.
    private func tapTheNotification(_ app: XCUIApplication) {
        XCUIDevice.shared.press(.home)
        Thread.sleep(forTimeInterval: 2)
        app.activate()
    }

    /// #454: a task's «Изтрий», the question, and the bar's «Отмени»
    /// (owner, 2026-10-26). The undo comes inside the window, so no delete is
    /// ever built; one that were would meet the seam's refusal of every write.
    func testTaskSwipeDeleteAndUndo() {
        let app = XCUIApplication()
        app.launchArguments.append(Self.seamArgument)
        app.launch()
        assertSeamActive(app)
        // From the menu: «Задачи» is never on the phone's bar (#714).
        openTasksFromMenu(app)
        let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Смяна на масло'")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 15), "no fixture task on Задачи\n\(app.debugDescription)")
        row.swipeLeft()
        let delete = app.buttons["Изтрий"]
        XCTAssertTrue(delete.waitForExistence(timeout: 5), "the swipe offered no «Изтрий»\n\(app.debugDescription)")
        capture("08e-task-swipe", app: app)
        delete.tap()
        let question = app.alerts["Сигурни ли сте, че искате да изтриете задачата?"]
        XCTAssertTrue(question.waitForExistence(timeout: 3), "«Изтрий» asked nothing\n\(app.debugDescription)")
        XCTAssertTrue(row.exists, "the task went before the question was answered")
        capture("08f-task-swipe-confirm", app: app)
        question.buttons["Изтрий"].tap()
        let undo = app.buttons["Отмени"]
        XCTAssertTrue(undo.waitForExistence(timeout: 3), "no «Отмени» after «Изтрий»\n\(app.debugDescription)")
        XCTAssertFalse(row.exists, "the task stayed in the list")
        capture("08g-task-undo", app: app)
        undo.tap()
        XCTAssertTrue(row.waitForExistence(timeout: 5), "«Отмени» did not bring the task back")
    }

    /// An expense swiped away in Калкулатор (#481, owner 2026-10-31):
    /// «Изтрий», the question, the row gone with «Отмени», and «Отмени»
    /// bringing it back inside the five seconds — so nothing is ever sent.
    func testCostSwipeDeleteAndUndo() {
        let app = XCUIApplication()
        app.launchArguments.append(Self.seamArgument)
        app.launch()
        assertSeamActive(app)
        let tab = labelled("Калкулатор", in: app.tabBars.buttons)
        XCTAssertTrue(tab.waitForExistence(timeout: 10), "no «Калкулатор» tab")
        tab.tap()
        // Folded twice since #500: «Общо» opens to the types, «Торове» to
        // its expenses.
        let total = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label BEGINSWITH 'Общо, 5 записа'")).firstMatch
        for _ in 0..<8 where !(total.exists && total.isHittable) { app.swipeUp() }
        XCTAssertTrue(total.waitForExistence(timeout: 15), "no «Общо» row\n\(app.debugDescription)")
        total.tap()
        let type = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label BEGINSWITH 'Торове, 2 записа'")).firstMatch
        for _ in 0..<8 where !(type.exists && type.isHittable) { app.swipeUp() }
        XCTAssertTrue(type.waitForExistence(timeout: 15), "no «Торове» type row\n\(app.debugDescription)")
        type.tap()
        // By its amount: «Торове, 1 запис» is the type row once one is gone.
        let row = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label BEGINSWITH 'Торове, 1779'")).firstMatch
        for _ in 0..<8 where !(row.exists && row.isHittable) { app.swipeUp() }
        XCTAssertTrue(row.waitForExistence(timeout: 15), "no fixture expense in «Разходи»\n\(app.debugDescription)")
        // The unfold animates, and a swipe that lands during it is lost:
        // one more try before calling it a failure.
        Thread.sleep(forTimeInterval: 1)
        row.swipeLeft()
        let delete = app.buttons["Изтрий"]
        if !delete.waitForExistence(timeout: 3) { row.swipeLeft() }
        XCTAssertTrue(delete.waitForExistence(timeout: 5), "the swipe offered no «Изтрий»\n\(app.debugDescription)")
        capture("21a-cost-swipe", app: app)
        delete.tap()
        let question = app.alerts["Сигурни ли сте, че искате да изтриете разхода?"]
        XCTAssertTrue(question.waitForExistence(timeout: 3), "«Изтрий» asked nothing\n\(app.debugDescription)")
        capture("21b-cost-swipe-confirm", app: app)
        question.buttons["Изтрий"].tap()
        let undo = app.buttons["Отмени"]
        XCTAssertTrue(undo.waitForExistence(timeout: 3), "no «Отмени» after «Изтрий»\n\(app.debugDescription)")
        XCTAssertFalse(row.exists, "the expense stayed in the list")
        capture("21c-cost-undo", app: app)
        undo.tap()
        XCTAssertTrue(row.waitForExistence(timeout: 5), "«Отмени» did not bring the expense back")
    }

    /// «Разходи» by type (#500): folded, one type opened to its rows (its own
    /// month graph removed at the owner's word, 2026-11-01), the chips
    /// narrowing to one type, and the two graphs of the whole.
    func testCalculatorExpensesByType() {
        let app = XCUIApplication()
        app.launchArguments.append(Self.seamArgument)
        app.launch()
        assertSeamActive(app)
        let tab = labelled("Калкулатор", in: app.tabBars.buttons)
        XCTAssertTrue(tab.waitForExistence(timeout: 10), "no «Калкулатор» tab")
        tab.tap()
        let total = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Общо, 5 записа'")).firstMatch
        for _ in 0..<8 where !(total.exists && total.isHittable) { app.swipeUp() }
        XCTAssertTrue(total.waitForExistence(timeout: 15), "no «Общо» row\n\(app.debugDescription)")
        Thread.sleep(forTimeInterval: 1)
        capture("09e-expenses-folded", app: app)
        // «Общо» folds the types (owner, 2026-11-01): open it.
        total.tap()
        Thread.sleep(forTimeInterval: 1)
        capture("09e2-expenses-types", app: app)

        let type = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label BEGINSWITH 'Торове, 2 записа'")).firstMatch
        XCTAssertTrue(type.waitForExistence(timeout: 5), "no «Торове» type row\n\(app.debugDescription)")
        type.tap()
        Thread.sleep(forTimeInterval: 1)
        capture("09f-expenses-one-type-open", app: app)
        type.tap()

        // The type dropdown (owner, 2026-11-01): it stays open while types
        // are ticked, so it is photographed open, then closed by a tap above.
        let types = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Видове разходи:'")).firstMatch
        XCTAssertTrue(types.waitForExistence(timeout: 5), "no type dropdown\n\(app.debugDescription)")
        types.tap()
        let pesticide = app.buttons["Препарати"].firstMatch
        XCTAssertTrue(pesticide.waitForExistence(timeout: 5), "no «Препарати» in the dropdown\n\(app.debugDescription)")
        pesticide.tap()
        Thread.sleep(forTimeInterval: 1)
        capture("09g-expenses-type-menu", app: app)
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.08)).tap()
        let filtered = app.buttons["Видове разходи: Препарати"]
        XCTAssertTrue(filtered.waitForExistence(timeout: 5), "the dropdown does not say «Препарати»\n\(app.debugDescription)")
        Thread.sleep(forTimeInterval: 1)
        capture("09g-expenses-filtered", app: app)
        filtered.tap()
        let all = app.buttons["Всички видове"].firstMatch
        XCTAssertTrue(all.waitForExistence(timeout: 5), "no «Всички видове»")
        all.tap()
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.08)).tap()

        let chart = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label BEGINSWITH 'Разходи по месеци'")).firstMatch
        for _ in 0..<8 where !(chart.exists && chart.isHittable) { app.swipeUp() }
        XCTAssertTrue(chart.waitForExistence(timeout: 5), "no month graph\n\(app.debugDescription)")
        Thread.sleep(forTimeInterval: 1)
        capture("09h-expenses-graphs", app: app)

        // The month graph's dropdown (owner, 2026-11-01): one month, by type.
        let picker = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Месец:'")).firstMatch
        XCTAssertTrue(picker.waitForExistence(timeout: 5), "no month dropdown\n\(app.debugDescription)")
        picker.tap()
        let october = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Октомври'")).firstMatch
        XCTAssertTrue(october.waitForExistence(timeout: 5), "no «Октомври» in the dropdown\n\(app.debugDescription)")
        october.tap()
        let oneMonth = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label BEGINSWITH 'Разходи за октомври'")).firstMatch
        XCTAssertTrue(oneMonth.waitForExistence(timeout: 5), "the graph did not show one month\n\(app.debugDescription)")
        Thread.sleep(forTimeInterval: 1)
        capture("09i-expenses-one-month", app: app)
    }

    /// The assistant (#483): its button lower right, above Калкулатор's
    /// «Нов разход» and above the bar, and on Задачи — a menu sheet since
    /// #714 — and its sheet over the screen. A question asked under the seam never leaves the device: the
    /// fixture protocol has no stream to answer with, so the turn ends in its
    /// Bulgarian refusal, which is photographed too.
    func testAssistantLook() {
        let app = XCUIApplication()
        app.launchArguments += [Self.seamArgument, "AGRENT_UITEST_ASSISTANT"]
        app.launch()
        assertSeamActive(app)
        let button = app.buttons["Агрент"]
        XCTAssertTrue(button.waitForExistence(timeout: 30), "no assistant button\n\(app.debugDescription)")
        button.tap()
        let field = app.textFields["Въпрос"].exists ? app.textFields["Въпрос"] : app.textViews["Въпрос"]
        XCTAssertTrue(field.waitForExistence(timeout: 10), "no question field\n\(app.debugDescription)")
        Thread.sleep(forTimeInterval: 1)
        capture("60a-assistant-empty", app: app)
        field.tap()
        Thread.sleep(forTimeInterval: 1)
        capture("60b-assistant-keyboard", app: app)
        field.typeText("Какво може да правиш?")
        capture("60c-assistant-typed", app: app)
        app.buttons["Попитай"].tap()
        Thread.sleep(forTimeInterval: 3)
        XCTAssertFalse(app.keyboards.firstMatch.exists, "the keyboard stays over the answer")
        capture("60d-assistant-answer", app: app)
        app.swipeUp(velocity: .slow)
        Thread.sleep(forTimeInterval: 2)
        capture("60e-assistant-scrolled", app: app)
        app.swipeDown(velocity: .slow)
        Thread.sleep(forTimeInterval: 2)
        capture("60f-assistant-back", app: app)
        XCUIDevice.shared.press(.home)
        Thread.sleep(forTimeInterval: 2)
        app.activate()
        Thread.sleep(forTimeInterval: 2)
        capture("60g-assistant-returned", app: app)
        let bar = app.buttons["Попитай"].frame
        XCTAssertGreaterThan(bar.minY, app.frame.height * 0.75, "the prompt bar is not at the bottom: \(bar)")
    }

    func testAssistantButtonAndSheet() {
        let app = XCUIApplication()
        app.launchArguments += [Self.seamArgument, "AGRENT_UITEST_ASSISTANT"]
        app.launch()
        assertSeamActive(app)
        let calculator = labelled("Калкулатор", in: app.tabBars.buttons)
        XCTAssertTrue(calculator.waitForExistence(timeout: 10), "no «Калкулатор» tab")
        calculator.tap()
        let button = app.buttons["Агрент"]
        XCTAssertTrue(button.waitForExistence(timeout: 15), "no assistant button\n\(app.debugDescription)")
        let newCost = app.buttons["Нов разход"]
        XCTAssertTrue(newCost.waitForExistence(timeout: 10), "no «Нов разход»")
        // «Нов разход» is in the bar at the top since 2026-11-06; the
        // assistant keeps the bottom right, clear of the tab bar.
        XCTAssertFalse(button.frame.intersects(newCost.frame), "the button sits on «Нов разход»")
        XCTAssertLessThanOrEqual(button.frame.maxY, app.tabBars.firstMatch.frame.minY, "the button sits on the tab bar")
        Thread.sleep(forTimeInterval: 1)
        capture("23a-assistant-button", app: app)

        // From the menu (#714). The sheet's stack has a button of its own;
        // Калкулатор's is under the sheet, and out of reach.
        openTasksFromMenu(app)
        let reachable = app.buttons.matching(NSPredicate(format: "label == %@", "Агрент"))
        _ = reachable.firstMatch.waitForExistence(timeout: 10)
        guard let onTasks = reachable.allElementsBoundByIndex.first(where: \.isHittable) else {
            return XCTFail("no assistant button on Задачи\n\(app.debugDescription)")
        }
        Thread.sleep(forTimeInterval: 1)
        capture("23b-assistant-button-tasks", app: app)

        onTasks.tap()
        let field = app.textFields["Въпрос"]
        XCTAssertTrue(field.waitForExistence(timeout: 10), "the sheet has no question field\n\(app.debugDescription)")
        Thread.sleep(forTimeInterval: 1)
        capture("23c-assistant-sheet", app: app)
        field.tap()
        field.typeText("Колко задачи имам тази седмица?")
        app.buttons["Попитай"].tap()
        Thread.sleep(forTimeInterval: 2)
        capture("23d-assistant-turn", app: app)
    }

    /// «Склад» (#905) from the menu: the products, one with its lots, the
    /// count's difference, a price, and «Нова доставка» empty and filled.
    /// Nothing is saved: without `deliveryArgument` the seam refuses the
    /// write, and a refused count and price show what a lost answer does.
    func testWarehouse() {
        let app = XCUIApplication()
        app.launchArguments.append(Self.seamArgument)
        app.launch()
        assertSeamActive(app)
        XCTAssertTrue(openMenu(app), "no «Меню» on the root")
        XCTAssertTrue(tapMenuRow("Склад", in: app), "«Склад» is not in the menu")
        let nitrate = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Амониева селитра'")).firstMatch
        XCTAssertTrue(nitrate.waitForExistence(timeout: 15), "no fixture product\n\(app.debugDescription)")
        Thread.sleep(forTimeInterval: 1)
        capture("50a-warehouse", app: app)
        app.swipeUp()
        Thread.sleep(forTimeInterval: 1)
        capture("50a2-warehouse-end", app: app)
        app.swipeDown()
        app.swipeDown()

        XCTAssertTrue(reveal(nitrate, in: app, what: "the fixture product"), "the product went out of reach")
        nitrate.tap()
        XCTAssertTrue(app.navigationBars["Продукт"].waitForExistence(timeout: 10), "the product did not open")
        Thread.sleep(forTimeInterval: 1)
        capture("50b-warehouse-product", app: app)
        let count = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Преброй, партида'")).firstMatch
        XCTAssertTrue(reveal(count, in: app, what: "«Преброй»"), "a lot offers no count")
        Thread.sleep(forTimeInterval: 1)
        capture("50b2-warehouse-lot", app: app)
        count.tap()
        let counted = app.textFields.matching(NSPredicate(format: "label BEGINSWITH 'Има'")).firstMatch
        XCTAssertTrue(reveal(counted, in: app, what: "the counted figure"), "no field for what was counted")
        counted.tap()
        counted.typeText("880")
        let difference = app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'по-малко, отколкото'")).firstMatch
        XCTAssertTrue(difference.waitForExistence(timeout: 5), "the difference is not said\n\(app.debugDescription)")
        // Said, and at the largest sizes scrolled to, once the typing stops.
        Thread.sleep(forTimeInterval: 2)
        capture("50c-warehouse-count", app: app)
        app.buttons["Запиши"].tap()
        // Refused as a server error, which may have come after the write:
        // three attempts, then nobody knows.
        XCTAssertTrue(app.buttons["Опитай пак"].waitForExistence(timeout: 20), "a lost count cannot be retried")
        Thread.sleep(forTimeInterval: 1)
        capture("50c2-warehouse-count-unknown", app: app)
        app.buttons["Отказ"].tap()

        let price = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Въведи цена, партида'")).firstMatch
        XCTAssertTrue(reveal(price, in: app, what: "«Въведи цена»"), "a lot without a price offers none")
        price.tap()
        let amount = app.textFields.matching(NSPredicate(format: "label BEGINSWITH 'Цена за 1'")).firstMatch
        XCTAssertTrue(amount.waitForExistence(timeout: 5), "no price field")
        Thread.sleep(forTimeInterval: 1)
        capture("50d-warehouse-price", app: app)
        if reveal(amount, in: app, what: "the price field") {
            amount.tap()
            amount.typeText("0,85")
            app.buttons["Запиши"].tap()
            XCTAssertTrue(app.buttons["Опитай пак"].waitForExistence(timeout: 20), "a lost price cannot be retried")
            Thread.sleep(forTimeInterval: 1)
            capture("50d2-warehouse-price-unknown", app: app)
        }
        app.buttons["Отказ"].tap()

        revealCornerButtons(app)
        goBack(app, to: "Склад")
        let add = app.buttons["Нова доставка"].firstMatch
        XCTAssertTrue(add.waitForExistence(timeout: 10), "no «Нова доставка» at the top right")
        add.tap()
        XCTAssertTrue(app.textFields["Име"].waitForExistence(timeout: 10)
                      || app.textViews["Име"].waitForExistence(timeout: 2), "no product search\n\(app.debugDescription)")
        XCTAssertFalse(app.buttons["Запиши"].isEnabled, "an empty delivery can be saved")
        Thread.sleep(forTimeInterval: 1)
        capture("50e-delivery-empty", app: app)
        XCTAssertFalse(app.staticTexts["Количество"].exists, "fields for no product yet")
        // «Белите» is a row of «Склад» under the sheet as well.
        let own = app.buttons.matching(NSPredicate(
            format: "label BEGINSWITH 'Белите' AND label CONTAINS 'води се'")).firstMatch
        if reveal(own, in: app, what: "the product «Белите»") {
            own.tap()
            Thread.sleep(forTimeInterval: 1)
            capture("50e2-delivery-chosen", app: app)
            app.swipeUp()
            let expiry = app.switches["Срок на годност"].firstMatch
            if reveal(expiry, in: app, what: "«Срок на годност»") {
                // The switch inside the row: a tap on the row does nothing.
                expiry.switches.firstMatch.tap()
                Thread.sleep(forTimeInterval: 1)
                XCTAssertEqual(expiry.value as? String, "1", "the expiry was not switched on")
                app.swipeUp()
                Thread.sleep(forTimeInterval: 1)
                capture("50e3-delivery-expiry", app: app)
            }
        }
    }

    /// «Преброяване» (#906), from the notice over the shelves. Never saved:
    /// the seam refuses the write.
    func testFirstCount() {
        let app = XCUIApplication()
        app.launchArguments.append(Self.seamArgument)
        app.launch()
        assertSeamActive(app)
        XCTAssertTrue(openMenu(app), "no «Меню» on the root")
        XCTAssertTrue(tapMenuRow("Склад", in: app), "«Склад» is not in the menu")
        let notice = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Дневникът още не приспада'")).firstMatch
        XCTAssertTrue(notice.waitForExistence(timeout: 15), "the notice is missing\n\(app.debugDescription)")
        Thread.sleep(forTimeInterval: 1)
        capture("50g-count-notice", app: app)
        notice.tap()
        XCTAssertTrue(app.navigationBars["Преброяване"].waitForExistence(timeout: 10), "the count did not open")
        XCTAssertFalse(app.buttons["Запиши"].isEnabled, "nothing is counted, and it can be saved")
        Thread.sleep(forTimeInterval: 1)
        capture("50h-count", app: app)
        let bare = app.textFields.matching(NSPredicate(format: "label BEGINSWITH 'Препарат без партида'")).firstMatch
        XCTAssertTrue(reveal(bare, in: app, what: "the product without a lot"), app.debugDescription)
        bare.tap()
        bare.typeText("2,5")
        let price = app.textFields.matching(NSPredicate(format: "label CONTAINS 'цена за 1'")).firstMatch
        XCTAssertTrue(price.waitForExistence(timeout: 5), "a first lot asks no price")
        XCTAssertTrue(app.buttons["Запиши"].isEnabled, "one counted product cannot be saved")
        Thread.sleep(forTimeInterval: 1)
        capture("50i-count-typed", app: app)
        app.buttons["Отказ"].firstMatch.tap()
    }

    /// «Склад» before the first delivery (#905).
    func testWarehouseEmpty() {
        let app = XCUIApplication()
        app.launchArguments += [Self.seamArgument, Self.emptyStockArgument]
        app.launch()
        assertSeamActive(app)
        XCTAssertTrue(openMenu(app), "no «Меню» on the root")
        XCTAssertTrue(tapMenuRow("Склад", in: app), "«Склад» is not in the menu")
        XCTAssertTrue(app.staticTexts["Складът е празен"].waitForExistence(timeout: 15), app.debugDescription)
        Thread.sleep(forTimeInterval: 1)
        capture("50f-warehouse-empty", app: app)
    }

    /// The farmer's own request, end to end (#905): the assistant prepares
    /// the delivery, the form opens over the conversation filled in, saving
    /// says 120 → 220, and the conversation then says «Записано».
    func testAssistantDelivery() {
        let app = XCUIApplication()
        let open = openPreparedDelivery(app, lost: false)
        app.buttons["Запиши"].tap()
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS '220\u{00A0}кг'")).firstMatch
            .waitForExistence(timeout: 10), "the new stock is not said\n\(app.debugDescription)")
        Thread.sleep(forTimeInterval: 1)
        capture("51d-delivery-saved", app: app)
        app.buttons["Готово"].tap()

        let saved = app.descendants(matching: .any).matching(NSPredicate(format: "label == 'Записано'")).firstMatch
        XCTAssertTrue(saved.waitForExistence(timeout: 10), "the conversation does not say it is saved")
        XCTAssertFalse(open.exists, "a saved delivery is offered again")
        Thread.sleep(forTimeInterval: 1)
        capture("51e-assistant-saved", app: app)
    }

    /// The same request with the answer lost: the form says it does not know,
    /// the conversation keeps saying so, and the button opens the SAME form.
    func testAssistantDeliveryLost() {
        let app = XCUIApplication()
        let open = openPreparedDelivery(app, lost: true)
        app.buttons["Запиши"].tap()
        XCTAssertTrue(app.buttons["Опитай пак"].waitForExistence(timeout: 20), "a lost delivery cannot be retried")
        Thread.sleep(forTimeInterval: 1)
        capture("51f-delivery-unknown", app: app)
        app.buttons["Отказ"].tap()
        let warning = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Може вече да е записана'")).firstMatch
        XCTAssertTrue(warning.waitForExistence(timeout: 10), "the conversation does not say it may be saved")
        Thread.sleep(forTimeInterval: 1)
        capture("51g-assistant-unknown", app: app)
        open.tap()
        XCTAssertTrue(app.buttons["Опитай пак"].waitForExistence(timeout: 10), "opened again it is another delivery")
        Thread.sleep(forTimeInterval: 1)
        capture("51h-delivery-opened-again", app: app)
    }

    /// «Отвори задачите за тази седмица» (#909): the page opens by itself with
    /// its filter on, and the conversation is one tap away.
    func testAssistantOpensAPage() {
        let app = XCUIApplication()
        ask("Отвори задачите за тази седмица", in: app, answeredBy: Self.assistantPageArgument)
        let filter = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS 'Следващите 7 дни'")).firstMatch
        XCTAssertTrue(filter.waitForExistence(timeout: 20), "the tasks did not open\n\(app.debugDescription)")
        // Two of them: the tab underneath keeps its own, under the page.
        let ways = app.buttons.matching(NSPredicate(format: "label == 'Назад към разговора'"))
        XCTAssertTrue(ways.firstMatch.waitForExistence(timeout: 10), "no way back\n\(app.debugDescription)")
        XCTAssertFalse(app.textFields["Въпрос"].exists, "the conversation still covers the page")
        Thread.sleep(forTimeInterval: 1)
        capture("52a-assistant-page", app: app)
        // The LOWER one is the page's own: the tab's sits above its bar, under
        // the page, and a tap there lands on whatever the page shows. By
        // coordinate, because `isHittable` answers for the wrong one of the
        // two; and near its left end, which was drawn and did not answer a
        // finger while the button's frame was still the round one's.
        guard let back = ways.allElementsBoundByIndex.max(by: { $0.frame.minY < $1.frame.minY }) else {
            return XCTFail("the way back is out of reach\n\(app.debugDescription)")
        }
        back.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.5)).tap()
        let question = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label == 'Вие: Отвори задачите за тази седмица'")).firstMatch
        XCTAssertTrue(question.waitForExistence(timeout: 10), "the conversation was lost\n\(app.debugDescription)")
        Thread.sleep(forTimeInterval: 1)
        capture("52b-assistant-back", app: app)
    }

    /// A few pages to choose from: one opens on a tap, one says which filter
    /// the phone lacks, and one switched off for the farm says why.
    func testAssistantOffersPages() {
        let app = XCUIApplication()
        ask("Отвори записите", in: app, answeredBy: Self.assistantChoicesArgument)
        let trends = app.buttons["Тенденции"]
        XCTAssertTrue(trends.waitForExistence(timeout: 20), "no page is offered\n\(app.debugDescription)")
        XCTAssertFalse(app.buttons["Покана за фермер"].exists, "a page out of reach is offered as a button")
        let switchedOff = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS 'не е включена за Вас'")).firstMatch
        XCTAssertTrue(switchedOff.exists, "a page out of reach does not say why\n\(app.debugDescription)")
        Thread.sleep(forTimeInterval: 1)
        capture("52c-assistant-choices", app: app)
        trends.tap()
        XCTAssertTrue(app.buttons["Назад към разговора"].waitForExistence(timeout: 15),
                      "«Тенденции» did not open\n\(app.debugDescription)")
        Thread.sleep(forTimeInterval: 1)
        capture("52d-assistant-chosen", app: app)
    }

    /// Three forms in one answer (#907), each under its own button and each
    /// filled: a task, a yield on last year's crop, a corrected task with the
    /// changes said on top. Nothing is saved: the seam refuses every write.
    func testAssistantPreparesSeveralForms() {
        let app = XCUIApplication()
        ask("Направи задача за оран, запиши добива и смени срока", in: app, answeredBy: Self.assistantFormsArgument)
        // The task is on a card of its own since #967: «Запази» or «Отвори».
        let forms = [("Отвори", "Оран на SYNTH-1"), ("Отвори културата", "240"),
                     ("Отвори промените", "Проби от почвата")]
        XCTAssertTrue(app.buttons[forms[0].0].waitForExistence(timeout: 20), "nothing was prepared\n\(app.debugDescription)")
        Thread.sleep(forTimeInterval: 1)
        capture("53a-assistant-forms", app: app)
        for (index, form) in forms.enumerated() {
            let open = app.buttons[form.0]
            XCTAssertTrue(open.waitForExistence(timeout: 10), "no «\(form.0)»\n\(app.debugDescription)")
            scrollAboveTheField(open, in: app)
            open.tap()
            let filled = app.textFields.matching(NSPredicate(format: "value CONTAINS %@", form.1)).firstMatch
            // At the largest text the field is further down, and a list makes
            // no row it does not show.
            for _ in 0..<6 where !filled.waitForExistence(timeout: 4) { app.swipeUp(velocity: .slow) }
            XCTAssertTrue(filled.exists, "«\(form.0)» is not filled\n\(app.debugDescription)")
            Thread.sleep(forTimeInterval: 1)
            capture("53\(["b", "c", "d"][index])-assistant-form", app: app)
            app.buttons["Отказ"].firstMatch.tap()
            if app.buttons["Откажи промените"].waitForExistence(timeout: 1) { app.buttons["Откажи промените"].tap() }
        }
    }

    // MARK: - The conversation, by Apple's accessibility audit (agri-saas #3897)

    func testAssistantAudit() {
        auditTheConversation(at: nil)
    }

    func testAssistantAuditAtTheLargestText() {
        auditTheConversation(at: "UICTContentSizeCategoryAccessibilityXXXL")
    }

    /// The empty conversation, pages to choose from and prepared forms: names,
    /// traits, text that is cut off or does not grow, and what is too small to
    /// touch.
    private func auditTheConversation(at size: String?) {
        for (question, argument) in [("Отвори записите", Self.assistantChoicesArgument),
                                     ("Направи задача за оран", Self.assistantFormsArgument)] {
            let app = XCUIApplication()
            if let size { app.launchArguments += ["-UIPreferredContentSizeCategoryName", size] }
            ask(question, in: app, answeredBy: argument) {
                self.capture("55-assistant-audit-empty\(size == nil ? "" : "-largest")", app: app)
                self.auditOrFail(app, "empty \(size ?? "")")
            }
            let answered = app.buttons[argument == Self.assistantFormsArgument ? "Отвори" : "Тенденции"]
            XCTAssertTrue(answered.waitForExistence(timeout: 20), "no answer\n\(app.debugDescription)")
            Thread.sleep(forTimeInterval: 1)
            capture("55-assistant-audit-\(argument.suffix(5))\(size == nil ? "" : "-largest")", app: app)
            auditOrFail(app, "\(argument.suffix(5)) \(size ?? "")")
            app.terminate()
        }
    }

    private func auditOrFail(_ app: XCUIApplication, _ what: String) {
        do { try audit(app, what) } catch { XCTFail("\(what): \(error.localizedDescription)") }
    }

    /// Left out: the bar's own title, which iOS sizes, and a colour measured
    /// where the row is under the question's field or belongs to no element.
    private func audit(_ app: XCUIApplication, _ what: String) throws {
        let field = app.textFields["Въпрос"].frame, bar = app.navigationBars["Агрент"].frame
        try app.performAccessibilityAudit { issue in
            let at = issue.element?.frame ?? .zero
            let isTitle = issue.auditType == .dynamicType && bar.contains(at)
            let isUncertain = issue.auditType == .contrast && (at.isEmpty || at.maxY > field.minY)
            print("AUDIT \(what) | \(issue.compactDescription) | \(issue.element?.label ?? "-") | \(at) | left out: \(isTitle || isUncertain)")
            return isTitle || isUncertain
        }
    }

    /// A photo on the paperclip (#911). The seam refuses the write that would
    /// recognise it, so the person is asked, and the form they choose opens.
    func testAssistantAttachment() {
        let app = XCUIApplication()
        app.launchArguments += [Self.seamArgument, "AGRENT_UITEST_ASSISTANT", "AGRENT_UITEST_ATTACHMENT"]
        app.launch()
        assertSeamActive(app)
        let calculator = labelled("Калкулатор", in: app.tabBars.buttons)
        XCTAssertTrue(calculator.waitForExistence(timeout: 10), "no «Калкулатор» tab")
        calculator.tap()
        let button = app.buttons["Агрент"]
        XCTAssertTrue(button.waitForExistence(timeout: 15), "no assistant button\n\(app.debugDescription)")
        button.tap()
        let invoice = app.buttons["Фактура"]
        XCTAssertTrue(invoice.waitForExistence(timeout: 15), "the person was not asked\n\(app.debugDescription)")
        Thread.sleep(forTimeInterval: 1)
        capture("54a-assistant-attachment", app: app)
        XCTAssertTrue(app.buttons["Прикачи файл"].isHittable, "the paperclip is covered")
        XCTAssertTrue(app.textFields["Въпрос"].isHittable, "the question's field is covered")
        let keep = app.buttons["Запази в „Документи“"]
        scrollAboveTheField(keep, in: app)
        capture("54c-assistant-attachment-choices", app: app)
        keep.tap()
        XCTAssertTrue(app.navigationBars["Нов документ"].waitForExistence(timeout: 10), "no form\n\(app.debugDescription)")
        Thread.sleep(forTimeInterval: 1)
        capture("54b-assistant-attachment-document", app: app)
    }

    /// Scrolls the conversation until `button` is between the title and the
    /// question's field: XCUITest calls one behind the bar hittable, and the
    /// tap goes to the field. Whole swipes: a short drag only pulls the
    /// half-height sheet, which springs back.
    private func scrollAboveTheField(_ button: XCUIElement, in app: XCUIApplication) {
        let field = app.textFields["Въпрос"]
        for _ in 0..<10 {
            if button.frame.maxY > field.frame.minY {
                app.swipeUp(velocity: .slow)
            } else if button.frame.minY < app.navigationBars["Агрент"].frame.maxY {
                app.swipeDown(velocity: .slow)
            } else {
                return
            }
            Thread.sleep(forTimeInterval: 0.5)
        }
    }

    private func ask(_ question: String, in app: XCUIApplication, answeredBy argument: String,
                     beforeTyping: () -> Void = {}) {
        app.launchArguments += [Self.seamArgument, "AGRENT_UITEST_ASSISTANT", argument]
        app.launch()
        assertSeamActive(app)
        let calculator = labelled("Калкулатор", in: app.tabBars.buttons)
        XCTAssertTrue(calculator.waitForExistence(timeout: 10), "no «Калкулатор» tab")
        calculator.tap()
        let button = app.buttons["Агрент"]
        XCTAssertTrue(button.waitForExistence(timeout: 15), "no assistant button\n\(app.debugDescription)")
        button.tap()
        let field = app.textFields["Въпрос"]
        XCTAssertTrue(field.waitForExistence(timeout: 10), "the sheet has no question field")
        beforeTyping()
        field.tap()
        field.typeText(question)
        app.buttons["Попитай"].tap()
    }

    /// The button the app scrolled to by itself is not under «Затвори»,
    /// which steps aside only for a finger's scroll.
    private func assertClearOfClose(_ element: XCUIElement, in app: XCUIApplication, line: UInt = #line) {
        for close in app.buttons.matching(NSPredicate(format: "label == 'Затвори'")).allElementsBoundByIndex {
            XCTAssertFalse(close.frame.intersects(element.frame),
                           "\(element.label) \(element.frame) is under «Затвори» \(close.frame)", line: line)
        }
    }

    /// From the farmer's words to the filled form. Returns the button that
    /// opened it.
    private func openPreparedDelivery(_ app: XCUIApplication, lost: Bool) -> XCUIElement {
        app.launchArguments += [Self.seamArgument, "AGRENT_UITEST_ASSISTANT", Self.deliveryArgument]
        if lost { app.launchArguments.append(Self.deliveryLostArgument) }
        app.launch()
        assertSeamActive(app)
        let calculator = labelled("Калкулатор", in: app.tabBars.buttons)
        XCTAssertTrue(calculator.waitForExistence(timeout: 10), "no «Калкулатор» tab")
        calculator.tap()
        let button = app.buttons["Агрент"]
        XCTAssertTrue(button.waitForExistence(timeout: 15), "no assistant button\n\(app.debugDescription)")
        button.tap()
        let field = app.textFields["Въпрос"]
        XCTAssertTrue(field.waitForExistence(timeout: 10), "the sheet has no question field")
        Thread.sleep(forTimeInterval: 1)
        capture("51a-assistant-intro", app: app)
        field.tap()
        field.typeText("Можеш ли да добавиш в наличности 100 кг белите")
        app.buttons["Попитай"].tap()
        let open = app.buttons["Отвори доставката"]
        XCTAssertTrue(open.waitForExistence(timeout: 15), "the prepared delivery has no button\n\(app.debugDescription)")
        Thread.sleep(forTimeInterval: 1)
        capture("51b-assistant-delivery", app: app)

        // Brought into view by the app itself, with the keyboard away.
        // `isHittable` alone said yes to a button under the question field.
        XCTAssertTrue(open.isHittable && open.frame.midY < field.frame.minY - 20, "the button is out of reach")
        XCTAssertGreaterThan(open.frame.minY, app.navigationBars["Агрент"].frame.maxY - 1, "the button is above the screen")
        XCTAssertFalse(app.keyboards.element.exists, "the keyboard covers what was prepared")
        assertClearOfClose(open, in: app)
        open.tap()
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Белите'")).firstMatch
            .waitForExistence(timeout: 15), "the product was not chosen\n\(app.debugDescription)")
        let save = app.buttons["Запиши"]
        XCTAssertTrue(save.waitForExistence(timeout: 5) && save.isEnabled, "the filled delivery cannot be saved")
        Thread.sleep(forTimeInterval: 1)
        capture("51c-delivery-filled", app: app)
        return open
    }

    /// The superuser's «Промоции» console (#529), from Админ on the platform
    /// farm: the list, an offer's editor, and «От листовка». Opened and
    /// photographed only: nothing is saved, published or deleted, because
    /// any of those reaches every farm.
    func testAdminPromotions() {
        let app = XCUIApplication()
        app.launchArguments.append(Self.seamArgument)
        app.launch()
        assertSeamActive(app)
        XCTAssertTrue(openMenu(app), "no «Меню» button on the root for Админ")
        XCTAssertTrue(tapMenuRow("Админ", in: app), "«Админ» is not in the menu")
        let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Промоции")).firstMatch
        for _ in 0..<4 where !row.exists { app.swipeUp() }
        XCTAssertTrue(row.waitForExistence(timeout: 10), "Админ offered no «Промоции» on the platform farm")
        row.tap()
        let live = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Хербицид Пример'")).firstMatch
        XCTAssertTrue(live.waitForExistence(timeout: 10), "no fixture promotion\n\(app.debugDescription)")
        Thread.sleep(forTimeInterval: 1)
        capture("27a-admin-promotions", app: app)
        live.tap()
        XCTAssertTrue(app.navigationBars["Промоция"].waitForExistence(timeout: 5), "no editor\n\(app.debugDescription)")
        Thread.sleep(forTimeInterval: 1)
        capture("27b-admin-promotion-editor", app: app)
        // Below the fold: revealed, never tapped.
        XCTAssertTrue(reveal(app.buttons["Свали"], in: app, what: "«Свали» on a live offer"),
                      "a live offer's editor offers no «Свали»")
        Thread.sleep(forTimeInterval: 1)
        capture("27b2-admin-promotion-publish", app: app)
        // «Кой е питал», below: one message in full, one the server could
        // not read, said as a fault.
        let unread = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Съобщението не може'")).firstMatch
        XCTAssertTrue(reveal(unread, in: app, what: "an unreadable enquiry"), "a null message is not said as a fault")
        Thread.sleep(forTimeInterval: 1)
        capture("27b3-admin-promotion-leads", app: app)
        app.navigationBars.buttons["Отказ"].firstMatch.tap()
        let leaflet = app.buttons["От листовка"]
        XCTAssertTrue(leaflet.waitForExistence(timeout: 5), "no «От листовка»")
        leaflet.tap()
        XCTAssertTrue(app.buttons["Снимай листовката"].waitForExistence(timeout: 5), "no leaflet sheet")
        Thread.sleep(forTimeInterval: 1)
        capture("27c-admin-leaflet", app: app)
        tapSheetClose(app)
    }

    /// A farm's public page on the phone (#536): Борса's search finds
    /// «Синтетично стопанство», and a tap opens its page here, not Safari's
    /// view. A GET only.
    func testPublicFarmScreen() {
        let app = XCUIApplication()
        app.launchArguments.append(Self.seamArgument)
        app.launch()
        assertSeamActive(app)
        let tab = labelled("Борса", in: app.tabBars.buttons)
        XCTAssertTrue(tab.waitForExistence(timeout: 10), "no «Борса» tab")
        tab.tap()
        let fields = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label == %@ AND elementType != %d", "Търсене",
                                  XCUIElement.ElementType.image.rawValue))
        _ = fields.firstMatch.waitForExistence(timeout: 10)
        guard let field = fields.allElementsBoundByIndex.first(where: { $0.isHittable }) else {
            return XCTFail("no search field on Борса")
        }
        field.tap()
        field.typeText("Синтетично\n")
        let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Синтетично стопанство")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10), "the search showed no farms")
        row.tap()
        XCTAssertTrue(app.navigationBars["Стопанство"].waitForExistence(timeout: 10),
                      "the farm did not open on the phone\n\(app.debugDescription)")
        XCTAssertTrue(app.staticTexts["За нас"].waitForExistence(timeout: 5) || app.staticTexts["Култури"].exists,
                      "the farm's page shows nothing of the farm\n\(app.debugDescription)")
        Thread.sleep(forTimeInterval: 1)
        capture("28a-public-farm", app: app)
        goBack(app)
    }

    /// «Промоции» (#528): from «Меню», three synthetic offers (one asked
    /// already, one of a kind this build does not know), and «Поискай
    /// оферта»'s sheet with its consent unticked. NOTHING IS SENT: the sheet
    /// closes on «Отказ», and «Изпрати» stays disabled without the
    /// tick, which is never made here.
    func testPromotions() {
        let app = XCUIApplication()
        app.launchArguments.append(Self.seamArgument)
        app.launch()
        assertSeamActive(app)
        XCTAssertTrue(openMenu(app), "no «Меню» button on the root for «Промоции»")
        XCTAssertTrue(tapMenuRow("Промоции", in: app), "«Промоции» is not in the menu")
        let title = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Пшеница «Синтетик»'")).firstMatch
        XCTAssertTrue(title.waitForExistence(timeout: 15), "no fixture offer\n\(app.debugDescription)")
        XCTAssertTrue(app.staticTexts["Заявката е изпратена"].exists || app.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS 'Заявката е изпратена'")).firstMatch.exists,
                      "the offer asked already does not say so")
        Thread.sleep(forTimeInterval: 1)
        capture("26a-promotions", app: app)

        let ask = app.buttons["Поискай оферта"].firstMatch
        XCTAssertTrue(ask.waitForExistence(timeout: 5), "no «Поискай оферта»")
        ask.tap()
        let send = app.buttons["Изпрати"]
        XCTAssertTrue(send.waitForExistence(timeout: 5), "no request sheet\n\(app.debugDescription)")
        XCTAssertFalse(send.isEnabled, "«Изпрати» is enabled without a message and the consent")
        Thread.sleep(forTimeInterval: 1)
        capture("26b-promotions-ask", app: app)
        app.navigationBars.buttons["Отказ"].firstMatch.tap()
        XCTAssertTrue(title.waitForExistence(timeout: 5), "«Отказ» did not come back to the offers")
    }

    /// «Какво помни асистентът» (#507): Профил's row with the assistant on,
    /// the remembered points, a swipe with its «Отмени», a correction's
    /// sheet, and «Изтрий всичко»'s question. Nothing is sent: «Отмени» is
    /// tapped inside the window, the sheet closes on «Отказ», and the
    /// question on «Отказ»; under the seam a write is refused besides.
    func testAssistantMemory() {
        let app = XCUIApplication()
        app.launchArguments += [Self.seamArgument, "AGRENT_UITEST_ASSISTANT"]
        app.launch()
        assertSeamActive(app)
        XCTAssertTrue(openMenu(app), "no «Меню» button on the root for Профил")
        XCTAssertTrue(tapMenuRow("Админ", in: app), "«Админ» is not in the menu")
        XCTAssertTrue(app.navigationBars["Админ"].waitForExistence(timeout: 20), "Админ did not present a sheet")
        let card = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label == %@", "Вписан като Иван Фикстуров, owner@example.invalid"))
            .firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 10), "no account card on Админ")
        card.tap()
        XCTAssertTrue(app.navigationBars["Профил"].waitForExistence(timeout: 10), "the card did not push Профил")
        let memoryRow = app.buttons["Какво помни Агрент"]
        guard reveal(memoryRow, in: app, what: "«Какво помни Агрент» on Профил") else { return }
        Thread.sleep(forTimeInterval: 1)
        capture("25a-profile-memory-row", app: app)
        memoryRow.tap()

        let point = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Предпочита кратки отговори'")).firstMatch
        XCTAssertTrue(point.waitForExistence(timeout: 10), "no fixture point\n\(app.debugDescription)")
        Thread.sleep(forTimeInterval: 1)
        capture("25b-memory-list", app: app)

        point.swipeLeft()
        let delete = app.buttons["Изтрий"]
        XCTAssertTrue(delete.waitForExistence(timeout: 5), "the swipe offered no «Изтрий»\n\(app.debugDescription)")
        delete.tap()
        let undo = app.buttons["Отмени"]
        XCTAssertTrue(undo.waitForExistence(timeout: 3), "no «Отмени» after «Изтрий»\n\(app.debugDescription)")
        XCTAssertFalse(point.exists, "the point stayed in the list")
        capture("25c-memory-undo", app: app)
        undo.tap()
        XCTAssertTrue(point.waitForExistence(timeout: 5), "«Отмени» did not bring the point back")

        point.tap()
        XCTAssertTrue(app.navigationBars["Поправи"].waitForExistence(timeout: 5), "no correction sheet\n\(app.debugDescription)")
        Thread.sleep(forTimeInterval: 1)
        capture("25d-memory-edit", app: app)
        app.navigationBars["Поправи"].buttons["Отказ"].tap()
        XCTAssertTrue(point.waitForExistence(timeout: 5), "«Отказ» did not close the sheet")

        let all = app.buttons["Изтрий всичко запомнено"]
        guard reveal(all, in: app, what: "«Изтрий всичко запомнено»") else { return }
        all.tap()
        Thread.sleep(forTimeInterval: 1)
        capture("25e-memory-forget-all", app: app)
        let cancel = app.buttons["Отказ"]
        if cancel.waitForExistence(timeout: 3) { cancel.tap() } else { app.navigationBars.firstMatch.tap() }
        XCTAssertTrue(point.waitForExistence(timeout: 5), "«Отказ» forgot something")

        // «Минали разговори» (#521): below the points, swiped and undone.
        let conversation = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label BEGINSWITH '«Кога за последно пръскахме'")).firstMatch
        guard reveal(conversation, in: app, what: "a fixture past conversation") else { return }
        Thread.sleep(forTimeInterval: 1)
        capture("25f-memory-conversations", app: app)
        XCTAssertTrue(app.descendants(matching: .any)
            .matching(NSPredicate(format: "label BEGINSWITH '(разговор без въпрос)'")).firstMatch.exists,
                      "a conversation without a question has no words of its own")
        conversation.swipeLeft()
        XCTAssertTrue(delete.waitForExistence(timeout: 5), "the conversation offered no «Изтрий»\n\(app.debugDescription)")
        delete.tap()
        let back = app.buttons["Отмени"]
        XCTAssertTrue(back.waitForExistence(timeout: 3), "no «Отмени» for a conversation")
        capture("25g-memory-conversation-undo", app: app)
        back.tap()
        XCTAssertTrue(conversation.waitForExistence(timeout: 5), "«Отмени» did not bring the conversation back")

        // Opened (#525): read in the assistant's sheet, its start left out,
        // one turn unread, and the composer under it to continue. Nothing
        // is asked: the sheet closes on «Затвори».
        conversation.tap()
        let note = app.staticTexts["По-ранните реплики от този разговор не са показани."]
        XCTAssertTrue(note.waitForExistence(timeout: 10), "the opened conversation did not say its start is left out\n\(app.debugDescription)")
        XCTAssertTrue(app.textFields["Въпрос"].waitForExistence(timeout: 5), "no composer to continue it")
        Thread.sleep(forTimeInterval: 1)
        capture("25h-memory-conversation-open", app: app)
        tapSheetClose(app)
        XCTAssertTrue(conversation.waitForExistence(timeout: 5), "«Затвори» did not come back to the list")
    }

    /// Every screen's create action is in the navigation bar, its rightmost
    /// button (owner, 2026-11-06: "move all '+' action buttons to the top
    /// right on the most right if other buttons are there as well"):
    /// «Нова задача», «Нов запис» (after «Филтри» and «Дневник (PDF)»),
    /// «Нов разход», and «Нова обява» after «Съобщения». Риск's
    /// «Застраховай» is checked in `testRiskHistoryOpens`.
    func testCreateActionsAreTheBarsRightmost() {
        let app = XCUIApplication()
        app.launchArguments += [Self.seamArgument, "AGRENT_UITEST_ASSISTANT"]
        app.launch()
        assertSeamActive(app)

        // «Задачи» from the menu (#714): its «Нова задача» is the sheet's
        // rightmost, as on every screen.
        openTasksFromMenu(app)
        assertRightmostInBar("Нова задача", app: app)
        capture("24a-create-tasks", app: app)
        dismissSheet(app, named: "Задачи")

        app.tabBars.buttons["Дневник"].tap()
        assertRightmostInBar("Нов запис", app: app, besides: ["Още"])
        capture("24b-create-journal", app: app)

        labelled("Калкулатор", in: app.tabBars.buttons).tap()
        assertRightmostInBar("Нов разход", app: app)
        capture("24c-create-calculator", app: app)

        labelled("Борса", in: app.tabBars.buttons).tap()
        let mine = app.buttons["Моите обяви"]
        XCTAssertTrue(mine.waitForExistence(timeout: 10), "no «Моите обяви»")
        mine.tap()
        assertRightmostInBar("Нова обява", app: app, besides: ["Съобщения"])
        capture("24d-create-exchange", app: app)
    }

    /// A parcel history's section card, opened onto its list.
    private func openSection(_ card: String, list: String, in app: XCUIApplication,
                             file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(app.navigationBars["История"].waitForExistence(timeout: 10), "not on the parcel's history",
                      file: file, line: line)
        let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", card)).firstMatch
        XCTAssertTrue(reveal(row, in: app, what: "«\(card)»"), "no «\(card)» card", file: file, line: line)
        row.tap()
        XCTAssertTrue(app.navigationBars[list].waitForExistence(timeout: 10), "«\(card)» opened no list",
                      file: file, line: line)
    }

    /// `name` is a navigation bar's button, at the top right, with no button
    /// of that bar to its right; `besides` are the bar's other buttons, there
    /// as a positive control that the bar was the one read.
    /// A top-right action other than «+» (owner, 2026-12-21, #846): a button
    /// of its own when it is the screen's only one, else a row of the ⋯ menu,
    /// which this opens. Waits for either.
    private func barAction(_ name: String, app: XCUIApplication, timeout: TimeInterval = 10) -> XCUIElement {
        let direct = app.navigationBars.buttons[name]
        let more = app.navigationBars.buttons["Още"]
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if direct.exists { return direct }
            if more.exists {
                more.tap()
                return app.buttons[name]
            }
            Thread.sleep(forTimeInterval: 0.25)
        }
        return direct
    }

    private func assertRightmostInBar(_ name: String, app: XCUIApplication, besides: [String] = [],
                                      file: StaticString = #filePath, line: UInt = #line) {
        let bar = app.navigationBars.containing(.button, identifier: name).firstMatch
        XCTAssertTrue(bar.waitForExistence(timeout: 15), "«\(name)» is not in a navigation bar\n\(app.debugDescription)",
                      file: file, line: line)
        let button = bar.buttons[name]
        let window = app.windows.firstMatch.frame
        XCTAssertGreaterThan(button.frame.midX, window.midX, "«\(name)» is not on the right", file: file, line: line)
        XCTAssertLessThan(button.frame.midY, window.height / 4, "«\(name)» is not at the top", file: file, line: line)
        for other in besides {
            let item = bar.buttons[other]
            XCTAssertTrue(item.exists, "positive control: «\(other)» is in the same bar", file: file, line: line)
            XCTAssertLessThan(item.frame.midX, button.frame.midX, "«\(other)» is right of «\(name)»",
                              file: file, line: line)
        }
        let further = bar.buttons.allElementsBoundByIndex.filter { $0.frame.minX > button.frame.maxX - 1 }
        XCTAssertEqual(further.map(\.label), [], "buttons right of «\(name)»", file: file, line: line)
        Thread.sleep(forTimeInterval: 1)
    }

    private func capture(_ name: String, app: XCUIApplication) {
        let size = UIApplication.shared.preferredContentSizeCategory.rawValue
            .replacingOccurrences(of: "UICTContentSizeCategory", with: "")
        // `UIScreen.main` is deprecated, and is still the accessor here, which
        // is a choice rather than an oversight. The runner has no view
        // hierarchy of its own worth reading, so the trait-environment
        // accessors that replace it report DEFAULTS rather than what the
        // device is set to — and a default reported as a measurement is
        // exactly the failure this naming scheme exists to catch. Measured
        // working on 2026-09-26: the filenames carry `AccessibilityXXXL`,
        // `contrast-high` and `light` correctly. If it ever goes quiet, the
        // directory name and the file name inside it stop agreeing, and that
        // disagreement is the report.
        let traits = UIScreen.main.traitCollection
        let contrast = traits.accessibilityContrast == .high ? "contrast-high" : "contrast-normal"
        let appearance = traits.userInterfaceStyle == .dark ? "dark" : "light"

        // Separated by `__` rather than by dots. XCTest treats the last
        // dot-separated component of an attachment name as a file extension
        // and rewrites it — `01-journal.L.contrast-normal.dark` came back out
        // of the result bundle as `01-journal.L.contrast-normal_0_<uuid>.dark`.
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = "\(name)__\(size)__\(contrast)__\(appearance)"
        attachment.lifetime = .keepAlways
        add(attachment)

        assertNoOverlappingControls(app, on: name)
    }

    /// NO TWO BUTTONS ON TOP OF EACH OTHER, on every screen this walk
    /// captures (owner, 2026-12-20: «add an app-wide ratchet for preventing
    /// the occurrence of overlapping buttons», after ✨ landed on the block
    /// map's column of buttons).
    ///
    /// The population is the icon-sized controls — a map's discs, ✨, a close
    /// or back button over content: buttons no wider or taller than
    /// `OverlapCheck.iconSize`, and enabled. A control fully covered by
    /// another is caught through the one on top, and one under a sheet is out
    /// of the tree (a modal hides what is behind it). Three things are NOT a
    /// clash, each by design:
    ///
    /// - A list row: a wide button, so not compared at all.
    /// - The tab bar's own items: iOS lays the bar out, and its glass
    ///   highlight of the selected item («Дом» in the middle, #808) is wider
    ///   than the item, so neighbours' frames overlap with nothing wrong.
    /// - A control in the SCROLLING page under a floating one: ✨ and the
    ///   corner buttons float over the page and step aside while it scrolls
    ///   down, and hide at its end (owner, 2026-12-20) — the page passes
    ///   under them. Two floating controls on each other (✨ on the map's
    ///   discs, which started this), or two controls inside the page, still
    ///   fail.
    ///
    /// ONE SNAPSHOT, read in memory. The first version asked every button for
    /// its frame and hittability over the wire — seconds per screen — and a
    /// capture taken inside a timed window (the 5 s «Отмени» bar) ran past it:
    /// the delete went through, the fixtures answered it with a server
    /// error, and its dialog hid the very button the next step tapped.
    private func assertNoOverlappingControls(_ app: XCUIApplication, on screen: String) {
        guard let root = try? app.snapshot() else { return }
        let window = app.windows.firstMatch.frame
        var controls: [OverlapCheck.Control] = []
        func walk(_ node: XCUIElementSnapshot, inPage: Bool, inBar: Bool, inButton: CGRect?) {
            // A map is page too: its markers and ФБ labels move with it, so
            // one passing under «Цял екран» is content under a floating
            // control — the design — not two controls in one spot.
            // MapKit does not present the map as a `.map` element, so map
            // content says so itself, by its identifier (a marker).
            let page = inPage || [.collectionView, .table, .scrollView, .map].contains(node.elementType)
                || node.identifier.hasPrefix("map-content.")
            let bar = inBar || node.elementType == .tabBar
            // A `Menu` in the bar is a button holding a nameless button of the
            // same size (⋯ «Още», measured on a block's page): one control.
            // The same size to a hair: in a scaled sheet the two are computed
            // apart and differ in the last decimals (the paperclip, #911).
            let isShell = node.label.isEmpty && node.identifier.isEmpty && inButton.map {
                abs($0.minX - node.frame.minX) < 0.01 && abs($0.minY - node.frame.minY) < 0.01
                    && abs($0.width - node.frame.width) < 0.01 && abs($0.height - node.frame.height) < 0.01
            } ?? false
            if node.elementType == .button, !bar, node.isEnabled, !isShell,
               OverlapCheck.isIconSized(node.frame), window.intersects(node.frame) {
                controls.append(OverlapCheck.Control(name: node.label.isEmpty ? node.identifier : node.label,
                                                     frame: node.frame, inPage: page))
            }
            let button = node.elementType == .button ? node.frame : inButton
            for child in node.children { walk(child, inPage: page, inBar: bar, inButton: button) }
        }
        walk(root, inPage: false, inBar: false, inButton: nil)
        // The snapshot can hold one element twice (a button and its own
        // button child, measured on the map's ФБ labels and «Диктовка»): the
        // same name in the same frame is one control, not a clash.
        var seen = Set<String>()
        controls = controls.filter { seen.insert("\($0.name)|\($0.frame)").inserted }
        for clash in OverlapCheck.clashes(controls) {
            XCTFail("«\(screen)»: «\(clash.0.name)» \(clash.0.frame) and «\(clash.1.name)» \(clash.1.frame) overlap — move one; floating controls must not share a spot.")
        }
    }
}

/// The overlap rule, pure, so `OverlapCheckTests`-style reasoning is in one
/// place: what counts as an icon-sized control and what counts as touching.
enum OverlapCheck {
    /// The largest floating control: ✨ is 52, a map disc 44, «Дом» 56.
    static let iconSize: CGFloat = 80
    /// Edges that meet are fine; an overlap this small is rounding.
    static let tolerance: CGFloat = 1

    static func isIconSized(_ frame: CGRect) -> Bool {
        frame.width > 0 && frame.height > 0 && frame.width <= iconSize && frame.height <= iconSize
    }

    struct Control {
        let name: String
        let frame: CGRect
        /// In the scrolling page rather than floating over it.
        let inPage: Bool
    }

    static func clashes(_ controls: [Control]) -> [(Control, Control)] {
        var out: [(Control, Control)] = []
        for i in controls.indices {
            for j in controls.indices where j > i {
                // The page under a floating control is the design.
                if controls[i].inPage != controls[j].inPage { continue }
                let overlap = controls[i].frame.intersection(controls[j].frame)
                if !overlap.isNull, overlap.width > tolerance, overlap.height > tolerance {
                    out.append((controls[i], controls[j]))
                }
            }
        }
        return out
    }
}
