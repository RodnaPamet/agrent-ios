import Foundation
import Observation

/// «Табло», which is FOUR INDEPENDENT READS rather than one screen's worth.
///
/// ── Four states, not one ──
///
/// The server has no combined route: the ag payload, the two trend endpoints
/// and the briefing are four requests, the briefing is under a different
/// prefix, and the price series come from `/trends/prices`. Held in one
/// `LoadState` they would fail together, so a briefing the model could not
/// produce would blank the journal beside it. Each block therefore owns its
/// own state and its own failure.
///
/// ── Only what is on screen is fetched ──
///
/// The farmer chooses which blocks appear, so a request is made only when
/// something is going to render it. Four requests for two blocks would be four
/// requests' worth of a field connection spent on nothing — and the price call
/// carries a commodity, so fetching it unasked would also pick a crop nobody
/// selected.
@Observable
@MainActor
final class DashboardStore {
    private(set) var ag: LoadState<AgDashboard> = .loading
    private(set) var taskTrend: LoadState<FarmTaskTrend> = .loading
    private(set) var briefing: LoadState<FieldBriefingPayload> = .loading
    /// «В страната» (#635): МЗХ's field-campaign progress.
    private(set) var campaign: LoadState<CampaignProgressResponse> = .loading

    // ── The revamped Табло (#671, owner 2026-11-17) ──

    /// Now and the coming days, from WeatherKit.
    private(set) var weather: LoadState<WeatherReport> = .loading
    /// The rain by the day at the same place, when its block is on.
    private(set) var rainfall: LoadState<Rainfall> = .loading
    /// Where it is for: the chosen землище, else the phone rounded to
    /// ~5 km, else the farm.
    private(set) var place: WeatherPlace.Point?
    /// The farm's землища, for the dropdown (owner, 2026-12-26); empty until
    /// read, and on a farm with no outlined block.
    private(set) var places: [WeatherPlace.Named] = []
    /// The chosen one's id; nil is «Около вас».
    private(set) var chosenPlace: String?
    /// The phone's place as last used, rounded, for the moment without a fix.
    /// In memory, and gone with the screen.
    @ObservationIgnored private var lastPhone: WeatherPlace.Point?
    /// The last place asked about: an answer for another one is dropped.
    @ObservationIgnored private var askedPlace: WeatherPlace.Point?
    /// The землища have been read: a list made without them (no signal, a
    /// role they are withheld from) is tried again on the next load.
    @ObservationIgnored private var districtsRead = false
    /// One tile per crop the farm grows, up to four (wheat when none).
    private(set) var cropTiles: [CropPriceTile] = []
    private var blocks: [Location] = []

    // ── «Дом»'s blocks (#715, owner 2026-12-03) ──

    /// The news strip's feed: «Новини»'s own store, so the strip reads the
    /// person's topics and their feed exactly as that screen does.
    let news = NewsStore()
    /// «Разходи»: the calculator's crops, for the land per дка is divided by,
    /// and the costs' summary — those screens' own stores, so their cache
    /// entries too.
    let calculator = CalculatorStore()
    let costs = CostsStore()
    /// Whether to show «Публикувайте стопанството си» (#2782): the server's
    /// answer (`FarmBrandAPI.shouldPrompt`), false until it has one.
    private(set) var profilePrompt = false
    /// Counted once per screen, as the web counts once per mount: a list
    /// row's `onAppear` fires again on every scroll back.
    @ObservationIgnored private var profilePromptCounted = false
    /// «Не сега» was tapped on this screen. A read already in flight then may
    /// still answer `true`, from before the server had the decline, and must
    /// not bring the card back. Cleared only if the decline failed.
    @ObservationIgnored private var profilePromptDeclined = false

    /// «Ново от МЗХ»: МЗХ's newly published documents.
    private(set) var mzh: LoadState<MzhDocumentsResponse> = .loading

    /// «Известия»: that page's own store, which the badge counts from too, so
    /// a notification read in one place is read in all three.
    let notifications: NotificationsStore

    /// P10.4's two blocks, one read (`HomeBlocksAPI`). In memory only: «Чакат
    /// отговор» carries another person's words, which never touch disk.
    private(set) var home: LoadState<HomeBlocks> = .loading

    /// The strip's ten, ranked by the server (agri-saas #3473); nil until read.
    private(set) var topNews: [NewsItem]?

    /// The strip's headlines: the server's ranked ten, in its order; the
    /// feed's newest while those are not yet read (or could not be).
    var headlines: [NewsItem] {
        if let topNews, !topNews.isEmpty { return Array(topNews.prefix(NewsStripRules.count)) }
        return NewsStripRules.headlines(news.items)
    }

    /// The calculator's land in дка, as «Общо за стопанството» counts it:
    /// nil until the calculator has answered.
    var calculatorAreaDca: Double? {
        calculator.state.value.map { FarmFigures(rows: $0.rows).areaDca }
    }

    private let preferences: DashboardPreferences
    /// Where the phone is, or the farm (`WeatherPlace`), and who answers.
    private let locate: @MainActor ([Location]) -> WeatherPlace.Point?
    private let expectsPhone: @MainActor () -> Bool
    private let forecasts: @MainActor () -> any WeatherSource
    /// How long the first figures wait for the phone's first fix.
    private let patience: Duration
    @ObservationIgnored private var gaveUpOnPhone = false
    /// What this person may open (`BottomTabsStore.permitted`): a block
    /// whose screen is not theirs is never fetched (`DashboardBlock.surface`).
    private let permitted: @MainActor () -> Set<AppSurface>

    /// NIL DEFAULT, resolved inside the initialiser — not `= .shared`.
    ///
    /// A default argument is evaluated AT THE CALL SITE, which is outside this
    /// class's `@MainActor` isolation, so `= .shared` warns: "main
    /// actor-isolated static property 'shared' can not be referenced from a
    /// nonisolated context; this is an error in the Swift 6 language mode".
    /// Resolved in the body instead, where the isolation already holds.
    ///
    /// It did not warn locally and did on CI — the runner is on an older Xcode
    /// than this machine, which the workflow prints a notice about for exactly
    /// this reason. It failed the warnings gate rather than the tests, which is
    /// the gate earning its keep: three source warnings against two known.
    ///
    /// `permitted` and `notifications` are nil-defaulted for the same reason:
    /// `BottomTabsStore.shared` and `NotificationsStore.shared` are the main
    /// actor's.
    init(preferences: DashboardPreferences? = nil,
         permitted: (@MainActor () -> Set<AppSurface>)? = nil,
         notifications: NotificationsStore? = nil,
         locate: @escaping @MainActor ([Location]) -> WeatherPlace.Point? = { WeatherPlace.current(blocks: $0) },
         expectsPhone: @escaping @MainActor () -> Bool = { WeatherPlace.expectsPhone },
         patience: Duration = .seconds(2),
         forecasts: @escaping @MainActor () -> any WeatherSource = { WeatherSources.current }) {
        self.locate = locate
        self.expectsPhone = expectsPhone
        self.patience = patience
        self.forecasts = forecasts
        self.preferences = preferences ?? .shared
        self.notifications = notifications ?? .shared
        self.permitted = permitted ?? { BottomTabsStore.shared.permitted }
    }

    /// Everything the current block selection needs, concurrently.
    ///
    /// `async let` rather than sequential awaits: four round trips on a field
    /// connection in series is four timeouts deep in the worst case, and none
    /// of them depends on another.
    ///
    /// The publish prompt is no block: it is asked beside the blocks, on every
    /// load and pull, whatever the picker holds.
    func load() async {
        async let prompt: Void = loadProfilePrompt()
        await load(showCachedFirst: true)
        await prompt
    }

    /// «Дом» left in the background and opened again reads its data again
    /// after ten minutes: iOS keeps the screen as it was, for hours, and the
    /// weather and the prices on it were from then (owner, 2026-12-26).
    func returned(now: Date = Date()) async {
        guard Self.isStale(lastLoad, now: now) else { return }
        await refresh()
    }

    static func isStale(_ last: Date?, now: Date) -> Bool {
        guard let last else { return false }
        return now.timeIntervalSince(last) > 10 * 60
    }

    @ObservationIgnored private var lastLoad: Date?

    /// Pull-to-refresh. The screen already has content, so the cached copy is
    /// not republished under the reader's finger — the same rule
    /// `LocationsStore` records.
    func refresh() async {
        async let prompt: Void = loadProfilePrompt()
        await load(showCachedFirst: false)
        await prompt
    }

    private func load(showCachedFirst: Bool) async {
        // What is on the screen AND this person's to see: a block they may
        // not see is skipped, so its data is never asked for.
        let wanted = Set(preferences.shown(in: permitted()))
        lastLoad = Date()

        async let agTask: Void = loadAg(if: wanted, showCachedFirst: showCachedFirst)
        async let trendTask: Void = loadTaskTrend(if: wanted, showCachedFirst: showCachedFirst)
        async let briefingTask: Void = loadBriefing(if: wanted, showCachedFirst: showCachedFirst)

        async let campaignTask: Void = loadCampaign(if: wanted, showCachedFirst: showCachedFirst)

        async let weatherTask: Void = loadWeather(if: wanted, again: !showCachedFirst)
        async let tilesTask: Void = loadCropTiles(if: wanted)

        async let newsTask: Void = loadNews(if: wanted)
        async let costsTask: Void = loadCosts(if: wanted, showCachedFirst: showCachedFirst)
        async let mzhTask: Void = loadMzh(if: wanted, showCachedFirst: showCachedFirst)
        async let homeTask: Void = loadHome(if: wanted)
        async let noticesTask: Void = loadNotices(if: wanted)

        _ = await (agTask, trendTask, briefingTask, campaignTask, weatherTask, tilesTask,
                   newsTask, costsTask, mzhTask, homeTask, noticesTask)
    }

    /// The store's own read, with its rules: never written to disk, never
    /// asked for a MECHANISATOR, and a failure keeps what is on screen.
    /// `internal` for the tests: `load` itself goes to the network.
    func loadNotices(if wanted: Set<DashboardBlock>) async {
        guard wanted.contains(.notices) else { return }
        await notifications.refresh()
    }

    /// P10.4's blocks, when either of the two is on. NOT through
    /// `CachedResource`: the answer holds direct messages, so it is never
    /// written to disk. A failed refresh keeps what was on screen.
    private func loadHome(if wanted: Set<DashboardBlock>) async {
        guard !wanted.isDisjoint(with: DashboardBlock.homeBlocks) else { return }
        if home.value == nil { home = .loading }
        do {
            home = .loaded(try await HomeBlocksAPI.load(), .fresh)
        } catch {
            if home.value == nil { home = .failed(UserMessage.text(for: error)) }
        }
    }

    /// Asked every time, flag or not, as the route's author asked: it never
    /// refuses for the flag, and resolves it itself, so a second copy of the
    /// rule here could only disagree with it.
    ///
    /// A page published in the editor ends the card on the way back: «Дом»'s
    /// `.task` loads again when the pushed editor comes off, so no second
    /// read of its own.
    func loadProfilePrompt() async {
        let ask = await FarmBrandAPI.shouldPrompt()
        profilePrompt = ask && !profilePromptDeclined
    }

    /// The card was drawn: counted once for this screen.
    func profilePromptShown() {
        guard !profilePromptCounted else { return }
        profilePromptCounted = true
        UsageEvents.shared.record(.profilePromptShown)
    }

    /// «Не сега»: gone at once, the write not awaited for that, as on the
    /// web. A failed write costs at most one more prompt.
    func dismissProfilePrompt() {
        profilePrompt = false
        profilePromptDeclined = true
        Task {
            do {
                try await FarmBrandAPI.dismissPrompt()
            } catch {
                // The server never heard it: the next read may ask again.
                profilePromptDeclined = false
            }
        }
    }

    /// The catalogue, the person's topics, then their feed — `NewsStore
    /// .start`, as «Новини» opens. The topics are read every time: they are
    /// chosen on «Новини», and the strip must follow a change made there.
    private func loadNews(if wanted: Set<DashboardBlock>) async {
        guard wanted.contains(.news) else { return }
        await news.start()
        // The ranked ten, within the topics `start` has just read.
        await CachedResource.loadShowingCacheFirst(TrendsAPI.topNewsPath(tags: news.requestedTags)) { data in
            try await APIClient.shared.decode(data, as: NewsResponse.self)
        } publish: { [weak self] state in
            if case .loaded(let response, _) = state { self?.topNews = response.items }
        }
    }

    /// The summary and the calculator side by side: the figures need only
    /// the first, and the figure per дка waits for the second.
    private func loadCosts(if wanted: Set<DashboardBlock>, showCachedFirst: Bool) async {
        guard wanted.contains(.costs) else { return }
        async let totals: Void = costs.loadSummary(showCachedFirst: showCachedFirst)
        async let land: Void = calculator.load()
        _ = await (totals, land)
    }

    /// The same for every farm (national reference data), cached like any
    /// other read: the list changes at most once a day.
    private func loadMzh(if wanted: Set<DashboardBlock>, showCachedFirst: Bool) async {
        guard wanted.contains(.mzhDocuments) else { return }
        if mzh.value == nil { mzh = .loading }
        await CachedResource.loadShowingCacheFirst(
            MzhDocumentsAPI.path, showCachedFirst: showCachedFirst
        ) { data in
            try await MzhDocumentsAPI.decode(data)
        } publish: { [weak self] in self?.mzh = $0 }
    }

    /// The ag payload feeds FOUR blocks, so it is fetched when any of them is
    /// on — and not four times. «Разходи» reads only its `enabledModules`,
    /// to say «Не е включено за това стопанство.» on a farm without GRAIN.
    private func loadAg(if wanted: Set<DashboardBlock>, showCachedFirst: Bool) async {
        guard !wanted.isDisjoint(with: [.journal, .tasks, .lowStock, .achievements, .costs]) else { return }
        if ag.value == nil { ag = .loading }
        // Read before the wait: an answer that lands after a farm switch is
        // still the first farm's.
        let farm = FarmPath.openSlug
        await CachedResource.loadShowingCacheFirst(
            DashboardAPI.agPath, showCachedFirst: showCachedFirst
        ) { data in
            try await DashboardAPI.decodeAg(from: data)
        } publish: { [weak self] in
            self?.ag = $0
            // The menu's own copy, for «Склад» and its costs switch (#905).
            if let modules = $0.value?.enabledModules { FarmModules.shared.adopt(modules, for: farm) }
        }
    }

    /// FOURTEEN DAYS, named rather than omitted.
    ///
    /// Omitting `days` gives this route 14 and `/dashboard/trends` 90, so a
    /// screen that left both blank would be comparing a fortnight against a
    /// quarter. Only the task trend is drawn here — the owner chose the
    /// two-line chart over the ten-series one — so the window is stated to
    /// make it a decision rather than an inheritance.
    private func loadTaskTrend(if wanted: Set<DashboardBlock>, showCachedFirst: Bool) async {
        guard wanted.contains(.taskTrend) else { return }
        if taskTrend.value == nil { taskTrend = .loading }
        let path = DashboardAPI.taskTrendPath(days: DashboardAPI.DefaultWindow.tasks)
        await CachedResource.loadShowingCacheFirst(path, showCachedFirst: showCachedFirst) { data in
            try await DashboardAPI.decodeTaskTrend(from: data)
        } publish: { [weak self] in self?.taskTrend = $0 }
    }

    /// The briefing alone, once the person has agreed to AI processing on
    /// its block (#852).
    func loadBriefingAfterConsent() async {
        await loadBriefing(if: Set(preferences.shown(in: permitted())), showCachedFirst: false)
    }

    /// Not asked until the person has given BOTH answers (#852; owner,
    /// 2026-12-22): the overview is composed from the farm's crops, areas and
    /// readings, which is the second answer's. Unknown is not yes; the block
    /// offers the missing answer instead, and the route would refuse anyway.
    private func loadBriefing(if wanted: Set<DashboardBlock>, showCachedFirst: Bool) async {
        guard wanted.contains(.briefing), AIConsent.shared.farmDataOn else { return }
        if briefing.value == nil { briefing = .loading }
        await CachedResource.loadShowingCacheFirst(
            DashboardAPI.fieldBriefingPath, showCachedFirst: showCachedFirst
        ) { data in
            try await DashboardAPI.decodeFieldBriefing(from: data)
        } publish: { [weak self] in self?.briefing = $0 }
    }

    /// The weather for the chosen place, or for where the phone is. The
    /// землища are read beside it, except when one of them is chosen: then
    /// they are what says where it is. `again` reads the farm's blocks anew.
    private func loadWeather(if wanted: Set<DashboardBlock>, again: Bool) async {
        guard !wanted.isDisjoint(with: DashboardBlock.weatherBlocks) else { return }
        if blocks.isEmpty || again, let data = try? await APIClient.shared.data(for: LocationsAPI.listPath),
           let read = try? await LocationsAPI.decodeList(from: data) {
            blocks = read
        }
        if preferences.weatherPlace(farm: FarmPath.openSlug) != nil {
            await loadPlaces(again: again)
            // Read after the wait: the person may have chosen meanwhile.
            let saved = preferences.weatherPlace(farm: FarmPath.openSlug)
            // One that is gone (its blocks deleted) falls back to «Около вас».
            let next = places.first { $0.id == saved }?.id
            if next != chosenPlace {
                chosenPlace = next
                weather = .loading
                rainfall = .loading
            }
            await showWeather()
        } else {
            async let named: Void = loadPlaces(again: again)
            async let shown: Void = showWeather()
            _ = await (named, shown)
        }
    }

    private func loadPlaces(again: Bool) async {
        guard again || !districtsRead else { return }
        let report = try? await FieldsReportAPI.load(year: nil)
        // A refresh that could not read them keeps the list on screen.
        guard report != nil || !districtsRead else { return }
        districtsRead = report != nil && !blocks.isEmpty
        places = WeatherPlace.named(report, blocks: blocks)
    }

    /// «Около вас» with the phone's position, «В стопанството» without it.
    /// Over figures on screen it is what THEY are for: a fix that has just
    /// arrived, or gone, must not rename them before they change.
    var hereTitle: String {
        if chosenPlace == nil, weather.value != nil {
            return place?.isPhone == true ? DashboardWords.nearYou : DashboardWords.onTheFarm
        }
        // Nothing shown yet: named after what is coming.
        return hereNow?.isPhone == true || awaitsPhone ? DashboardWords.nearYou : DashboardWords.onTheFarm
    }

    /// «Около вас», steady over the moment without a fix.
    private var hereNow: WeatherPlace.Point? {
        WeatherPlace.steady(now: locate(blocks), last: lastPhone, allowed: expectsPhone())
    }

    /// The first fix is still to come.
    private var awaitsPhone: Bool {
        chosenPlace == nil && expectsPhone() && !gaveUpOnPhone && hereNow?.isPhone != true
    }

    private var weatherPoint: WeatherPlace.Point? {
        places.first { $0.id == chosenPlace }?.point ?? hereNow
    }

    func showWeather() async {
        // Just opened: the phone answers within a second or two, and the farm's
        // figures first would only be replaced.
        if awaitsPhone, weather.value == nil {
            let deadline = ContinuousClock.now + patience
            while awaitsPhone, weather.value == nil, ContinuousClock.now < deadline, !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(100))
            }
            gaveUpOnPhone = awaitsPhone
            // The fix came meanwhile and was asked about by itself.
            if askedPlace != nil, askedPlace == weatherPoint { return }
        }
        guard let point = weatherPoint else {
            // No permission and no outlined block: nothing honest to show.
            if weather.value == nil { weather = .failed(DashboardWords.noPlace) }
            return
        }
        await loadWeather(at: point)
    }

    /// Another place from the dropdown, on «Дом» or on the weather page.
    /// Remembered for this farm. The old place's figures go at once: under
    /// the new name they would be wrong.
    func choosePlace(_ id: String?) async {
        // Saved even when nothing changes on screen: «Около вас» may be
        // showing only because the saved place could not be read.
        preferences.setWeatherPlace(id, farm: FarmPath.openSlug)
        guard id != chosenPlace else { return }
        chosenPlace = id
        weather = .loading
        rainfall = .loading
        await showWeather()
    }

    private func loadWeather(at point: WeatherPlace.Point) async {
        askedPlace = point
        if point.isPhone { lastPhone = point }
        // While other figures are on screen, `place` stays what they are for.
        if weather.value == nil { place = point }
        async let rain: Void = loadRainfall(at: point)
        await loadForecast(at: point)
        await rain
    }

    /// Its own request and its own failure, as on the weather page, and only
    /// for whoever has the block on.
    private func loadRainfall(at point: WeatherPlace.Point) async {
        guard preferences.shown(in: permitted()).contains(.rainByDay) else { return }
        let source = RainfallSources.current
        let read = await Self.capture {
            try await source.rainfall(latitude: point.latitude, longitude: point.longitude)
        }
        guard askedPlace == point || askedPlace == nil else { return }
        switch read {
        case .success(let rain): rainfall = .loaded(rain, .fresh)
        case .failure: if rainfall.value == nil { rainfall = .failed(RainfallWords.failed) }
        }
    }

    private func loadForecast(at point: WeatherPlace.Point) async {
        let source = forecasts()
        let report = await Self.capture {
            try await source.report(latitude: point.latitude, longitude: point.longitude)
        }
        guard askedPlace == point else { return }
        switch report {
        case .success(let r):
            place = point
            weather = .loaded(r, .fresh)
        case .failure(let error):
            // Forgotten, so the phone's next fix tries again.
            askedPlace = nil
            if weather.value == nil { weather = .failed(UserMessage.text(for: error)) }
        }
    }

    /// `Result(catching:)` for an async call.
    private nonisolated static func capture<T: Sendable>(
        _ operation: @Sendable () async throws -> T
    ) async -> Result<T, Error> {
        do { return .success(try await operation()) } catch { return .failure(error) }
    }

    /// The phone's fix arrived (or moved a grid square) after the farm's
    /// weather was shown: show the phone's. Not over a chosen землище.
    func placeMayHaveChanged() async {
        guard !DashboardBlock.weatherBlocks.isDisjoint(with: preferences.shown(in: permitted())), chosenPlace == nil,
              // A saved place still being looked up will ask for its own.
              preferences.weatherPlace(farm: FarmPath.openSlug) == nil || weather.value != nil || weather.isFailed,
              let point = hereNow, point.isPhone || !awaitsPhone, point != askedPlace else { return }
        await loadWeather(at: point)
    }

    /// The farm's own crops, by area, up to four — the ones Тенденции can
    /// chart. Wheat when the farm records none, so the block is never empty.
    private func loadCropTiles(if wanted: Set<DashboardBlock>) async {
        guard wanted.contains(.grainPrice) else { return }
        var totals: ParcelsByCropAPI.CropTotals?
        if let data = try? await APIClient.shared.data(for: ParcelsByCropAPI.path) {
            totals = try? await ParcelsByCropAPI.decodeTotals(from: data)
        }
        let commodities = Self.tileCrops(totals, shown: cropTiles.map(\.commodity))
        if cropTiles.map(\.commodity) != commodities {
            cropTiles = commodities.map { CropPriceTile(commodity: $0, state: .loading) }
        }
        for (index, commodity) in commodities.enumerated() {
            let path = TrendsAPI.pricesPath(commodity, range: .month3)
            await CachedResource.loadShowingCacheFirst(path, showCachedFirst: true) { data in
                try await APIClient.shared.decode(data, as: PricesResponse.self)
            } publish: { [weak self] state in
                guard let self, self.cropTiles.indices.contains(index),
                      self.cropTiles[index].commodity == commodity else { return }
                self.cropTiles[index].state = state
            }
        }
    }

    /// Which crops the tiles show. `totals` is nil when the farm's crops could
    /// not be read: the tiles on screen stay then, because a refresh without
    /// signal would otherwise put wheat alone in the place of all of them.
    static func tileCrops(
        _ totals: ParcelsByCropAPI.CropTotals?, shown: [ChartableCommodity]
    ) -> [ChartableCommodity] {
        guard let totals else { return shown.isEmpty ? [.wheat] : shown }
        var crops: [ChartableCommodity] = []
        for crop in totals.crops.sorted(by: { ($0.areaHaTotal ?? 0) > ($1.areaHaTotal ?? 0) }) {
            guard let slug = CommodityName.slug(freeText: crop.cropType),
                  let commodity = ChartableCommodity(rawValue: slug),
                  !crops.contains(commodity) else { continue }
            crops.append(commodity)
            if crops.count == 4 { break }
        }
        return crops.isEmpty ? [.wheat] : crops
    }

    /// National figures, the same for every farm, so cached like any other.
    private func loadCampaign(if wanted: Set<DashboardBlock>, showCachedFirst: Bool) async {
        guard wanted.contains(.campaign) else { return }
        if campaign.value == nil { campaign = .loading }
        await CachedResource.loadShowingCacheFirst(
            CampaignProgressAPI.path, showCachedFirst: showCachedFirst
        ) { data in
            try await CampaignProgressAPI.decode(data)
        } publish: { [weak self] in self?.campaign = $0 }
    }
}

/// One price tile: a crop and its 3-month series (#671).
struct CropPriceTile: Equatable, Identifiable {
    let commodity: ChartableCommodity
    var state: LoadState<PricesResponse>
    var id: String { commodity.rawValue }
}
