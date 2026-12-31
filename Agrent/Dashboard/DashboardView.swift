import Charts
import SwiftUI

/// «Дом» — the blocks this farmer chose, in the order they chose. The
/// app's first tab and the screen it opens on (owner, 2026-12-03, #714);
/// «Табло» until then, and still on the web.
///
/// ── An empty block is not drawn at all ──
///
/// The owner's instruction, and the contract makes it the only honest option:
/// `enabledModules` uses ABSENCE, so a gated tenant receives empty arrays
/// rather than missing keys, and nothing in the payload distinguishes "you do
/// not have this module" from "nothing is recorded yet". «Няма записи» under a
/// heading would tell a farmer his data is missing when the feature simply is
/// not his. So a block with nothing to say renders nothing, and the picker is
/// where you learn a block exists.
struct DashboardView: View {
    @State private var store = DashboardStore()
    @State private var preferences = DashboardPreferences.shared
    @State private var editing = false
    /// The notifications card's one state, shared with «Задачи» (#714).
    @State private var permission = PushPermission.shared
    /// What this person may open, which decides the blocks they may see
    /// (`DashboardBlock.isPermitted`) — read on every draw, as the bar is.
    @State private var tabs = BottomTabsStore.shared
    /// The weather page, opened from the weather block on its place.
    @State private var weatherOpen = false
    /// The news topics, from the tape's glyph (#732).
    @State private var newsTopicsOpen = false
    /// «Ново от МЗХ»'s own page, from its title (#734).
    @State private var mzhOpen = false
    /// The page outside the app «Известия»'s row opened, while it is open.
    @State private var noticePage: InAppPage?
    /// The field briefing is the AI provider's (#852): asked from its block.
    @State private var aiConsent = AIConsent.shared
    @State private var askingAIConsent = false
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.openURL) private var openURL
    @Environment(AppRouter.self) private var router: AppRouter?

    var body: some View {
        RoutedStack {
            List {
                // The ask for notifications, as at the top of «Задачи»
                // (owner, 2026-12-03, #714): this is the screen the app opens
                // on, and «Задачи» is in the menu now, where most people would
                // never meet the card. One state for both: answered or closed
                // on either, it is gone from both.
                if permission.showsCard {
                    PushInviteRow()
                        .cardRow()
                }
                // Asked once per farm, as the web's dashboard asks (#2782);
                // whether at all is the server's answer, never decided here.
                if store.profilePrompt {
                    PublicProfilePromptRow(notNow: { store.dismissProfilePrompt() })
                        .cardRow()
                        .onAppear { store.profilePromptShown() }
                }
                // «Новини» is not a row any more: it is the band pinned over
                // the list (#732), drawn by `newsBand`.
                ForEach(preferences.blocks.filter { $0 != .news }) { block in
                    content(for: block)
                }

                // The one thing always shown. Without it a farmer who turned
                // every block off, or whose every block is empty, gets a blank
                // screen with no way back — and the picker is in the toolbar,
                // which is exactly where somebody does not look when they think
                // the app is broken.
                if visibleBlockCount == 0 {
                    RefusalNote(
                        text: "Няма избрани блокове. Изберете какво да се показва.",
                        icon: "square.grid.2x2")
                        .pageRow()
                }
            }
            .listStyle(.plain)
            .pageBackground()
            // THE NEWS TAPE IS THE BAND AT THE TOP (owner, 2026-12-06, #732).
            // The band pinned over «Дом» used to be whichever block's
            // title the list had scrolled to — «Времето», «Валежи», «Цени»,
            // a plain List's headers stick. Now the tape is there, always,
            // and the blocks' titles are rows that scroll away with their
            // blocks (`blockSection`), so the two never stack.
            .safeAreaInset(edge: .top, spacing: 0) { newsBand }
            // A SMALL TITLE IN THE BAR, NOT A LARGE ONE (owner, 2026-12-20).
            // A large title over a list with a band inset at its top never
            // showed: iOS read the inset as the page already scrolled and
            // kept the title collapsed, so «Дом» appeared only on a pull
            // to refresh. The owner chose the band staying pinned over the
            // large title; the title keeps the bar's system face, as
            // «Земеделски дневник».
            .inlineTitle(AppSurface.dashboard.label)
            .appMenu()
            .toolbar {
                // «ЗАТВОРИ» IS NOT HERE ANY MORE, AND THAT IS NOT #108 AGAIN.
                //
                // #108 put one in this toolbar because Табло, opened from the
                // menu as a full-screen `List`, could not be dragged away —
                // the drag scrolls the rows. The button now comes from
                // `.appMenu()` above, and only when the menu presented this
                // screen (#119). Kept per screen it had two faults: as a tab
                // root it was a «Затвори» that did nothing, and the five
                // screens that were tab roots by default never grew one, so
                // Борса moved to the menu reopened #108 exactly.
                //
                // The history that still applies: the harness once noted
                // Табло had no dismiss and I treated it as a fact for the test
                // to cope with rather than a defect of the screen. From inside
                // a harness the two look identical.
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        editing = true
                    } label: {
                        Label("Избор на блокове", systemImage: "slider.horizontal.3")
                    }
                }
            }
            .sheet(isPresented: $editing) {
                DashboardBlockPicker(preferences: preferences, permitted: tabs.permitted) {
                    // A block turned on needs its data, and the store fetches
                    // only what is on screen — so a change of selection is a
                    // reason to load, not only to re-render.
                    Task { await store.load() }
                }
            }
            .sheet(isPresented: $newsTopicsOpen, onDismiss: { Task { await store.news.loadFeed() } }) {
                // The person's topics, as «Новини» edits them: the tape
                // shows the same feed, so a change shows on it at once.
                NewsPreferencesView(store: store.news)
            }
            .sheet(isPresented: $mzhOpen) {
                MzhDocumentsView()
            }
            .sheet(item: $noticePage) { InAppBrowser(url: $0.url).ignoresSafeArea() }
            .asksAIConsent(isPresented: $askingAIConsent) {
                Task { await store.loadBriefingAfterConsent() }
            }
            .sheet(isPresented: $weatherOpen) {
                HomeWeatherPage(store: store)
            }
            .refreshable { await PullToRefresh.bounded { await store.refresh() } }
            .task { await store.load() }
            // The overview's two answers (#852), on the List because it
            // always exists: the block itself draws NOTHING until the answer
            // is known, and a modifier on no view never runs (#428). A cold
            // launch reads «Дом» before `/me` has said, so the load skips the
            // overview; this reads the answer, and the overview follows it.
            .task { await aiConsent.refreshIfUnknown() }
            .onChange(of: aiConsent.farmDataOn) { _, on in
                if on { Task { await store.loadBriefingAfterConsent() } }
            }
            // Said, not only shown: the line appears under a button the
            // VoiceOver focus has already left. Cleared on leaving, as the
            // failure is shared with Профил.
            .onChange(of: aiConsent.failure) { _, failure in
                if !askingAIConsent, let failure { AccessibilityNotification.Announcement(failure).post() }
            }
            .onDisappear { aiConsent.clearFailure() }
            // Where iOS stands on notifications, for the card — again on a
            // return, as the person may have been to Settings (#272).
            .task { await permission.refresh() }
            .onChange(of: scenePhase) { _, phase in
                guard phase == .active else { return }
                Task { await permission.refresh() }
                Task { await store.returned() }
            }
            // The weather is for where the phone is, rounded to ~5 km
            // (#671): locate while «Дом» is open, and redraw when the
            // first fix arrives after the farm's weather was shown.
            .onAppear { WeatherPlace.startLocating() }
            .onDisappear { WeatherPlace.stopLocating() }
            .onChange(of: DeviceLocation.shared.position) {
                Task { await store.placeMayHaveChanged() }
            }
        }
    }

    /// How many blocks will actually draw something. Counted from the same
    /// predicates the blocks use, so the empty-state note cannot disagree with
    /// the screen.
    private var visibleBlockCount: Int {
        preferences.shown(in: tabs.permitted).count { hasContent($0) }
    }

    // MARK: - Where a block leads (owner, 2026-12-03: everything opens something)

    /// A screen this person may open, as a block's action; nil when they may
    /// not, so the block stays plain rather than offering a dead link.
    private func opening(_ surface: AppSurface) -> (() -> Void)? {
        guard tabs.permitted.contains(surface), let router else { return nil }
        return { router.open(surface: surface) }
    }

    /// The weather sheet, when there is a place to show it for.
    private var openWeather: (() -> Void)? {
        store.place == nil ? nil : { weatherOpen = true }
    }

    /// «Тенденции» on a tile's crop (`TrendsFocus`), when this person may
    /// open «Тенденции».
    private var openTrends: ((ChartableCommodity) -> Void)? {
        guard let open = opening(.trends) else { return nil }
        return { commodity in
            TrendsFocus.shared.request(commodity)
            open()
        }
    }

    /// A route on top of its screen, as a link or a notification opens it.
    private func open(_ route: AppRoute) {
        router?.open(route)
    }

    /// A block's section: its title, as the section's FIRST ROW, opens
    /// `action` when there is one.
    ///
    /// A ROW, NOT A HEADER (#732). A plain List pins its headers, and the
    /// pinned title was the band at the top of «Дом»; the band is the news
    /// tape now. A title in the header would pin under the tape, two bands
    /// where the owner asked for one.
    @ViewBuilder
    private func blockSection<Body: View>(
        _ title: String, opens action: (() -> Void)?, places: WeatherPlacePicker.Choices? = nil,
        @ViewBuilder content: () -> Body
    ) -> some View {
        Section {
            BlockTitleRow(title: title, action: action, places: places)
                .listRowSeparator(.hidden)
                .pageRow()
            content()
        }
    }

    /// A block that is empty BECAUSE THE FARM DOES NOT HAVE THE MODULE.
    ///
    /// Returns the sentence to show, or nil when there is nothing honest to
    /// say. Two conditions, both required: the block must have a gating module
    /// this app is confident about (see `DashboardBlock.gatingModule`), and the
    /// payload must have arrived — `enabledModules` cannot be consulted before
    /// it loads, and guessing while loading would flash "not enabled" at
    /// somebody who has it.
    ///
    /// ── Why this replaced hiding ──
    ///
    /// Hiding was right while "gated" and "no data" were indistinguishable:
    /// «Няма записи» under a heading tells a farmer his data is missing when
    /// the feature simply is not his. The module enum makes the distinction
    /// readable, and the owner chose to say it — because hiding is also how a
    /// farm concludes a feature does not exist and stops asking for it.
    private func disabledNote(for block: DashboardBlock) -> String? {
        guard let module = block.gatingModule,
              let payload = store.ag.value,
              !payload.isEnabled(module)
        else { return nil }
        return "Не е включено за това стопанство."
    }

    private func hasContent(_ block: DashboardBlock) -> Bool {
        // A block that can EXPLAIN its emptiness has something to show.
        if disabledNote(for: block) != nil { return true }
        return hasData(block)
    }

    private func hasData(_ block: DashboardBlock) -> Bool {
        switch block {
        // A strip with nothing to turn through is no strip: no feed, or a
        // feed that failed, leaves the top of the screen to the next block.
        case .news: !store.headlines.isEmpty
        // Said when it failed (a farm without the module hears why, as on
        // «Калкулатор»), and when the campaign has nothing yet.
        case .costs: store.costs.summary.value != nil || store.costs.summary.isFailed
        // Always says something once read: the documents, that there are
        // none, or that they did not load.
        case .mzhDocuments: store.mzh.value != nil || store.mzh.isFailed
        // The same: the newest, that there are none, or why they did not load.
        case .notices: store.notifications.newest != .loading
        case .briefing: aiConsent.needsConsent || Self.asksBriefingFarmData(aiConsent)
            || store.briefing.value != nil || store.briefing.isFailed
        // From the moment it is asked for, so choosing a place does not
        // take the block, and the dropdown with it, off the screen.
        case .weather: store.place != nil || store.weather.isFailed
        case .windByHour, .rainByHour: store.weather.isFailed ? leadsWeather(block) : store.place != nil
        case .rainByDay: store.place != nil || (store.weather.isFailed && leadsWeather(block))
        case .grainPrice: !store.cropTiles.isEmpty
        // Nothing to say until МЗХ's bulletin carries a progress table: a
        // failed read hides too, since a national figure is not the farm's.
        case .campaign: !(store.campaign.value?.progress?.isEmpty ?? true)
        case .journal: !(store.ag.value?.recentJournal.isEmpty ?? true)
        case .taskTrend: !(store.taskTrend.value?.trend.isEmpty ?? true)
        case .tasks: !(store.ag.value?.myTasks.isEmpty ?? true)
        case .lowStock: !(store.ag.value?.lowStock.isEmpty ?? true)
        case .achievements: store.ag.value?.achievements != nil
        case .awaitingAnswer, .topThreads: homeHasData(block)
        }
    }

    @ViewBuilder
    private func content(for block: DashboardBlock) -> some View {
        if !block.isPermitted(in: tabs.permitted) {
            // A block this person may not see is skipped, never drawn empty
            // (owner, 2026-12-03): «Разходи» for someone «Калкулатор» is not
            // offered to.
            EmptyView()
        } else if let note = disabledNote(for: block) {
            // THE EXPLANATION WINS over the block's own body. A gated module
            // has no data by definition, so every section below would render
            // nothing and the reason would never be seen.
            blockSection(block.label, opens: nil) {
                Text(note)
                    .font(.footnote)
                    .foregroundStyle(Palette.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
                    .leadsBlock()
                    .pageRow()
            }
        } else {
            body(for: block)
        }
    }

    @ViewBuilder
    private func body(for block: DashboardBlock) -> some View {
        switch block {
        // Drawn as the band, never as a row (`newsBand`).
        case .news: EmptyView()
        case .costs: costsSection
        case .mzhDocuments: mzhSection
        case .notices: noticesSection
        case .briefing: briefingSection
        case .weather: weatherSection
        case .windByHour, .rainByHour: hourlySection(block)
        case .rainByDay: rainByDaySection
        case .grainPrice: priceSection
        case .campaign: campaignSection
        case .journal: journalSection
        case .taskTrend: taskTrendSection
        case .tasks: tasksSection
        case .lowStock: lowStockSection
        case .achievements: achievementsSection
        case .awaitingAnswer: awaitingSection
        case .topThreads: topThreadsSection
        }
    }

    // MARK: - «Новини», «Разходи», «Ново от МЗХ» (#715)

    /// The news tape in the band pinned over «Дом» (#732): shown while
    /// «Новини» is one of this person's blocks and the feed has something,
    /// wherever the block stands in their order.
    @ViewBuilder
    private var newsBand: some View {
        let headlines = store.headlines
        if preferences.shown(in: tabs.permitted).contains(.news), !headlines.isEmpty {
            NewsStrip(headlines: headlines, openTopics: { newsTopicsOpen = true })
                .padding(.horizontal, 16)
                .padding(.vertical, 6)
                .background(Palette.Surface.page)
        }
    }

    /// This campaign's costs, from «Разходи»'s summary and «Калкулатор»'s
    /// land (`CampaignCosts`). The campaign is today's, by the farm's day.
    @ViewBuilder
    private var costsSection: some View {
        if let summary = store.costs.summary.value {
            blockSection(DashboardBlock.costs.label, opens: opening(.calculator)) {
                CampaignCostsCard(costs: CampaignCosts(
                    summary: summary, areaDca: store.calculatorAreaDca,
                    campaign: .containing(.now)), onTap: opening(.calculator))
                    .opens(opening(.calculator), asButton: false)
                    .leadsBlock()
                    .pageRow()
            }
        } else if let failure = store.costs.summary.failureText {
            blockSection(DashboardBlock.costs.label, opens: opening(.calculator)) {
                Text(failure)
                    .font(.footnote)
                    .foregroundStyle(Palette.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
                    .leadsBlock()
                    .pageRow()
            }
        }
    }

    /// What МЗХ has newly published, newest first; that there is nothing
    /// new, or that the list did not load, in a sentence.
    @ViewBuilder
    private var mzhSection: some View {
        if let documents = store.mzh.value?.documents {
            // The title opens the page of the last hundred (#734).
            blockSection(MzhWords.title, opens: { mzhOpen = true }) {
                if documents.isEmpty {
                    Text(MzhWords.empty)
                        .font(.footnote)
                        .foregroundStyle(Palette.secondaryText)
                        .leadsBlock()
                        .pageRow()
                } else {
                    // The latest one (owner, 2026-12-06, #734), trimmed here
                    // too: an answer cached under the earlier limit holds three.
                    ForEach(documents.prefix(MzhDocumentsAPI.limit)) { document in
                        MzhDocumentRow(document: document).leadsBlock().pageRow()
                    }
                }
            }
        } else if let failure = store.mzh.failureText {
            blockSection(MzhWords.title, opens: nil) {
                Text(MzhWords.failed(failure))
                    .font(.footnote)
                    .foregroundStyle(Palette.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
                    .leadsBlock()
                    .pageRow()
            }
        }
    }

    // MARK: - «Известия» (owner, 2026-12-30)

    /// The newest notification, read or not, as «Известия» draws it and
    /// opened as a tap there opens it; the title opens that page. That there
    /// are none, or that they did not load, in a sentence.
    @ViewBuilder
    private var noticesSection: some View {
        switch store.notifications.newest {
        case .loading:
            EmptyView()
        case .loaded(let newest, _):
            blockSection(DashboardBlock.notices.label, opens: opening(.notifications)) {
                if let newest {
                    // Three lines of its text: the whole of it is a tap away.
                    NotificationButton(item: newest, store: store.notifications, messageLines: 3,
                                       openPage: { noticePage = InAppPage(url: $0) },
                                       otherwise: opening(.notifications))
                    .leadsBlock()
                    .pageRow()
                } else {
                    noticesNote("\(NotificationWords.none).")
                }
            }
        case .failed(let message):
            blockSection(DashboardBlock.notices.label, opens: opening(.notifications)) {
                noticesNote(message)
            }
        }
    }

    private func noticesNote(_ text: String) -> some View {
        Text(text)
            .font(.footnote)
            .foregroundStyle(Palette.secondaryText)
            .fixedSize(horizontal: false, vertical: true)
            .leadsBlock()
            .pageRow()
    }

    // MARK: - Сателитно обобщение

    /// The three flags name the cause. A single empty card would say only that
    /// there is nothing, which is the one thing a farmer already knows.
    /// The first answer given and the second known to be no. Unknown asks
    /// nothing yet: the List's read settles it, and the overview follows a
    /// yes (`onChange(of: aiConsent.farmDataOn)` there, never here — this
    /// block can be no view at all).
    static func asksBriefingFarmData(_ consent: AIConsent) -> Bool {
        consent.state != nil && !consent.needsConsent && !consent.farmDataOn
    }

    @ViewBuilder
    private var briefingSection: some View {
        // Before the person has agreed to AI processing (#852), the block
        // says why it is empty and offers the question — never a briefing
        // fetched, or kept from the cache, while the answer is no.
        if aiConsent.needsConsent {
            blockSection("Сателитно обобщение", opens: nil) {
                Text(AIConsentText.briefingPrompt)
                    .font(.footnote)
                    .foregroundStyle(Palette.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
                    .leadsBlock()
                    .pageRow()
                Button {
                    askingAIConsent = true
                } label: {
                    Label(AIConsentText.briefingEnable, systemImage: "sparkles")
                }
                .accessibilityInputLabels(A11y.Spoken.aiEnable)
                .pageRow()
            }
        } else if Self.asksBriefingFarmData(aiConsent) {
            // The first answer given, the second known no: never a briefing
            // fetched, or kept from the cache, while it is.
            blockSection("Сателитно обобщение", opens: nil) {
                Text(AIConsentText.briefingFarmDataPrompt)
                    .font(.footnote)
                    .foregroundStyle(Palette.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
                    .leadsBlock()
                    .pageRow()
                // The prompt ends in a colon: what the switch allows follows,
                // in full, before the button that turns it on.
                FarmDataSwitchText()
                    .pageRow()
                Button {
                    // The overview is read by the List's `onChange` once it lands.
                    Task { await aiConsent.agreeFarmData() }
                } label: {
                    Label(AIConsentText.briefingEnable, systemImage: "sparkles")
                }
                .disabled(aiConsent.saving)
                .accessibilityInputLabels(A11y.Spoken.aiFarmDataEnable)
                .pageRow()
                if let failure = aiConsent.failure {
                    Text(failure)
                        .font(.footnote)
                        .foregroundStyle(Palette.error)
                        .fixedSize(horizontal: false, vertical: true)
                        .pageRow()
                }
            }
        } else if aiConsent.farmDataOn, let payload = store.briefing.value {
            blockSection("Сателитно обобщение", opens: opening(.farmRisk)) {
                if let briefing = payload.briefing {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(briefing.headline).font(.headline)
                        Text(briefing.summary)
                            .font(.subheadline)
                            .foregroundStyle(Palette.secondaryText)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(A11y.sentence([briefing.headline, briefing.summary]))
                    .opens(opening(.farmRisk))
                    .leadsBlock()
                    .pageRow()

                    // Highest priority first, and `unknown` last — an
                    // unrecognised value is not evidence of urgency.
                    ForEach(briefing.actions.sorted { $0.priority.rank < $1.priority.rank }) {
                        action in
                        actionRow(action).opens(opening(.farmRisk)).pageRow()
                    }
                } else if let absence = payload.absence {
                    Text(Self.text(for: absence))
                        .font(.footnote)
                        .foregroundStyle(Palette.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                        .leadsBlock()
                        .pageRow()
                }
            }
        } else if store.briefing.isFailed {
            blockSection("Сателитно обобщение", opens: opening(.farmRisk)) {
                Text(store.briefing.failureText ?? "Грешка.")
                    .font(.footnote)
                    .foregroundStyle(Palette.error)
                    .leadsBlock()
                    .pageRow()
            }
        }
    }

    private func actionRow(_ action: BriefingAction) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(action.action).font(.subheadline)
                // Nil means THE WHOLE FARM, which is a scope rather than a
                // gap — so no placeholder, and no label for the absence.
                if let field = action.field {
                    Text(field).font(.caption).foregroundStyle(Palette.secondaryText)
                }
            }
            Spacer(minLength: 8)
            if action.priority != .unknown {
                CategoryChip(
                    text: action.priority.label,
                    foreground: Palette.Chip.activityText,
                    background: Palette.Chip.activityFill)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(A11y.sentence([
            action.action,
            action.field,
            action.priority == .unknown ? nil : action.priority.label,
        ]))
    }

    private static func text(for absence: FieldBriefingPayload.Absence) -> String {
        switch absence {
        // Three different sentences, because the server carries three flags for
        // exactly this and `briefing: null` alone says none of them. The first
        // two are somebody else's to fix; the third may fix itself.
        case .noModel: "Тази инсталация не е настроена да изготвя обобщения."
        case .noSatelliteCredentials: "Няма достъп до сателитните данни."
        case .imageryUnavailable: "Сателитните снимки не се получиха. Опитайте по-късно."
        case .unexplained: "Няма обобщение за днес."
        }
    }

    // MARK: - Времето, Валежи, Цени (#671)

    @ViewBuilder
    private var weatherSection: some View {
        if let report = store.weather.value {
            blockSection(DashboardBlock.weather.label, opens: openWeather, places: places(for: .weather)) {
                // No tap on the card itself (#733): the curve and the title
                // open the weather; the days under the curve scroll.
                WeatherCard(report: report, place: weatherPlaces.title, onTap: openWeather)
                    // The line under the row starts at the card's edge. Left
                    // to itself it takes a text inside the card for the start,
                    // and only a stub was drawn at the far right.
                    .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
                    .leadsBlock()
                    .pageRow()
            }
        } else if store.weather.isFailed {
            blockSection(DashboardBlock.weather.label, opens: nil, places: places(for: .weather)) {
                Text(store.weather.failureText ?? DashboardWords.noPlace)
                    .font(.footnote).foregroundStyle(Palette.secondaryText).leadsBlock().pageRow()
            }
        } else if store.place != nil {
            blockSection(DashboardBlock.weather.label, opens: nil, places: places(for: .weather)) {
                ProgressView()
                    .frame(maxWidth: .infinity, minHeight: 120)
                    .accessibilityLabel("Зареждане на времето")
                    .leadsBlock()
                    .pageRow()
            }
        }
    }

    /// The wind or the rain by the hour, from the forecast «Времето» shows.
    @ViewBuilder
    private func hourlySection(_ block: DashboardBlock) -> some View {
        if let report = store.weather.value {
            if !report.hours.isEmpty {
                blockSection(block.label, opens: openWeather, places: places(for: block)) {
                    VStack(alignment: .leading, spacing: 10) {
                        if block == .windByHour {
                            WindChart(hours: Array(report.hours.prefix(WindChart.hours)), past: report.past)
                        } else {
                            RainChart(hours: report.hours, past: report.past)
                        }
                        // Apple asks for its mark beside its data, and «Времето»
                        // may be off or a screen away.
                        WeatherAttribution(attribution: report.attribution)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
                    .leadsBlock()
                    .pageRow()
                }
            }
        } else if store.weather.isFailed {
            if leadsWeather(block) { weatherNote(block, store.weather.failureText ?? DashboardWords.noPlace) }
        } else if store.place != nil {
            weatherWait(block)
        }
    }

    @ViewBuilder
    private var rainByDaySection: some View {
        if let rainfall = store.rainfall.value {
            blockSection(DashboardBlock.rainByDay.label, opens: openWeather, places: places(for: .rainByDay)) {
                RainfallChart(rainfall: rainfall)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
                    .leadsBlock()
                    .pageRow()
            }
        } else if store.rainfall.isFailed {
            weatherNote(.rainByDay, store.rainfall.failureText ?? RainfallWords.failed)
        } else if store.place != nil {
            weatherWait(.rainByDay)
        } else if store.weather.isFailed, leadsWeather(.rainByDay) {
            weatherNote(.rainByDay, store.weather.failureText ?? DashboardWords.noPlace)
        }
    }

    private func weatherNote(_ block: DashboardBlock, _ text: String) -> some View {
        blockSection(block.label, opens: nil, places: places(for: block)) {
            Text(text).font(.footnote).foregroundStyle(Palette.secondaryText)
                .fixedSize(horizontal: false, vertical: true).leadsBlock().pageRow()
        }
    }

    private func weatherWait(_ block: DashboardBlock) -> some View {
        blockSection(block.label, opens: nil, places: places(for: block)) {
            ProgressView()
                .frame(maxWidth: .infinity, minHeight: 120)
                .accessibilityLabel("Зареждане на времето")
                .leadsBlock()
                .pageRow()
        }
    }

    /// The first weather block on the screen. It carries the dropdown of
    /// places and says what went wrong, once for all of them.
    private func leadsWeather(_ block: DashboardBlock) -> Bool {
        preferences.shown(in: tabs.permitted).first(where: DashboardBlock.weatherBlocks.contains) == block
    }

    private func places(for block: DashboardBlock) -> WeatherPlacePicker.Choices? {
        leadsWeather(block) ? shownPlaces : nil
    }

    /// «Около вас» and the farm's землища, over the store's one choice.
    private var weatherPlaces: WeatherPlacePicker.Choices { .init(store) }

    /// The dropdown, when there is something in it to choose.
    private var shownPlaces: WeatherPlacePicker.Choices? {
        store.places.isEmpty ? nil : weatherPlaces
    }

    /// The farm's crops, two to a row (#671): each a 3-month line and the
    /// latest price, the series Тенденции leads with (#409).
    @ViewBuilder
    private var priceSection: some View {
        if !store.cropTiles.isEmpty {
            blockSection("Цени", opens: opening(.trends)) {
                CropPriceTiles(tiles: store.cropTiles, onOpen: openTrends)
                    .leadsBlock()
                    .pageRow()
            }
        }
    }

    // MARK: - P10.4: «Чакат отговор», «Активни теми»

    /// Whether a P10.4 block draws anything: only with rows to show (owner,
    /// 2026-12-22), so an empty one leaves no title behind. A refresh that
    /// fails keeps what was shown (`DashboardStore`).
    private func homeHasData(_ block: DashboardBlock) -> Bool {
        guard let home = store.home.value else { return false }
        switch block {
        case .awaitingAnswer: return home.awaitingAnswer.isShown
        case .topThreads: return home.topThreads.isShown
        default: return false
        }
    }

    @ViewBuilder
    private var awaitingSection: some View {
        if let block = store.home.value?.awaitingAnswer, block.isShown {
            blockSection(HomeBlockWords.awaitingTitle, opens: router == nil ? nil : { open(.exchangeInbox) }) {
                ForEach(block.items) { item in
                    let preview = item.words
                    let when = item.lastMessageAt.map { BgDate.messageTime($0) }
                    // The time under the message, as on the thread rows: side
                    // by side, the two cut each other short at the larger
                    // accessibility sizes.
                    VStack(alignment: .leading, spacing: 2) {
                        // Who wrote, on its own line above what they wrote
                        // (as the inbox rows, #878); none from an older server.
                        if let name = item.name {
                            Text(name)
                                .font(.subheadline.weight(.semibold))
                                .lineLimit(2)
                        }
                        Text(preview)
                            .font(.subheadline)
                            .lineLimit(2)
                        if let when {
                            Text(when).font(.caption).foregroundStyle(Palette.secondaryText)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityElement(children: .ignore)
                    // The name first, as it is read on the screen.
                    .accessibilityLabel(A11y.sentence([item.name, preview, when]))
                    // The conversation itself, as a push opens it, titled
                    // with the person as the inbox titles it.
                    .opens(router == nil ? nil : {
                        open(.directConversation(id: item.conversationId, title: item.name))
                    })
                    .leadsBlock(item.id == block.items.first?.id)
                    .pageRow()
                }
                if block.truncated {
                    Text(HomeBlockWords.awaitingTruncated)
                        .font(.footnote)
                        .foregroundStyle(Palette.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                        .pageRow()
                }
            }
        }
    }

    @ViewBuilder
    private var topThreadsSection: some View {
        if let block = store.home.value?.topThreads, block.isShown {
            blockSection(HomeBlockWords.threadsTitle, opens: nil) {
                ForEach(block.items) { thread in
                    let text = thread.body.recorded ?? HomeBlockWords.threadNoText
                    VStack(alignment: .leading, spacing: 2) {
                        Text(text).font(.subheadline).lineLimit(2)
                        Text(A11y.sentence([thread.channelNameBg, HomeBlockWords.replies(thread.replyCount)]))
                            .font(.caption)
                            .foregroundStyle(Palette.secondaryText)
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(A11y.sentence([
                        text, thread.channelNameBg, HomeBlockWords.replies(thread.replyCount),
                    ]))
                    // The post's thread in its channel, as a reply push opens it.
                    .opens(router == nil ? nil : { open(.channelID(thread.channelId, post: thread.postId)) })
                    .leadsBlock(thread.id == block.items.first?.id)
                    .pageRow()
                }
            }
        }
    }

    // MARK: - В страната

    /// The field campaign's progress (#635), as the owner approved it: the
    /// harvested shares on one line, one line per crop sown, the date the
    /// figures are «към», and whose they are.
    @ViewBuilder
    private var campaignSection: some View {
        if let progress = store.campaign.value?.progress, !progress.isEmpty {
            // THE BULLETIN, not «Тенденции» (owner, 2026-12-06, #733): the
            // block quotes МЗХ's report, and a tap opens what it quotes.
            let bulletin: (() -> Void)? = progress.source.map { link in { openURL(link) } }
            blockSection(CampaignWords.title, opens: bulletin) {
                VStack(alignment: .leading, spacing: 4) {
                    if let harvest = CampaignWords.harvest(progress) {
                        Text(harvest)
                            .font(.subheadline)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    ForEach(CampaignWords.sowing(progress), id: \.self) { line in
                        Text(line)
                            .font(.subheadline)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Text([CampaignWords.asOf(progress.asOf), CampaignWords.source]
                        .compactMap { $0 }.joined(separator: ". "))
                        .font(.caption)
                        .foregroundStyle(Palette.secondaryText)
                }
                .accessibilityElement(children: .combine)
                .opens(bulletin)
                .leadsBlock()
                .pageRow()
            }
        }
    }

    // MARK: - Последни записи

    @ViewBuilder
    private var journalSection: some View {
        if let entries = store.ag.value?.recentJournal, !entries.isEmpty {
            blockSection("Последни записи", opens: opening(.journal)) {
                ForEach(entries) { entry in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(entry.title).font(.subheadline)
                        Text(A11y.sentence([
                            entry.type == .unknown ? nil : entry.type.label,
                            entry.occurredAt.map(BgDate.dayMonth),
                        ]))
                        .font(.caption)
                        .foregroundStyle(Palette.secondaryText)
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(A11y.sentence([
                        entry.title,
                        entry.type == .unknown ? nil : entry.type.label,
                        entry.occurredAt.map(BgDate.dayMonth),
                    ]))
                    .opens(opening(.journal))
                    .leadsBlock(entry.id == entries.first?.id)
                    .pageRow()
                }
            }
        }
    }

    // MARK: - Задачи: създадени и завършени

    @ViewBuilder
    private var taskTrendSection: some View {
        if let trend = store.taskTrend.value?.trend, !trend.isEmpty {
            blockSection("Създадени и завършени задачи", opens: opening(.tasks)) {
                Chart {
                    ForEach(trend) { point in
                        if let day = point.date {
                            LineMark(
                                x: .value("Дата", day),
                                y: .value("Брой", point.created))
                            .foregroundStyle(by: .value("Серия", "създадени"))
                            .symbol(by: .value("Серия", "създадени"))
                            .interpolationMethod(.monotone)

                            LineMark(
                                x: .value("Дата", day),
                                y: .value("Брой", point.completed))
                            .foregroundStyle(by: .value("Серия", "завършени"))
                            .symbol(by: .value("Серия", "завършени"))
                            // DASHED, because the two colours are 1.47:1
                            // apart from each other.
                            .lineStyle(StrokeStyle(lineWidth: 2, dash: [5, 3]))
                            .interpolationMethod(.monotone)
                        }
                    }
                }
                // COLOUR WAS THE ONLY DIFFERENCE between these two lines, and
                // the two colours are the accent and its pressed state —
                // #A04E1B and #7A3A12 in light, #D4AF37 and #B8860B in dark.
                // Against each other they measure 1.47:1 and 1.55:1. That is
                // not a distinction anyone makes; it is two shades of one
                // brown, and this chart's entire claim is "these two lines
                // are different things".
                //
                // Both are legible against the page — 5.83:1 and 8.60:1 — so
                // nothing was wrong with either colour. They were only ever
                // wrong as a PAIR, which is the same mistake as the neutral
                // chip: two values chosen separately and never compared.
                //
                // The non-colour channel is a dash on one line and a distinct
                // symbol per series. The symbol is the one that reaches the
                // LEGEND — a dash applied to a mark does not — so circle
                // against square is what tells a reader which line is which
                // when the two browns look identical to them.
                .chartForegroundStyleScale([
                    "създадени": Palette.accent,
                    "завършени": Palette.accentDeep,
                ])
                .chartSymbolScale([
                    "създадени": BasicChartSymbolShape.circle,
                    "завършени": BasicChartSymbolShape.square,
                ])
                .chartYAxis {
                    AxisMarks(values: .automatic(desiredCount: 3)) { value in
                        AxisGridLine()
                        if let count = value.as(Int.self) {
                            AxisValueLabel {
                                Text("\(count)").font(.caption2).axisLabelScaling()
                            }
                        }
                    }
                }
                .chartXAxis {
                    // THIS AXIS WAS PRINTING ENGLISH. A bare `AxisMarks` over
                    // a `Date` lets Swift Charts format it from the locale,
                    // the device reports en_BG, and a Bulgarian farmer's
                    // dashboard read "Sep 14". Тенденции goes through
                    // `BgDate` for exactly this reason and says so; this
                    // chart was written later and did not.
                    //
                    // The CI guard could not catch it. It rejects the
                    // `.dateTime` spelling, and the defect here is the
                    // ABSENCE of any format at all.
                    AxisMarks(values: .automatic(desiredCount: 3)) { value in
                        AxisGridLine()
                        if let date = value.as(Date.self) {
                            AxisValueLabel {
                                Text(BgDate.dayMonth(date)).font(.caption2).axisLabelScaling()
                            }
                        }
                    }
                }
                .frame(height: 140)
                // Counts, so ZERO IS MEANINGFUL and the axis keeps it — unlike
                // the price chart, where anchoring at zero flattened a year of
                // movement into a straight line. A day with no tasks completed
                // is a fact about that day.
                .chartYScale(domain: .automatic(includesZero: true))
                // The totals at rest; a held finger, or VoiceOver's swipe,
                // reads one day. A tap opens «Задачи».
                .chartScrub(
                    dates: trend.compactMap(\.date),
                    label: A11y.sentence([
                        "Задачи за последните \(Plural.bg(trend.count, "ден", "дни"))",
                        "създадени \(trend.reduce(0) { $0 + $1.created })",
                        "завършени \(trend.reduce(0) { $0 + $1.completed })",
                    ]),
                    onTap: opening(.tasks)
                ) { day in
                    guard let point = trend.first(where: { $0.date == day }) else { return nil }
                    return ChartReading(date: day, title: BgDate.dayMonth(day), values: [
                        .init(text: "създадени \(point.created)", y: Double(point.created), color: Palette.accent),
                        .init(text: "завършени \(point.completed)", y: Double(point.completed),
                              color: Palette.accentDeep),
                    ])
                }
                .leadsBlock()
                .pageRow()
            }
        }
    }

    // MARK: - Blocks the owner turned off, which the picker can turn on

    @ViewBuilder
    private var tasksSection: some View {
        if let tasks = store.ag.value?.myTasks, !tasks.isEmpty {
            blockSection("Моите задачи", opens: opening(.tasks)) {
                ForEach(tasks) { task in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(task.title).font(.subheadline)
                        Text(A11y.sentence([
                            task.status == .unknown ? nil : task.status.label,
                            task.dueAt.map(BgDate.dayMonth),
                        ]))
                        .font(.caption).foregroundStyle(Palette.secondaryText)
                    }
                    .accessibilityElement(children: .combine)
                    // The task itself, on «Задачи», as a link opens it.
                    .opens(router == nil ? nil : { open(.taskID(task.id)) })
                    .leadsBlock(task.id == tasks.first?.id)
                    .pageRow()
                }
            }
        }
    }

    @ViewBuilder
    private var lowStockSection: some View {
        if let stock = store.ag.value?.lowStock, !stock.isEmpty {
            blockSection("Ниски наличности", opens: opening(.inventory)) {
                ForEach(stock) { item in
                    HStack {
                        Text(item.name).font(.subheadline)
                        Spacer(minLength: 8)
                        Text(item.quantityText)
                            .font(.subheadline.monospacedDigit())
                            .foregroundStyle(Palette.secondaryText)
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(A11y.sentence([item.name, item.quantityText]))
                    .opens(opening(.inventory))
                    .leadsBlock(item.id == stock.first?.id)
                    .pageRow()
                }
            }
        }
    }

    @ViewBuilder
    private var achievementsSection: some View {
        if let achievements = store.ag.value?.achievements {
            blockSection("Постижения", opens: nil) {
                Text(A11y.sentence([
                    "Серия \(achievements.streak.current)",
                    "най-добра \(achievements.streak.best)",
                ]))
                .font(.subheadline)
                .leadsBlock()
                .pageRow()

                ForEach(achievements.milestones.filter(\.earned)) { milestone in
                    HStack(spacing: 8) {
                        Image(systemName: "checkmark.seal.fill")
                            .foregroundStyle(Palette.Gold.text)
                        Text(milestone.label).font(.subheadline)
                    }
                    .pageRow()
                }
            }
        }
    }
}

/// Which blocks appear, and in what order (#715: each can be taken off, put
/// back and moved, as «Долна лента» arranges the bar).
///
/// Two sections: the blocks on «Дом», in their order, each with a handle
/// to drag and a minus to take it off; then the others, each with a plus that
/// puts it at the end. A change is kept at once, as it always was here —
/// there is no «Запази» to forget.
struct DashboardBlockPicker: View {
    let preferences: DashboardPreferences
    /// What this person may open: a block they may not see is not offered
    /// (`DashboardBlock.isPermitted`).
    let permitted: Set<AppSurface>
    let onChange: () -> Void

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(Array(shown.enumerated()), id: \.element) { index, block in
                        row(block, isOn: true)
                            // NAMED ACTIONS beside the drag, as «Долна лента»
                            // has them: a drag is the one gesture Switch
                            // Control and Full Keyboard Access cannot make,
                            // and order is half of what this sheet is for.
                            .accessibilityActions {
                                if index > 0 {
                                    Button(PickerWords.moveUp) {
                                        preferences.move(from: [index], to: index - 1, among: shown)
                                    }
                                }
                                if index < shown.count - 1 {
                                    Button(PickerWords.moveDown) {
                                        preferences.move(from: [index], to: index + 2, among: shown)
                                    }
                                }
                            }
                    }
                    .onMove { from, to in preferences.move(from: from, to: to, among: shown) }
                } header: {
                    InfoHeader(PickerWords.shownTitle, explains: PickerWords.explanation)
                }
                // On the SECTION, so it reaches the rows of the `ForEach`
                // inside (#164).
                .pageRow()

                if !offered.isEmpty {
                    Section(titled: PickerWords.offeredTitle) {
                        ForEach(offered) { block in
                            row(block, isOn: false)
                        }
                    }
                    .pageRow()
                }
            }
            .listStyle(.insetGrouped)
            // The page, under rows of the page colour — the tab customiser's
            // arrangement, and every other list's (#164).
            .pageBackground()
            // Always arranging: the handles are the sheet's purpose, not a
            // mode to find first.
            .environment(\.editMode, .constant(.active))
            .inlineTitle(AppSurface.dashboard.label)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Готово") { dismiss() }
                        .accessibilityInputLabels(A11y.Spoken.done)
                }
            }
        }
    }

    /// The blocks on «Дом», in their order.
    private var shown: [DashboardBlock] { preferences.shown(in: permitted) }

    /// The blocks this person could add, in the enum's order.
    private var offered: [DashboardBlock] {
        DashboardBlock.allCases.filter { $0.isPermitted(in: permitted) && !preferences.isOn($0) }
    }

    /// A block, and the one button that takes it off or puts it on. The
    /// GLYPH is the second channel, minus against plus, as on «Долна лента»:
    /// red against green alone is the pair colour blindness collapses.
    private func row(_ block: DashboardBlock, isOn: Bool) -> some View {
        HStack {
            Label(block.label, systemImage: block.icon)
            Spacer()
            Button {
                preferences.toggle(block)
                // A block put on needs its data; the store reads only what
                // is on screen.
                if !isOn { onChange() }
            } label: {
                Image(systemName: isOn ? "minus.circle.fill" : "plus.circle.fill")
                    .foregroundStyle(isOn ? Palette.error : Palette.success)
                    // 44pt, at the trailing edge where a thumb is least sure.
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(isOn ? PickerWords.remove(block.label) : PickerWords.add(block.label))
        }
    }

    private enum PickerWords {
        static let shownTitle = "Показани"
        static let offeredTitle = "Още блокове"
        static let explanation = "Плъзнете блок, за да го преместите. Блок без данни не се показва."
        static let moveUp = "Премести нагоре"
        static let moveDown = "Премести надолу"
        static func remove(_ label: String) -> String { "Премахни \(label) от Дом" }
        static func add(_ label: String) -> String { "Добави \(label) към Дом" }
    }
}

private enum HomeRows {
    /// What a plain List puts over and under a row.
    static let inset: CGFloat = 11
}

private extension View {
    /// The first row under a block's title, up close to it: takes back the
    /// List's inset over the row. Padding rather than `listRowInsets`, which
    /// would need the side insets spelled out, and they differ by device.
    func leadsBlock(_ first: Bool = true) -> some View {
        padding(.top, first ? -HomeRows.inset : 0)
    }

    /// The block's body opens what its title opens, for a finger (owner,
    /// 2026-12-03: everything on «Дом» opens something). The title is the
    /// control VoiceOver, Voice Control and Switch Control reach
    /// (`Section(titled:opens:)`). nil leaves the body as it was.
    ///
    /// A row is a real `Button`, so every way of pressing one reaches it. A
    /// card cannot be: a button around it would swallow its chart's hold and
    /// merge its words into one label, so a card takes the tap as a gesture
    /// and leaves the button to its title.
    @ViewBuilder
    func opens(_ action: (() -> Void)?, asButton: Bool = true) -> some View {
        if let action, asButton {
            Button(action: action) {
                self.contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        } else if let action {
            contentShape(Rectangle())
                .onTapGesture(perform: action)
        } else {
            self
        }
    }
}

/// A block's title, drawn as its section's first row (#732): the header's
/// gold and weight, with a chevron when it opens a screen. A row scrolls
/// with its block where a plain List's header would pin.
private struct BlockTitleRow: View {
    let title: String
    let action: (() -> Void)?
    /// «Времето»'s dropdown, at the right end of its title (owner, 2026-12-26).
    var places: WeatherPlacePicker.Choices? = nil

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        // One under the other at the accessibility sizes, where the two
        // would cut each other short on one line.
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0))
            : AnyLayout(HStackLayout(alignment: .bottom, spacing: 12))
        layout {
            heading
            if let places {
                if !typeSize.isAccessibilitySize { Spacer(minLength: 0) }
                WeatherPlacePicker(choices: places)
            }
        }
        // CLOSE TO ITS BLOCK (owner, 2026-12-22). The words stand at the
        // bottom of the 44-point control, and the negative padding takes back
        // the List's own inset under the row; `leadsBlock` takes the one over
        // the block's first row.
        .padding(.bottom, -HomeRows.inset)
    }

    private var heading: some View {
        Group {
            if let action {
                // The header's own control: the same button, chevron and
                // hint as `Section(titled:opens:)`.
                SectionLinkHeader(title: title, action: action, alignment: .bottomLeading)
            } else {
                // The house heading, in the header's gold.
                SectionTitle(title, font: .headline)
                    .frame(minHeight: 44, alignment: .bottomLeading)
            }
        }
        .font(.headline)
    }
}
