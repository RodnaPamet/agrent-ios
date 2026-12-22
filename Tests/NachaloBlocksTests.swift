import XCTest
@testable import Agrent

/// «Начало»'s blocks (#715, owner 2026-12-03): the default set and its
/// one-time reset, who sees «Разходи», when the news strip turns, «Ново от
/// МЗХ»'s payload, and the campaign the costs are cut to.
@MainActor
final class NachaloBlocksTests: XCTestCase {

    // MARK: - The set, and the one-time reset

    func testTheDefaultSetIsTheOwnersEightInHisOrder() {
        // P10.4's four joined the eight on 2026-12-21.
        XCTAssertEqual(DashboardBlock.defaultOrder,
                       [.news, .awaitingAnswer, .farmToday, .weather, .todayPrices, .grainPrice, .rainfall, .topThreads,
                        .costs, .mzhDocuments, .campaign, .tasks])
        XCTAssertEqual(Set(DashboardBlock.defaultOrder).count, DashboardBlock.defaultOrder.count, "a block twice")
        // The rest are off, and still offered in the picker.
        XCTAssertEqual(Set(DashboardBlock.allCases).subtracting(DashboardBlock.defaultOrder),
                       [.briefing, .journal, .taskTrend, .lowStock, .achievements])
    }

    /// A phone's own defaults, thrown away after the test.
    private func phone(saved blocks: [String]? = nil, flags: [String] = []) throws -> UserDefaults {
        let suite = "nachalo-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        addTeardownBlock { defaults.removePersistentDomain(forName: suite) }
        if let blocks { defaults.set(blocks, forKey: "dashboard.blocks") }
        for flag in flags { defaults.set(true, forKey: flag) }
        return defaults
    }

    /// The owner's choice: everyone, once. A phone that went through the
    /// revamp (#671) and «В страната» (#635), with its own arrangement since,
    /// is moved onto the set.
    func testASavedArrangementIsMovedOntoTheSetOnce() throws {
        let defaults = try phone(saved: ["weather", "rainfall", "grainPrice", "journal"],
                                 flags: ["dashboard.revamped2026", "dashboard.campaignOffered"])
        let first = DashboardPreferences(defaults: defaults)
        XCTAssertEqual(first.blocks, DashboardBlock.defaultOrder)
        XCTAssertTrue(defaults.bool(forKey: DashboardPreferences.nachaloSetKey))
        XCTAssertEqual(defaults.stringArray(forKey: "dashboard.blocks"), DashboardBlock.defaultOrder.map(\.rawValue),
                       "the reset is written, not only shown")

        // From now on the arrangement is the person's: off, moved, kept.
        first.toggle(.mzhDocuments)
        first.move(from: [0], to: 3)
        let theirs: [DashboardBlock] = [.awaitingAnswer, .farmToday, .news, .weather, .todayPrices, .grainPrice,
                                        .rainfall, .topThreads, .costs, .campaign, .tasks]
        XCTAssertEqual(first.blocks, theirs)
        XCTAssertEqual(DashboardPreferences(defaults: defaults).blocks, theirs, "reset again at the next launch")
        XCTAssertEqual(DashboardPreferences(defaults: defaults).blocks, theirs)
    }

    /// Prices above the rainfall (owner, 2026-12-21), ONCE on a saved
    /// arrangement: only the two trade places, the rest stays the person's,
    /// and a later choice to put the rainfall first again is kept.
    func testPricesMoveAboveTheRainfallOnceOnASavedArrangement() throws {
        let saved = ["tasks", "weather", "rainfall", "costs", "grainPrice", "news"]
        let defaults = try phone(saved: saved,
                                 flags: [DashboardPreferences.nachaloSetKey, DashboardPreferences.homeBlocksKey])
        let first = DashboardPreferences(defaults: defaults)
        XCTAssertEqual(first.blocks, [.tasks, .weather, .grainPrice, .rainfall, .costs, .news])
        XCTAssertEqual(defaults.stringArray(forKey: "dashboard.blocks"),
                       ["tasks", "weather", "grainPrice", "rainfall", "costs", "news"], "written, not only shown")
        // The person puts the rainfall back on top: kept from now on.
        first.move(from: [3], to: 2)
        XCTAssertEqual(first.blocks, [.tasks, .weather, .rainfall, .grainPrice, .costs, .news])
        XCTAssertEqual(DashboardPreferences(defaults: defaults).blocks, [.tasks, .weather, .rainfall, .grainPrice, .costs, .news])
    }

    func testPricesAlreadyAboveOrAbsentAreLeftAlone() {
        XCTAssertEqual(DashboardPreferences.pricesAboveRainfall([.grainPrice, .news, .rainfall]), [.grainPrice, .news, .rainfall])
        XCTAssertEqual(DashboardPreferences.pricesAboveRainfall([.rainfall, .news]), [.rainfall, .news])
        XCTAssertEqual(DashboardPreferences.pricesAboveRainfall([.news, .grainPrice]), [.news, .grainPrice])
        // Positive control: the case it exists for.
        XCTAssertEqual(DashboardPreferences.pricesAboveRainfall([.rainfall, .news, .grainPrice]), [.grainPrice, .rainfall, .news])
    }

    /// The old Табло's blocks are replaced, not added to: the owner chose a
    /// reset over a merge.
    func testAnArrangementOfTheOldTabloIsReplacedNotMerged() throws {
        let defaults = try phone(saved: ["briefing", "journal", "taskTrend", "somethingRemovedLater"])
        XCTAssertEqual(DashboardPreferences(defaults: defaults).blocks, DashboardBlock.defaultOrder)
    }

    /// A phone with nothing saved starts from the set, and what the person
    /// then makes is never taken for an arrangement from before it.
    func testAFreshPhoneStartsFromTheSetAndKeepsWhatItMakes() throws {
        let defaults = try phone()
        let first = DashboardPreferences(defaults: defaults)
        XCTAssertEqual(first.blocks, DashboardBlock.defaultOrder)
        XCTAssertTrue(defaults.bool(forKey: DashboardPreferences.nachaloSetKey))
        for block in DashboardBlock.defaultOrder where block != .tasks { first.toggle(block) }
        first.toggle(.journal)
        XCTAssertEqual(DashboardPreferences(defaults: defaults).blocks, [.tasks, .journal])
    }

    /// Sign-out forgets the person's arrangement, not the reset: the next
    /// person starts from the set, and is not reset again.
    func testSignOutLeavesTheNextPersonOnTheSet() throws {
        let defaults = try phone(saved: ["journal"])
        let prefs = DashboardPreferences(defaults: defaults)
        prefs.toggle(.journal)
        prefs.reset()
        XCTAssertEqual(prefs.blocks, DashboardBlock.defaultOrder)
        XCTAssertTrue(defaults.bool(forKey: DashboardPreferences.nachaloSetKey))
        XCTAssertNil(defaults.stringArray(forKey: "dashboard.blocks"))
    }

    // MARK: - P10.4's four, added once (owner ruling 2026-12-21)

    /// Each goes where the default has it relative to what the person kept;
    /// the rest of their order is theirs, and a later removal is kept.
    func testTheHomeBlocksAreAddedOnceToASavedArrangement() throws {
        let saved = ["tasks", "news", "weather", "grainPrice", "rainfall", "costs"]
        let defaults = try phone(saved: saved,
                                 flags: [DashboardPreferences.nachaloSetKey, DashboardPreferences.pricesAboveRainfallKey])
        let first = DashboardPreferences(defaults: defaults)
        let expected: [DashboardBlock] = [.tasks, .news, .awaitingAnswer, .farmToday, .weather, .todayPrices,
                                          .grainPrice, .rainfall, .topThreads, .costs]
        XCTAssertEqual(first.blocks, expected)
        XCTAssertEqual(defaults.stringArray(forKey: "dashboard.blocks"), expected.map(\.rawValue),
                       "written, not only shown")
        XCTAssertTrue(defaults.bool(forKey: DashboardPreferences.homeBlocksKey))
        first.toggle(.topThreads)
        XCTAssertFalse(DashboardPreferences(defaults: defaults).isOn(.topThreads), "added back at the next launch")
    }

    func testTheHomeBlocksGoFirstWithNoAnchorAndAreNeverDoubled() {
        XCTAssertEqual(DashboardPreferences.withHomeBlocks([.journal]),
                       [.awaitingAnswer, .farmToday, .todayPrices, .topThreads, .journal])
        let all = DashboardPreferences.withHomeBlocks([.topThreads, .news])
        XCTAssertEqual(all, [.topThreads, .news, .awaitingAnswer, .farmToday, .todayPrices])
        XCTAssertEqual(DashboardPreferences.withHomeBlocks(DashboardBlock.defaultOrder), DashboardBlock.defaultOrder)
    }

    // MARK: - «Разходи» is «Калкулатор»'s to show

    func testCostsAreForThoseTheCalculatorIsOfferedTo() {
        let everyone = Set(AppSurface.allCases)
        let mechanisator = Set(AppSurface.allCases.filter(\.isOperatorAllowed))
        XCTAssertFalse(mechanisator.contains(.calculator), "positive control: «Калкулатор» is not a mechanisator's")
        XCTAssertEqual(DashboardBlock.costs.surface, .calculator)
        XCTAssertTrue(DashboardBlock.costs.isPermitted(in: everyone))
        XCTAssertFalse(DashboardBlock.costs.isPermitted(in: mechanisator))
        // The strip is «Новини»'s feed, under that screen's rule.
        XCTAssertFalse(DashboardBlock.news.isPermitted(in: mechanisator))
        // Nothing else on «Начало» asks: its blocks are the farm's or the
        // country's, read under «Начало»'s own rule.
        for block in DashboardBlock.allCases where block != .costs && block != .news {
            XCTAssertNil(block.surface, "\(block)")
            XCTAssertTrue(block.isPermitted(in: mechanisator), "\(block)")
        }
    }

    /// A farm without GRAIN is told so under the title, as for the other
    /// mapped modules, rather than meeting the server's refusal on the
    /// screen the app opens on; and the payload that says so is read
    /// whenever «Разходи» is on, whatever else is.
    func testAFarmWithoutGrainIsToldItIsNotIncluded() throws {
        XCTAssertEqual(DashboardBlock.costs.gatingModule, "GRAIN")
        XCTAssertEqual(DashboardBlock.journal.gatingModule, "JOURNAL", "positive control: the mapping is read")
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Agrent/Dashboard/DashboardStore.swift")
        let source = try String(contentsOf: url, encoding: .utf8)
        let load = try XCTUnwrap(source.range(of: "private func loadAg(if wanted: Set<DashboardBlock>"),
                                 "positive control: the ag payload's loader")
        let body = String(source[load.upperBound...].prefix(200))
        XCTAssertTrue(body.contains(".achievements, .costs]"), body)
    }

    /// Skipped, not shown empty: what the person sees leaves the block out,
    /// what is stored keeps it, as the bar keeps a screen a role lost.
    func testABlockThePersonMayNotSeeIsSkippedAndKept() {
        let mechanisator = Set(AppSurface.allCases.filter(\.isOperatorAllowed))
        let prefs = DashboardPreferences.ephemeral(blocks: DashboardBlock.defaultOrder)
        XCTAssertEqual(prefs.shown(in: Set(AppSurface.allCases)), DashboardBlock.defaultOrder)
        XCTAssertEqual(prefs.shown(in: mechanisator), [.weather, .grainPrice, .rainfall, .mzhDocuments, .campaign, .tasks])
        XCTAssertTrue(prefs.isOn(.costs))
    }

    /// The gate reads the bar's own answer: the role `/me` gave decides.
    func testTheGateIsTheBarsOwnPermission() {
        let bar = BottomTabsStore.shared
        let saved = (order: bar.storedForTesting, isOperator: bar.isOperator)
        defer { bar.adopt(saved.order, isOperator: saved.isOperator) }
        bar.adopt(nil, isOperator: false)
        XCTAssertTrue(DashboardBlock.costs.isPermitted(in: bar.permitted))
        bar.adopt(nil, isOperator: true)
        XCTAssertFalse(DashboardBlock.costs.isPermitted(in: bar.permitted))
    }

    /// The picker shows only what the person sees, so a drag's offsets are
    /// into that; a hidden block keeps its place in the store, after them.
    func testADragAmongTheShownKeepsAHiddenBlock() {
        let mechanisator = Set(AppSurface.allCases.filter(\.isOperatorAllowed))
        let prefs = DashboardPreferences.ephemeral(blocks: [.news, .weather, .costs, .tasks])
        let shown = prefs.shown(in: mechanisator)
        XCTAssertEqual(shown, [.weather, .tasks])
        prefs.move(from: [1], to: 0, among: shown)
        XCTAssertEqual(prefs.blocks, [.tasks, .weather, .news, .costs])
        // With nothing hidden it is the plain move.
        let all = DashboardPreferences.ephemeral(blocks: [.news, .weather, .costs])
        all.move(from: [2], to: 0, among: all.shown(in: Set(AppSurface.allCases)))
        XCTAssertEqual(all.blocks, [.costs, .news, .weather])
    }

    // MARK: - The news strip

    /// The owner's rule: it moves by itself only with neither Reduce Motion
    /// nor VoiceOver on.
    func testTheStripTurnsOnlyWithoutReduceMotionOrVoiceOver() {
        XCTAssertTrue(NewsStripRules.rotates(reduceMotion: false, voiceOver: false))
        XCTAssertFalse(NewsStripRules.rotates(reduceMotion: true, voiceOver: false))
        XCTAssertFalse(NewsStripRules.rotates(reduceMotion: false, voiceOver: true))
        XCTAssertFalse(NewsStripRules.rotates(reduceMotion: true, voiceOver: true))
        XCTAssertFalse(NewsStripRules.rotates(reduceMotion: false, voiceOver: false, switchControl: true),
                       "Switch Control cannot choose a button that moves")
    }

    /// And the strip asks the rule with the two settings, every time it
    /// decides to count: read from the source, as there is no runtime hook
    /// for a SwiftUI environment value, with the positive control that the
    /// count is there to be stopped.
    func testTheStripIsWiredToTheTwoSettings() throws {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Agrent/Dashboard/NewsStrip.swift")
        let source = try String(contentsOf: url, encoding: .utf8)
        XCTAssertTrue(source.contains("@Environment(\\.accessibilityReduceMotion) private var reduceMotion"))
        XCTAssertTrue(source.contains("@Environment(\\.accessibilityVoiceOverEnabled) private var voiceOver"))
        XCTAssertTrue(source.contains("@Environment(\\.accessibilitySwitchControlEnabled) private var switchControl"))
        XCTAssertTrue(source.contains(
            "NewsStripRules.rotates(reduceMotion: reduceMotion, voiceOver: voiceOver, switchControl: switchControl)"))
        // The tape runs only when the rule says it may; otherwise the strip
        // stands still on one headline.
        let moving = try XCTUnwrap(source.range(of: "if rotates {"), "positive control: the strip decides")
        XCTAssertTrue(source[moving.upperBound...].prefix(200).contains("NewsTape(headlines: headlines, open: open)"))
        XCTAssertFalse(source.contains("NewsStripRules.interval"), "nothing turns the standing strip by the clock")
        XCTAssertFalse(source.contains("TimelineView"), "the tape is one animation, not redrawn every frame")
        // Standing still is on the NEWEST: back to the first when a setting
        // comes on mid-session, and when a refresh brings a newer one.
        let still = try XCTUnwrap(source.range(of: ".onChange(of: rotates) { _, now in"),
                                  "the strip does not go back to the newest when it stops turning")
        XCTAssertTrue(source[still.upperBound...].prefix(60).contains("if !now { index = 0 }"))
        let newer = try XCTUnwrap(source.range(of: ".onChange(of: headlines.first?.id) {"),
                                  "a newer headline does not replace the one standing still")
        XCTAssertTrue(source[newer.upperBound...].prefix(60).contains("if !rotates { index = 0 }"))
    }

    /// THE TAPE IS THE BAND (owner, 2026-12-06, #732): pinned over «Начало»,
    /// never one of its rows, and the blocks' titles are rows that scroll,
    /// so no header pins under it. Its glyph opens the person's topics.
    func testTheTapeIsTheBandAndItsGlyphOpensTheTopics() throws {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Agrent/Dashboard/DashboardView.swift")
        let source = try String(contentsOf: url, encoding: .utf8)
        let screen = try XCTUnwrap(source.components(separatedBy: "struct DashboardBlockPicker").first)
        XCTAssertTrue(screen.contains(".safeAreaInset(edge: .top, spacing: 0) { newsBand }"), "the tape is not pinned")
        XCTAssertTrue(screen.contains("preferences.blocks.filter { $0 != .news }"), "the tape is a row again")
        XCTAssertTrue(screen.contains("NewsStrip(headlines: headlines, openTopics: { newsTopicsOpen = true })"))
        XCTAssertTrue(screen.contains("NewsPreferencesView(store: store.news)"), "the glyph opens no topics")
        // A pinned header would stack under the band: no block title is one.
        XCTAssertTrue(screen.contains("BlockTitleRow(title: title, action: action)"), "positive control")
        XCTAssertFalse(screen.contains("Section(titled:"), "a block's title is a header again, and pins")
    }

    /// The tape (owner, 2026-12-03/04): one turn of headlines after another
    /// with « * » between them, wrapping in both directions, and enough turns
    /// side by side that it never shows a gap.
    func testTheTapeRunsAndRepeats() {
        XCTAssertEqual(NewsStripRules.separator, " * ")
        // A position on the tape comes back inside one turn, either way.
        XCTAssertEqual(NewsStripRules.wrapped(120, turn: 500), 120)
        XCTAssertEqual(NewsStripRules.wrapped(620, turn: 500), 120, "past the end of a turn")
        XCTAssertEqual(NewsStripRules.wrapped(-30, turn: 500), 470, "dragged back past the start")
        XCTAssertEqual(NewsStripRules.wrapped(50, turn: 0), 0, "nothing laid out yet")
        XCTAssertEqual(NewsStripRules.copies(turn: 500, strip: 350), 2)
        XCTAssertEqual(NewsStripRules.copies(turn: 100, strip: 350), 5, "short headlines are repeated across the strip")
        XCTAssertEqual(NewsStripRules.copies(turn: 0, strip: 350), 1)
        XCTAssertEqual(NewsStripRules.copies(turn: 100, strip: 1_000_000), NewsStripRules.maxCopies,
                       "a measure gone wrong never draws without end")
    }

    private func item(_ id: String, _ published: TimeInterval) -> NewsItem {
        NewsItem(id: id, source: "Примерен вестник", category: "market", title: "Заглавие \(id)", summary: nil,
                 url: "https://example.invalid/\(id)", imageUrl: nil,
                 publishedAt: Date(timeIntervalSince1970: published), tags: nil)
    }

    /// The newest first, whatever order the feed sent, the feed's order
    /// among equals; ten at most; and round again after the last.
    func testTheStripStartsOnTheNewestAndComesRound() {
        let items = [item("old", 100), item("new", 300), item("tieA", 200), item("tieB", 200)]
        XCTAssertEqual(NewsStripRules.headlines(items).map(\.id), ["new", "tieA", "tieB", "old"])
        let many = (0..<15).map { item("n\($0)", TimeInterval($0)) }
        XCTAssertEqual(NewsStripRules.headlines(many).count, NewsStripRules.count)
        XCTAssertEqual(NewsStripRules.headlines(many).first?.id, "n14")
        XCTAssertEqual(NewsStripRules.next(after: 0, of: 4), 1)
        XCTAssertEqual(NewsStripRules.next(after: 3, of: 4), 0)
        XCTAssertEqual(NewsStripRules.next(after: 0, of: 0), 0, "nothing to turn to")
        XCTAssertTrue(NewsStripRules.headlines([]).isEmpty)
    }

    // MARK: - «Ново от МЗХ»

    private func documents(_ json: String) async throws -> [MzhDocument] {
        try await MzhDocumentsAPI.decode(Data(json.utf8)).documents
    }

    /// A title or none; key points or none (agri-saas #3457). A stored
    /// `summary` is retired: decoded, never shown.
    func testADocumentWithAndWithoutItsKeyPointsAndTitle() async throws {
        let rows = try await documents("""
        {"documents":[
          {"id":"a","series":"technology-card","seriesLabel":"Технологична карта","title":"Карта за домати",
           "url":"https://example.invalid/a.pdf","firstSeenAt":"2026-11-18T05:10:03.000Z","summary":"Какво пише в нея.",
           "keyPoints":["Първо.","Второ.","Трето."]},
          {"id":"b","series":"operativen-analiz","seriesLabel":"Оперативен анализ","title":null,
           "url":"https://example.invalid/b.pdf","firstSeenAt":"2026-11-25T05:10:03Z","summary":null}
        ]}
        """)
        XCTAssertEqual(rows.map(\.id), ["a", "b"], "the server's order, newest first, is kept")
        // With a title: the title, the series under it, and the summary.
        XCTAssertEqual(rows[0].heading, "Карта за домати")
        XCTAssertEqual(rows[0].seriesLine, "Технологична карта")
        XCTAssertEqual(rows[0].keyPoints, ["Първо.", "Второ.", "Трето."])
        // Without: the series' name is the heading, not said twice, no summary.
        XCTAssertEqual(rows[1].heading, "Оперативен анализ")
        XCTAssertNil(rows[1].seriesLine)
        XCTAssertNil(rows[1].keyPoints)
        // Both instant spellings read.
        XCTAssertNotNil(rows[0].firstSeenAt)
        XCTAssertNotNil(rows[1].firstSeenAt)
        XCTAssertEqual(rows[0].link?.absoluteString, "https://example.invalid/a.pdf")
    }

    /// A blank title or summary is none; a malformed date costs the date,
    /// not the list; an unknown series is a name like any other.
    func testWhatIsBlankOrMalformedIsLeftOutNotFatal() async throws {
        let rows = try await documents("""
        {"documents":[{"id":"c","series":"new-series-later","seriesLabel":"Нова поредица","title":"  ",
          "url":"https://example.invalid/c","firstSeenAt":"вчера","summary":" ","keyPoints":[" ",""]}]}
        """)
        XCTAssertEqual(rows.first?.heading, "Нова поредица")
        XCTAssertNil(rows.first?.keyPoints, "blank points are none")
        XCTAssertNil(rows.first?.firstSeenAt)
        let none = try await documents(#"{"documents":[]}"#)
        XCTAssertTrue(none.isEmpty, "none new is a normal answer")
    }

    /// Only an https link with a host is handed to Safari.
    func testOnlyAnHttpsLinkOpens() async throws {
        func link(_ url: String) async throws -> URL? {
            try await documents("""
            {"documents":[{"id":"d","series":"s","seriesLabel":"С","title":"Т","url":"\(url)",
              "firstSeenAt":"2026-11-18T05:10:03.000Z","summary":null}]}
            """).first?.link
        }
        let opened = try await link("https://example.invalid/d.pdf")
        XCTAssertNotNil(opened, "positive control")
        let plain = try await link("http://example.invalid/d.pdf")
        XCTAssertNil(plain)
        let script = try await link("javascript:alert(1)")
        XCTAssertNil(script)
        let bare = try await link("https://")
        XCTAssertNil(bare)
    }

    /// «Начало» asks for the latest one, the page for the last hundred
    /// (owner, 2026-12-06, #734).
    func testTheRoutesAskForOneAndAHundred() {
        XCTAssertEqual(MzhDocumentsAPI.limit, 1, "the latest one on «Начало»")
        XCTAssertTrue(MzhDocumentsAPI.path.hasSuffix("/mzh/documents?limit=1"), MzhDocumentsAPI.path)
        XCTAssertEqual(MzhDocumentsAPI.pageLimit, 100, "the page: the last hundred")
        XCTAssertTrue(MzhDocumentsAPI.pagePath.hasSuffix("/mzh/documents?limit=100&archive=1"),
                      "the page asks for the back catalogue too (#737): \(MzhDocumentsAPI.pagePath)")
        XCTAssertFalse(MzhDocumentsAPI.path.contains("archive"), "«Начало» never shows the archive as news")
        XCTAssertTrue(MzhDocumentsAPI.path.hasPrefix(FarmPath.root), "a farm path")
        XCTAssertTrue(MzhDocumentsAPI.pagePath.hasPrefix(FarmPath.root), "a farm path")
    }

    /// The topics (agri-saas #3390) decode; an answer without them, or with
    /// an odd value, costs the topics and never the list.
    func testTopicsDecodeAndTheirAbsenceCostsNothing() async throws {
        let data = Data("""
        {"documents":[{"id":"a","series":"coupled-support","seriesLabel":"Обвързана подкрепа","title":"Т",
          "url":"https://example.invalid/a","firstSeenAt":"2026-12-01T05:00:00.000Z","summary":null,
          "topics":["subsidies"]},
          {"id":"b","series":"s","seriesLabel":"С","title":"Т","url":"https://example.invalid/b",
          "firstSeenAt":"2026-12-01T05:00:00.000Z","summary":null,"topics":"odd"}],
         "topics":[{"key":"subsidies","label":"Субсидии и плащания"}]}
        """.utf8)
        let read = try await MzhDocumentsAPI.decode(data)
        XCTAssertEqual(read.documents.map(\.topics), [["subsidies"], []])
        XCTAssertEqual(read.topics.map(\.label), ["Субсидии и плащания"])
        let old = try await MzhDocumentsAPI.decode(Data(#"{"documents":[]}"#.utf8))
        XCTAssertEqual(old.topics, [], "a server that does not tag yet")
    }

    /// A back-catalogue document (agri-saas #3398) decodes as one; a server
    /// before it sends no flag, which is a new document.
    func testTheBaselineFlagDecodes() async throws {
        func read(_ flag: String) async throws -> Bool? {
            try await MzhDocumentsAPI.decode(Data("""
            {"documents":[{"id":"a","series":"s","seriesLabel":"С","title":"Т","url":"https://example.invalid/a",
              "firstSeenAt":"2026-11-18T05:00:00.000Z","summary":null\(flag)}]}
            """.utf8)).documents.first?.baseline
        }
        let archived = try await read(#","baseline":true"#)
        XCTAssertEqual(archived, true)
        let fresh = try await read(#","baseline":false"#)
        XCTAssertEqual(fresh, false, "positive control")
        let before = try await read("")
        XCTAssertEqual(before, false, "no flag: a new document")
    }

    /// The page narrows by topic and by the search's words, in the server's
    /// order; nothing chosen and nothing typed is everything.
    func testThePageNarrowsByTopicAndWords() {
        func doc(_ id: String, title: String, summary: String? = nil, points: [String]? = nil,
                 topics: [String] = []) -> MzhDocument {
            MzhDocument(id: id, series: "s", seriesLabel: "Технологична карта", title: title,
                        url: "https://example.invalid/\(id)", firstSeenAtRaw: "2026-12-01", summary: summary,
                        keyPoints: points, topics: topics)
        }
        let all = [doc("a", title: "Плащания по СЕПП", topics: ["subsidies"]),
                   doc("b", title: "Пшеница", points: ["Срокове за СЕИТБА."], topics: ["technology"]),
                   doc("c", title: "Наредба 3", topics: ["legislation", "subsidies"])]
        XCTAssertEqual(MzhPageRules.shown(all, query: "", topic: nil).map(\.id), ["a", "b", "c"])
        XCTAssertEqual(MzhPageRules.shown(all, query: "", topic: "subsidies").map(\.id), ["a", "c"])
        XCTAssertEqual(MzhPageRules.shown(all, query: "сеитба", topic: nil).map(\.id), ["b"], "the key points, any case")
        // The retired summary is not searched: it is never shown (#3457).
        let old = [doc("d", title: "Ечемик", summary: "Срокове за СЕИТБА")]
        XCTAssertEqual(MzhPageRules.shown(old, query: "сеитба", topic: nil), [])
        XCTAssertEqual(MzhPageRules.shown(all, query: "технологична", topic: nil).count, 3, "the series")
        XCTAssertEqual(MzhPageRules.shown(all, query: "наредба", topic: "technology"), [], "both must hold")
        XCTAssertEqual(MzhPageRules.shown(all, query: "  ", topic: nil).count, 3, "blank is nothing typed")
    }

    // MARK: - «В страната» opens МЗХ's bulletin (#733)

    func testTheCampaignOpensItsBulletin() async throws {
        func read(_ url: String?) async throws -> CampaignProgress? {
            let field = url.map { #","sourceUrl":"\#($0)""# } ?? ""
            let json = #"{"progress":{"asOf":"2026-11-05","bulletinDate":"2026-11-05""# + field
                + #","harvest":[],"sowing":[]}}"#
            return try await CampaignProgressAPI.decode(Data(json.utf8)).progress
        }
        let opened = try await read("https://example.invalid/bulletin.pdf")
        XCTAssertEqual(opened?.source?.absoluteString, "https://example.invalid/bulletin.pdf")
        let plain = try await read("http://example.invalid/bulletin.pdf")
        XCTAssertNil(plain?.source, "only https opens")
        let none = try await read(nil)
        XCTAssertNotNil(none, "a payload without the link keeps the block")
        XCTAssertNil(none?.source)
    }

    // MARK: - «Разходи»: the campaign, 1 October to 30 September

    private func sofia(_ year: Int, _ month: Int, _ day: Int, _ hour: Int, _ minute: Int) throws -> Date {
        try XCTUnwrap(FarmRecordAPI.farmCalendar.date(
            from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute)))
    }

    func testTheCampaignTurnsOnTheFirstOfOctober() throws {
        XCTAssertEqual(FarmRecordAPI.Campaign.containing(try sofia(2026, 9, 30, 23, 59)).startYear, 2025)
        XCTAssertEqual(FarmRecordAPI.Campaign.containing(try sofia(2026, 10, 1, 0, 0)).startYear, 2026)
        // The summary's months, by the same rule.
        XCTAssertEqual(FarmRecordAPI.Campaign.of(month: "2026-09")?.startYear, 2025)
        XCTAssertEqual(FarmRecordAPI.Campaign.of(month: "2026-10")?.startYear, 2026)
        XCTAssertEqual(FarmRecordAPI.Campaign.of(month: "2027-01")?.startYear, 2026)
        XCTAssertEqual(FarmRecordAPI.Campaign.of(month: "2027-09")?.startYear, 2026)
        XCTAssertEqual(FarmRecordAPI.Campaign.of(month: "2027-10")?.startYear, 2027)
        for bad in ["2026-13", "2026-00", "2026-1", "202610", "2026-10-01", "", "двадесет-10"] {
            XCTAssertNil(FarmRecordAPI.Campaign.of(month: bad), bad)
        }
    }

    private func month(_ category: CostCategory, _ month: String, _ currency: String,
                       _ minor: Int, count: Int = 1) -> CostSummary.TypeMonthTotal {
        CostSummary.TypeMonthTotal(category: category, month: month, currency: currency, totalMinor: minor, count: count)
    }

    /// A summary over three campaigns: the costs of 2026–2027 only, to the
    /// cent, EUR in one total whatever its spelling, lev apart.
    private var acrossCampaigns: CostSummary {
        let months = [
            month(.fertilizer, "2026-09", "EUR", 311_346),   // 2025–2026: the day before
            month(.fertilizer, "2026-10", "EUR", 177_912),   // the first month
            month(.pesticide, "2026-11", "EURO", 64_050),    // EUR, spelled as typed once
            month(.seed, "2026-12", "BGN", 20_000),          // lev: kept apart
            month(.seed, "2027-09", "EUR", 1_000),           // the last month
            month(.fuel, "2027-10", "EUR", 5_000),           // 2027–2028: the day after
        ]
        return CostSummary(byType: [], byTypeAndMonth: months)
    }

    func testTheCostsAreCutToTheCampaignToTheCent() {
        let costs = CampaignCosts(summary: acrossCampaigns, areaDca: 120, campaign: .init(startYear: 2026))
        XCTAssertEqual(costs.euro.minor, 177_912 + 64_050 + 1_000)
        XCTAssertEqual(costs.breakdown.count, 4, "four costs in the campaign, the lev one counted")
        XCTAssertEqual(costs.breakdown.otherCurrencies, ["BGN"])
        XCTAssertEqual(try XCTUnwrap(costs.perDca), 2429.62 / 120, accuracy: 1e-9)
        // The graphs: EUR only, the campaign's months only, biggest type first.
        XCTAssertEqual(Set(costs.breakdown.months.map(\.month)).count, 3)
        XCTAssertEqual(costs.typeBars.map(\.category), [.fertilizer, .pesticide, .seed])
        // In cents: a bar's amount is a Double made from a Decimal, and
        // 1 779,12 is not one exactly.
        XCTAssertEqual(costs.typeBars.map { Int(($0.amount * 100).rounded()) }, [177_912, 64_050, 1_000])
        XCTAssertFalse(costs.isEmpty)
        // The campaigns either side see their own.
        XCTAssertEqual(CampaignCosts(summary: acrossCampaigns, areaDca: nil, campaign: .init(startYear: 2025)).euro.minor,
                       311_346)
        XCTAssertEqual(CampaignCosts(summary: acrossCampaigns, areaDca: nil, campaign: .init(startYear: 2027)).euro.minor,
                       5_000)
    }

    /// The server's per-type totals cover every day; the campaign's are
    /// summed again from its months, per currency as written.
    func testTheCampaignsTypesAreSummedFromItsMonths() {
        let cut = CostSummary(byType: [.init(category: .fertilizer, currency: "EUR", totalMinor: 999_999, count: 9)],
                              byTypeAndMonth: [month(.fertilizer, "2026-10", "EUR", 100, count: 2),
                                               month(.fertilizer, "2026-11", "EUR", 50, count: 1),
                                               month(.fertilizer, "2026-11", "BGN", 70, count: 1),
                                               month(.fertilizer, "2026-09", "EUR", 7, count: 1)])
            .within(.init(startYear: 2026))
        XCTAssertEqual(cut.byTypeAndMonth.count, 3)
        XCTAssertEqual(cut.byType.map(\.currency), ["EUR", "BGN"])
        XCTAssertEqual(cut.byType.map(\.totalMinor), [150, 70])
        XCTAssertEqual(cut.byType.map(\.count), [3, 1])
    }

    /// No land, no figure per дка, and the block says why; land not yet
    /// known, nothing said at all.
    func testNoLandMeansNoFigurePerDcaAndSaysWhy() {
        let none = CampaignCosts(summary: acrossCampaigns, areaDca: 0, campaign: .init(startYear: 2026))
        XCTAssertNil(none.perDca)
        XCTAssertTrue(none.hasNoLand)
        let unknown = CampaignCosts(summary: acrossCampaigns, areaDca: nil, campaign: .init(startYear: 2026))
        XCTAssertNil(unknown.perDca)
        XCTAssertFalse(unknown.hasNoLand)
    }

    func testACampaignWithNothingRecordedIsEmpty() {
        let costs = CampaignCosts(summary: acrossCampaigns, areaDca: 50, campaign: .init(startYear: 2030))
        XCTAssertTrue(costs.isEmpty)
        XCTAssertEqual(costs.euro.minor, 0)
        XCTAssertEqual(costs.perDca, 0)
    }

    /// The month graph spans the whole campaign, October to the October after.
    func testTheGraphSpansTheCampaign() throws {
        let costs = CampaignCosts(summary: acrossCampaigns, areaDca: nil, campaign: .init(startYear: 2026))
        let span = try XCTUnwrap(costs.months(in: FarmRecordAPI.farmCalendar))
        XCTAssertEqual(span.lowerBound, try sofia(2026, 10, 1, 0, 0))
        XCTAssertEqual(span.upperBound, try sofia(2027, 10, 1, 0, 0))
    }

    // MARK: - «Обобщи» (owner, 2026-12-08, agri-saas #3457)

    func testTheKeyPointsAnswerReads() throws {
        let ok = try JSONDecoder().decode(MzhKeyPoints.self, from: Data(#"{"state":"ok","points":["Едно.","Две.","Три."]}"#.utf8))
        XCTAssertEqual(ok, MzhKeyPoints(state: .ok, points: ["Едно.", "Две.", "Три."]))
        // «ok» with nothing to show, or a state this build does not know, is
        // «not available now» — never «nothing to say».
        let empty = try JSONDecoder().decode(MzhKeyPoints.self, from: Data(#"{"state":"ok","points":[]}"#.utf8))
        XCTAssertEqual(empty.state, .unavailable)
        let later = try JSONDecoder().decode(MzhKeyPoints.self, from: Data(#"{"state":"queued"}"#.utf8))
        XCTAssertEqual(later.state, .unavailable)
    }

    func testWhatTheButtonShowsForEachAnswer() {
        XCTAssertEqual(MzhKeyPointsRules.phase(after: .success(MzhKeyPoints(state: .ok, points: ["Едно."]))),
                       .shown(["Едно."]))
        XCTAssertEqual(MzhKeyPointsRules.phase(after: .success(MzhKeyPoints(state: .unreadable))),
                       .failed(MzhWords.unreadable))
        XCTAssertEqual(MzhKeyPointsRules.phase(after: .success(MzhKeyPoints(state: .unavailable))),
                       .failed(MzhWords.unavailable))
        XCTAssertEqual(MzhKeyPointsRules.phase(after: .failure(URLError(.notConnectedToInternet))),
                       .failed(UserMessage.text(for: URLError(.notConnectedToInternet))))
    }

    func testTheKeyPointsPathIsTheFarmsAndEscapesTheID() {
        XCTAssertTrue(MzhDocumentsAPI.keyPointsPath("doc 1").hasSuffix("/mzh/documents/doc%201/key-points"))
    }

    // MARK: - The words

    func testTheWordsArePlainBulgarian() {
        XCTAssertEqual(MzhWords.summaryLabel, "Обобщение от ИИ — проверете в документа")
        XCTAssertEqual(CampaignCostsWords.perDca(20.19), "20,19 EUR на дка")
        XCTAssertEqual(CampaignCostsWords.empty(.init(startYear: 2026)), "Няма разходи за кампания 2026–2027.")
        XCTAssertEqual(CampaignCostsWords.without(["BGN"]), "Без разходите в BGN.")
        XCTAssertNil(CampaignCostsWords.without([]))
        let said = [
            MzhWords.title, MzhWords.summaryLabel, MzhWords.empty, MzhWords.opens,
            MzhWords.summarise, MzhWords.summarising, MzhWords.unreadable, MzhWords.unavailable,
            MzhWords.failed("Няма интернет връзка."), CampaignCostsWords.noLand,
            CampaignCostsWords.empty(.init(startYear: 2026)), NewsStripWords.next,
        ] + [DashboardBlock.news, .costs, .mzhDocuments].map(\.label)
        for text in said {
            XCTAssertNil(text.range(of: "[ыэё]|ь(?!о)", options: .regularExpression), text)
            XCTAssertNil(text.range(of: "[A-Za-z]{4,}", options: .regularExpression), "English on screen: \(text)")
        }
        XCTAssertEqual(MzhWords.failed("Няма интернет връзка."),
                       "Документите от МЗХ не се заредиха. Няма интернет връзка.")
    }
}
