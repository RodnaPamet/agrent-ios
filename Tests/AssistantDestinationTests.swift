import XCTest
@testable import Agrent

/// The assistant opens any screen (#909): what the phone says it can open,
/// how it reads the server's answer, and when it opens the page itself.
@MainActor
final class AssistantDestinationTests: XCTestCase {
    /// Pages of one record: nothing to open without its id.
    private let ofOneRecord: Set<AssistantDestination> = [.diaryRecord, .task, .block, .parcel, .channel, .machine,
                                                          .stockProduct, .cost]

    private func answer(_ rest: String) throws -> (open: AssistantScreenTarget?, choices: [AssistantScreenTarget]) {
        let json = #"{"type":"answer","text":"Ето."\#(rest)}"#
        let event = try JSONDecoder().decode(AssistantEvent.self, from: Data(json.utf8))
        guard case .answer(let text, _, _, _, _, let open, let choices, _, _) = event else {
            XCTFail("not an answer: \(event)")
            return (nil, [])
        }
        XCTAssertEqual(text, "Ето.")
        return (open, choices)
    }

    private func answering(_ events: [AssistantEvent]) -> AssistantStore {
        AssistantStore { _ in
            AsyncThrowingStream { feed in
                events.forEach { feed.yield($0) }
                feed.finish()
            }
        }
    }

    private func said(open: AssistantScreenTarget?) -> AssistantEvent {
        .answer(text: "Отварям «Склад».", links: [], proposal: nil, promotions: [], documents: [], open: open, choices: [])
    }

    // MARK: - Every destination leads somewhere

    func testEveryDestinationHasAScreen() {
        for destination in AssistantDestination.allCases {
            XCTAssertNotNil(destination.opening(id: "r1", name: "Нива 3"), "\(destination.rawValue) opens nothing")
            XCTAssertEqual(destination.opening(id: nil, name: nil) == nil, ofOneRecord.contains(destination),
                           "\(destination.rawValue) without a record")
        }
    }

    /// Every screen the bar and the menu hold can be asked for by name. One
    /// left out is named here with the reason.
    func testEveryScreenOfTheMenuCanBeAskedFor() {
        let openings = AssistantDestination.allCases.compactMap { $0.opening(id: "r1", name: nil) }
        for surface in AppSurface.allCases {
            XCTAssertTrue(openings.contains(.surface(surface)), "\(surface)")
        }
        for page in MenuPage.allCases {
            XCTAssertTrue(openings.contains(.page(page)), "\(page)")
        }
    }

    func testTheHeaderNamesEveryScreenOnce() throws {
        let value = try XCTUnwrap(AssistantWebScreen.header["X-Agrent-Actions"])
        let names = value.components(separatedBy: ", ")
        // And one word that is no screen: this build's «Задачи» knows single days.
        XCTAssertEqual(names.count, AssistantDestination.allCases.count + AssistantWebScreen.allCases.count + 1)
        XCTAssertTrue(names.contains("tasks.by-day"))
        XCTAssertEqual(Set(names).count, names.count)
        XCTAssertTrue(names.contains("diary.open") && names.contains("map.open-parcel"))
    }

    // MARK: - Reading the answer

    func testAPageToOpenIsRead() throws {
        let read = try answer(#"""
        ,"open":{"key":"map.open-parcel","label":"Парцел: Нива 3, риск","id":"p1","params":{"tab":"risk"},
        "web":"/parcels/p1","mode":"now"}
        """#).open
        XCTAssertEqual(read?.destination, .parcel)
        XCTAssertEqual(read?.mode, .now)
        XCTAssertEqual(read?.params, ["tab": "risk"])
        guard case .route(.parcelHistory(let id, _, _, _))? = read?.opening else {
            return XCTFail("\(String(describing: read?.opening))")
        }
        XCTAssertEqual(id, "p1")
    }

    /// A screen this build does not know costs its own button and nothing
    /// else: the answer and the other choices stand.
    func testAnUnknownPageCostsOnlyItself() throws {
        let read = try answer(#"""
        ,"open":{"key":"moon.base","label":"Луна","params":{},"web":"/moon","mode":"now"},
        "choices":[{"key":"moon.base","label":"Луна","params":{},"web":"/moon","mode":"tap"},
        {"key":"stock.open","label":"Склад","params":{},"web":"/inventory","mode":"tap"}]
        """#)
        XCTAssertNil(read.open)
        XCTAssertEqual(read.choices.map(\.destination), [.stock])
    }

    /// Anything but «now» waits for a tap, a word from a newer server too.
    func testAnUnknownModeWaitsForATap() throws {
        for mode in [#","mode":"later""#, ""] {
            let read = try answer(#","open":{"key":"stock.open","label":"Склад","web":"/inventory"\#(mode)}"#).open
            XCTAssertEqual(read?.mode, .tap)
            XCTAssertEqual(read?.params, [:])
        }
    }

    func testAnAnswerWithNoPageOpensNone() throws {
        let read = try answer("")
        XCTAssertNil(read.open)
        XCTAssertTrue(read.choices.isEmpty)
    }

    // MARK: - Why a page cannot be opened

    func testAPageThePersonDoesNotHaveSaysWhy() {
        var worker = AssistantReader(isOperator: true)
        XCTAssertEqual(AssistantDestination.members.unavailable(for: worker), AssistantText.notYourRole)
        XCTAssertEqual(AssistantDestination.platformPrices.unavailable(for: worker), AssistantText.notYourRole)
        XCTAssertEqual(AssistantDestination.library.unavailable(for: worker), AssistantText.pageSwitchedOff)
        // In neither the bar nor the menu, the router would open nothing.
        XCTAssertEqual(AssistantDestination.stock.unavailable(for: worker), AssistantText.pageSwitchedOff)
        worker.surfaces = [.inventory]
        XCTAssertNil(AssistantDestination.stock.unavailable(for: worker))

        let owner = AssistantReader(isAdmin: true, runsThePlatform: true, surfaces: Set(AppSurface.allCases),
                                    flags: Set(AssistantReader.askedFlags))
        for destination in AssistantDestination.allCases {
            XCTAssertNil(destination.unavailable(for: owner), destination.rawValue)
        }
    }

    /// Everything the server may answer a mechanisator with opens on their one
    /// screen (#915), and what it may not does not.
    func testAMechanisatorsPagesOpenOnTheirOneScreen() {
        let router = AppRouter(bar: [MechanisatorHomeView.surface])
        let worker = AssistantReader(isOperator: true, onOneScreen: true,
                                     surfaces: AssistantReader.current(router).surfaces)
        XCTAssertEqual(worker.surfaces, [.tasks, .farmRisk])
        for destination in [AssistantDestination.tasks, .task, .map, .block, .parcel, .risk, .profile] {
            XCTAssertNil(destination.unavailable(for: worker), destination.rawValue)
        }
        for destination in [AssistantDestination.stock, .costs, .trends, .exchange, .library, .members, .diary] {
            XCTAssertNotNil(destination.unavailable(for: worker), destination.rawValue)
        }
        XCTAssertEqual(AssistantDestination.map.opening(id: nil, name: nil, onOneScreen: true),
                       .surface(MechanisatorHomeView.surface))
        XCTAssertEqual(AssistantDestination.map.opening(id: nil, name: nil, onOneScreen: false), .surface(.locations))
    }

    /// Their one screen filters by nothing, and the answer says so (#915).
    func testAFilterIsSaidToBeLeftOutOnTheirOneScreen() {
        let late = AssistantScreenTarget(destination: .tasks, label: "Задачи", params: ["due": "overdue"])
        XCTAssertFalse(ScreenAsk.leavesOut(late))
        XCTAssertTrue(ScreenAsk.leavesOut(late, onOneScreen: true))
        XCTAssertFalse(ScreenAsk.leavesOut(AssistantScreenTarget(destination: .tasks, label: "Задачи"), onOneScreen: true))
    }

    /// The page asked for opens without a tap for both, a filter the one screen
    /// lacks included; one the person cannot be shown never does.
    func testWhichPageOpensByItself() {
        let worker = AssistantReader(isOperator: true, onOneScreen: true, surfaces: [.tasks, .farmRisk])
        let owner = AssistantReader(isAdmin: true, surfaces: Set(AppSurface.allCases))
        let today = AssistantScreenTarget(destination: .tasks, label: "Задачи", params: ["due": "today"], mode: .now)
        let stock = AssistantScreenTarget(destination: .stock, label: "Склад", mode: .now)
        let nameless = AssistantScreenTarget(destination: .task, label: "Задача", mode: .now)
        for reader in [worker, owner] {
            XCTAssertTrue(AssistantSheet.opensByItself(today, for: reader, choosingAPast: false))
            XCTAssertFalse(AssistantSheet.opensByItself(today, for: reader, choosingAPast: true))
            XCTAssertFalse(AssistantSheet.opensByItself(nameless, for: reader, choosingAPast: false))
        }
        XCTAssertFalse(AssistantSheet.opensByItself(stock, for: worker, choosingAPast: false))
        XCTAssertTrue(AssistantSheet.opensByItself(stock, for: owner, choosingAPast: false))
    }

    // MARK: - Opened once, and only by the newest answer

    func testThePageOpensOnce() async {
        let page = AssistantScreenTarget(destination: .stock, label: "Склад", mode: .now)
        let store = answering([said(open: page)])
        store.draft = "Отвори склада"
        store.send(context: nil)
        await store.settled()
        XCTAssertEqual(store.pageToOpen, page)
        store.pageTaken()
        XCTAssertNil(store.pageToOpen, "a chat opened again sends the person off again")
        XCTAssertEqual(store.turns.last?.open, page, "the button stays")
    }

    func testAPageToChooseDoesNotOpenByItself() async {
        let store = answering([said(open: AssistantScreenTarget(destination: .stock, label: "Склад", mode: .tap))])
        store.draft = "Склад"
        store.send(context: nil)
        await store.settled()
        XCTAssertNotNil(store.turns.last?.open)
        XCTAssertNil(store.pageToOpen)
    }

    /// A refusal is "no answer": the page it came with goes too.
    func testARefusalTakesItsPageAway() async {
        let page = AssistantScreenTarget(destination: .stock, label: "Склад", mode: .now)
        let store = answering([said(open: page), .refusal(reason: "egress_blocked", message: nil)])
        store.draft = "Отвори склада"
        store.send(context: nil)
        await store.settled()
        XCTAssertNil(store.turns.last?.open)
        XCTAssertNil(store.pageToOpen)
    }

    // MARK: - The way back

    func testTheWayBackStandsUntilThePersonComesBack() async {
        let store = answering([said(open: nil)])
        store.leftForPage()
        XCTAssertFalse(store.isAway, "no conversation, nowhere to go back to")
        store.draft = "Отвори склада"
        store.send(context: nil)
        await store.settled()
        store.leftForPage()
        XCTAssertTrue(store.isAway)
        store.cameBack()
        XCTAssertFalse(store.isAway)
        store.leftForPage()
        store.newConversation()
        XCTAssertFalse(store.isAway)
    }

    /// The conversation is the farm's, held where the router is: a launcher
    /// that kept its own would start anew on every screen.
    func testTheTabsHoldTheConversation() throws {
        let app = SignOutHygieneTests.code(try source("Agrent/AgrentApp.swift"))
        XCTAssertTrue(app.contains("@State private var assistant = AssistantStore()"))
        XCTAssertTrue(app.contains(".environment(assistant)"))
        let launcher = SignOutHygieneTests.code(try source("Agrent/Assistant/AssistantLauncher.swift"))
        XCTAssertTrue(launcher.contains("private var store: AssistantStore { shared ?? own }"))
        let sheet = SignOutHygieneTests.code(try source("Agrent/Assistant/AssistantSheet.swift"))
        XCTAssertTrue(sheet.contains("if !leavingForPage { store.stop() }"),
                      "opening a page cuts the answer short")
    }

    // MARK: - One diary record by its id

    func testADiaryRecordIsReadByItsEntry() {
        XCTAssertTrue(JournalAPI.recordPath("e1").hasSuffix("/journal?limit=1&entry=e1"), JournalAPI.recordPath("e1"))
        XCTAssertEqual(AppRoute.journalEntryID("e1").home, .journal)
    }

    // MARK: - The filters a page opens with

    /// Every screen's name is one the server knows, and what an open record
    /// says it is, is a page the server serves: from the server's own list
    /// (`scripts/refresh-assistant-actions.sh`). A name it does not know is
    /// silently dropped there, so the assistant would never open the screen.
    func testEveryScreenIsNamedAsTheServerNamesIt() throws {
        let file = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("Contract/assistant-actions.txt")
        let rows = try String(contentsOf: file, encoding: .utf8).split(separator: "\n")
            .filter { !$0.hasPrefix("#") }.map { $0.split(separator: " ") }
        XCTAssertGreaterThan(rows.count, 300, "the copy is cut short")
        let keys = Set(rows.map { String($0[0]) }), pages = Set(rows.map { String($0[2]) })
        for destination in AssistantDestination.allCases {
            XCTAssertTrue(keys.contains(destination.rawValue), destination.rawValue)
        }
        for screen in AssistantWebScreen.allCases {
            XCTAssertTrue(keys.contains(screen.rawValue), screen.rawValue)
        }
        for page in [AssistantPageContext.task("t"), .diaryRecord("e"), .parcel("p")] {
            XCTAssertTrue(pages.contains(page.route), page.route)
        }
        XCTAssertFalse(keys.contains("diary.opens"), "positive control")
    }

    /// «Приключи тази задача» (#909): the screen on top says what is open, in
    /// whichever order SwiftUI tells the two screens of a push or a pop.
    func testAQuestionIsAboutTheScreenOnTop() {
        let screen = OnScreen()
        let list = UUID(), detail = UUID()
        XCTAssertEqual(screen.page(over: .tasks), .surface(.tasks), "nothing said, so the tab itself")

        screen.show(.list(.tasks, ["due": "overdue", "taskStatus": nil]), by: list)
        XCTAssertEqual(screen.page(over: .tasks)?.filters, ["due": "overdue"])
        // Pushed: the new screen appears first, then the old one leaves.
        screen.show(.task("t1"), by: detail)
        screen.hide(list)
        XCTAssertEqual(screen.page(over: .tasks)?.route, "/t/[tenantSlug]/farm-tasks/[taskId]")
        XCTAssertEqual(screen.page(over: .tasks)?.selectedIds, ["t1"])
        XCTAssertNil(screen.page(over: nil), "a menu page covers it")
        // Back: the list appears first, then the record leaves.
        screen.show(.list(.tasks, [:]), by: list)
        screen.hide(detail)
        XCTAssertEqual(screen.page(over: .tasks), .surface(.tasks))

        // A filter changed on the list under a record never hides the record.
        screen.show(.diaryRecord("e1"), by: detail)
        screen.show(.list(.journal, ["recordType": "HARVEST"]), by: list)
        XCTAssertEqual(screen.page(over: .journal)?.selectedIds, ["e1"])
        screen.reset()
        XCTAssertEqual(screen.page(over: .journal), .surface(.journal))
    }

    /// The server refuses a filter that is not a code: agri-saas
    /// `PageContextSchema`.
    func testWhatIsSentIsWhatTheServerTakes() throws {
        let code = try Regex("[A-Za-z0-9_,:.-]{1,64}")
        for type in LogEntryType.allCases { XCTAssertNotNil(try code.wholeMatch(in: type.rawValue)) }
        for status in WorkItemStatus.allCases { XCTAssertNotNil(try code.wholeMatch(in: status.rawValue)) }
        XCTAssertNil(try code.wholeMatch(in: "Пшеница"), "positive control")
        // Absent, not null, on a list without filters.
        let sent = try JSONEncoder().encode(AssistantPageContext.list(.tasks, ["due": nil]))
        XCTAssertFalse(String(decoding: sent, as: UTF8.self).contains("filters"))
    }

    /// One taking, by the screen they are for, and nothing kept when there
    /// is nothing to filter by.
    func testFiltersAreTakenOnceByTheirOwnScreen() {
        let ask = ScreenAsk()
        ask.request(["due": "overdue", "moon": "full"], on: .tasks)
        XCTAssertNil(ask.take(for: .journal))
        XCTAssertEqual(ask.take(for: .tasks), ["due": "overdue"])
        XCTAssertNil(ask.take(for: .tasks))
        ask.request([:], on: .tasks)
        XCTAssertNil(ask.pending)
        ask.request(["crop": "wheat"], on: .journal)
        ask.reset()
        XCTAssertNil(ask.pending)
    }

    /// A filter the screen does not have is said, never dropped in silence.
    func testAFilterThePageDoesNotHaveIsSaid() {
        func target(_ destination: AssistantDestination, id: String? = nil,
                    _ params: [String: String]) -> AssistantScreenTarget {
            AssistantScreenTarget(destination: destination, label: "Страница", id: id, params: params)
        }
        XCTAssertFalse(ScreenAsk.leavesOut(target(.diary, ["recordType": "HARVEST", "crop": "wheat"])))
        XCTAssertTrue(ScreenAsk.leavesOut(target(.diary, ["recordStatus": "PLANNED"])))
        XCTAssertTrue(ScreenAsk.leavesOut(target(.costs, ["costCategory": "FUEL", "from": "2026-01-01"])))
        XCTAssertTrue(ScreenAsk.leavesOut(target(.exchange, ["side": "BUY"])))
        XCTAssertFalse(ScreenAsk.leavesOut(target(.diaryRecord, id: "e1", ["recordType": "HARVEST"])))
        XCTAssertFalse(ScreenAsk.leavesOut(target(.stock, [:])))
        XCTAssertFalse(ScreenAsk.leavesOut(target(.news, ["words": "субсидии"])))
    }

    func testTheDiaryIsFilteredByTheFarmsOwnCropSpelling() throws {
        let label = try XCTUnwrap(CommodityName.canonical("wheat"))
        let own = [JournalFilter.Crop(label: label, values: ["Пшеница", "wheat"])]
        let asked = ["recordType": "HARVEST", "crop": "wheat"]
        let filter = JournalFilter(asked: asked, crops: own)
        XCTAssertEqual(filter.type, .harvest)
        XCTAssertEqual(filter.crop, own.first)
        // No parcel has it: asked for all the same, and nothing is found.
        XCTAssertEqual(JournalFilter(asked: asked, crops: []).crop?.values, ["wheat"])
        // The farm's crops could not be read: "no records" would be a guess.
        XCTAssertNil(JournalFilter(asked: asked, crops: nil).crop)
        XCTAssertFalse(JournalFilter(asked: ["recordType": "MOON"], crops: own).isActive)
    }

    /// «Покажи пръсканията през ноември» (agri-saas #3897).
    func testTheDiaryOpensOnAPeriod() throws {
        var sofia = Calendar(identifier: .gregorian)
        sofia.timeZone = try XCTUnwrap(TimeZone(identifier: "Europe/Sofia"))
        let now = try XCTUnwrap(ISO8601DateFormatter().date(from: "2026-12-26T10:00:00Z"))
        func bounds(_ asked: [String: String]) -> [String?] {
            let filter = JournalFilter(asked: asked, crops: [], now: now, calendar: sofia)
            let (from, to) = filter.bounds(now: now, calendar: sofia)
            return [from, to].map { $0.map { ISO8601DateFormatter().string(from: $0) } }
        }
        XCTAssertEqual(bounds(["recordType": "INPUT_APPLICATION", "from": "2026-11-01", "to": "2026-11-30"]),
                       ["2026-10-31T22:00:00Z", "2026-11-30T21:59:59Z"])
        XCTAssertEqual(bounds(["from": "2026-12-20"]), ["2026-12-19T22:00:00Z", "2026-12-26T21:59:59Z"])
        XCTAssertEqual(bounds(["to": "2026-11-30"]), ["1999-12-31T22:00:00Z", "2026-11-30T21:59:59Z"])
        XCTAssertEqual(bounds(["from": "2026-02-30"]), [nil, nil], "a day that is none asks for nothing")
        XCTAssertFalse(ScreenAsk.leavesOut(AssistantScreenTarget(destination: .diary, label: "Дневник", params: ["from": "2026-11-01"])))
    }

    func testThePricesOpenOnTheCrop() {
        defer { TrendsFocus.shared.reset() }
        let ask = ScreenAsk()
        ask.request(["crop": "barley"], on: .trends)
        XCTAssertEqual(TrendsFocus.shared.take(), .barley)
        XCTAssertNil(ask.pending, "nothing is left waiting for a list")
        ask.request(["crop": "rapeseed"], on: .trends)
        XCTAssertNil(TrendsFocus.shared.pending)
    }

    func testTasksAreNarrowedAsOnTheWeb() throws {
        let now = Date()
        func task(_ status: String, dueIn days: Double?) throws -> WorkItemSummary {
            let due = days.map { "\"" + BgDate.isoInstant(now.addingTimeInterval($0 * 86_400)) + "\"" } ?? "null"
            let json = """
            {"id":"t1","title":"Задача","type":"FIELD_OPERATION","severity":"MEDIUM","status":"\(status)","dueAt":\(due)}
            """
            return try APIClientTestDecoder.decode(WorkItemSummary.self, from: json)
        }
        let overdue = TaskFilter(asked: ["due": "overdue"])
        XCTAssertTrue(overdue.includes(try task("OPEN", dueIn: -2), now: now))
        XCTAssertFalse(overdue.includes(try task("CLOSED", dueIn: -2), now: now))
        XCTAssertFalse(overdue.includes(try task("OPEN", dueIn: 2), now: now))
        XCTAssertFalse(overdue.includes(try task("OPEN", dueIn: nil), now: now))
        let soon = TaskFilter(asked: ["due": "next7d"])
        XCTAssertTrue(soon.includes(try task("OPEN", dueIn: 2), now: now))
        XCTAssertFalse(soon.includes(try task("OPEN", dueIn: 9), now: now))
        let blocked = TaskFilter(asked: ["taskStatus": "BLOCKED"])
        XCTAssertTrue(blocked.includes(try task("BLOCKED", dueIn: nil), now: now))
        XCTAssertFalse(blocked.includes(try task("OPEN", dueIn: nil), now: now))
        XCTAssertEqual(blocked.facts, ["Статус: Блокирана"])
        XCTAssertFalse(TaskFilter(asked: ["taskStatus": "MOON"]).isActive)
    }

    /// «Какво имаме за утре?» (agri-saas #4001): whole days, so a task due this
    /// morning is today's in the afternoon too.
    func testTodayAndTomorrowAreWholeDays() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "Europe/Sofia"))
        func at(_ year: Int, _ month: Int, _ day: Int, _ hour: Int) throws -> Date {
            try XCTUnwrap(calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour)))
        }
        func task(_ due: Date, _ status: String = "OPEN") throws -> WorkItemSummary {
            let json = """
            {"id":"t1","title":"Задача","type":"FIELD_OPERATION","severity":"MEDIUM","status":"\(status)","dueAt":"\(BgDate.isoInstant(due))"}
            """
            return try APIClientTestDecoder.decode(WorkItemSummary.self, from: json)
        }
        let now = try at(2026, 12, 31, 16)
        let today = TaskFilter(asked: ["due": "today"]), tomorrow = TaskFilter(asked: ["due": "tomorrow"])
        XCTAssertTrue(today.includes(try task(at(2026, 12, 31, 7)), now: now, calendar: calendar))
        XCTAssertFalse(today.includes(try task(at(2026, 12, 30, 23)), now: now, calendar: calendar))
        XCTAssertFalse(today.includes(try task(at(2026, 12, 31, 7), "CLOSED"), now: now, calendar: calendar))
        // Over the end of the year.
        XCTAssertTrue(tomorrow.includes(try task(at(2027, 1, 1, 0)), now: now, calendar: calendar))
        XCTAssertFalse(tomorrow.includes(try task(at(2026, 12, 31, 23)), now: now, calendar: calendar))
        XCTAssertFalse(tomorrow.includes(try task(at(2027, 1, 2, 0)), now: now, calendar: calendar))
        XCTAssertEqual(tomorrow.facts, ["Срок: Утре"])
    }

    private func source(_ path: String) throws -> String {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        return try String(contentsOf: root.appending(path: path), encoding: .utf8)
    }
}
