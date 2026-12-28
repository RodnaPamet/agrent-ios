import MapKit
import SwiftUI

/// A parcel's archive: what it grew, what was applied to it, and what was
/// growing there that nobody planted.
///
/// ── Summary, then drill in ──
///
/// One compact card per section — newest entry plus a chevron — and tapping a
/// card pushes the full list. The alternative, three full lists on one screen,
/// puts the reader in a place where the answer to "what was sprayed here" is
/// an unknown distance down a scroll shared with two other timelines.
///
/// The three sections do NOT merge into one feed. A season is a YEAR, an
/// operation is an INSTANT, an observation is a DAY somebody walked the field;
/// merging them reads well on a mock and loses the only thing each is good for.
/// That is `ParcelHistoryModels`' decision and this screen keeps it.
///
/// ── Where it is reached from, and where it is deliberately not ──
///
/// From a row on Риск по парцели. NOT from «Нов запис», which the
/// map tap opens: that is a form to RECORD an operation and the tap is
/// gated on `mayCreateOperations`, which is false for MECHANISATOR, READER and
/// AUDITOR. Putting the archive there would have buried it in a create form
/// and hidden it from the operator who sprayed the field.
///
/// ── And the parcel's risk, from Карта (owner, 2026-10-29) ──
///
/// Opened from Карта, the screen starts with «Риск»: the parcel's reading
/// as Риск shows it (`ParcelRiskReadings`). From Риск too since 2026-11-07
/// (it was left out there at first, as Риск had just shown it), and a tap
/// on it asks the assistant for a short analysis (`RiskAnalysisSheet`).
///
/// Then «Задачи» (#462, same day): a card with the newest current task,
/// opening the parcel's tasks, «Текущи» and «Архив» (`ParcelTasksView`).
/// From Карта too, as it was asked for there.
///
/// And «Коментари» (#465, same day): the comments on the parcel's tasks and
/// their closing notes, from wherever the screen is opened, as they are its
/// history (`ParcelCommentsView`).
///
/// ── «+», per section (owner, 2026-11-06) ──
///
/// Each section's list has a «+» at the top right that makes one of its
/// own, and the screen has a menu of all four (`Create`). A wrong season or
/// observation is swiped away («Изтрий», #541, `HistoryRemoval`) and
/// recorded again; edit waits for the server's PATCH (#542).
struct ParcelHistoryView: View {
    /// The name as the Риск row already knew it, so the header is not blank
    /// for the length of the first request. The archive's own name wins once
    /// it arrives — the server's is authoritative if the parcel was renamed.
    private let parcelName: String
    private let parcelID: String

    /// ONE STORE, owned here and handed to every drill-in.
    ///
    /// The cards and the lists they open therefore read the same `Section`
    /// values, so a card cannot claim a newest entry the list it pushes does
    /// not show, and a page loaded in a list is on the card when the reader
    /// comes back.
    @State private var store: ParcelHistoryStore

    /// The parcel in its block, from Карта's map (#387) and, since
    /// 2026-11-06, from Риск's block (`RiskHistoryRoute`). Then «Ново
    /// мероприятие» and «Нова задача» are here, and the parcel's tasks.
    private let recordIn: ParcelInBlock?
    /// The parcel's outline, for the map at the top (owner, 2026-11-06).
    private let outline: Parcel?
    /// РЕКОЛТИ's and ПЛЕВЕЛИ's «Изтрий» (owner, 2026-11-06, #541), one for
    /// both lists, so a delete waiting in one is still hidden on return.
    @State private var removal: HistoryRemoval
    /// The assistant's analysis of the risk, asked (owner, 2026-11-07).
    @State private var analysing: RiskQuestion?
    /// A record the analysis prepared: opened once its sheet has gone, as
    /// from the assistant's own button.
    @State private var pendingEntry: PreparedEntry?
    @State private var preparedEntry: PreparedEntry?
    /// The pest thresholds for this year's crop (#636), and whether they are open.
    @State private var thresholds = AgroThresholdsStore()
    @State private var showingThresholds = false

    /// The «+» that is open, and which screen it is on (`creatingSheets`).
    @State private var creating: Creating?
    /// The soil analysis being corrected (agri-saas #4012).
    @State private var correctingSoil: SoilAnalysis?
    /// Who is signed in: which «+» to offer.
    @State private var people = CurrentUserStore.shared
    /// «Преименувай» (#667).
    @State private var renaming = false
    /// A season, an operation or an observation saved from its sheet.
    /// Played here, because the sheet closes on success (`WriteFeedback`).
    @State private var feedback = WriteFeedback()

    /// The parcel's risk reading, when opened from Карта (owner,
    /// 2026-10-29), and from Риск since 2026-11-07: the same screen either way.
    @State private var risk: ParcelRiskStore?
    /// «Риск» is folded until its title is pressed (owner, 2026-12-26).
    @State private var riskOpen = false
    /// Its readings over the last 14, 30 or 60 days (#562), with the risk.
    @State private var trend: RiskTrendStore?
    /// The rain since its satellite picture (owner, 2026-11-08), so a dry
    /// reading from before a wet week is read as old, not as dry.
    @State private var rain = RainSinceStore()
    /// Rain and temperature per day for the chart's menu (owner, 2026-11-16).
    @State private var weather = DailyWeatherStore()
    /// The parcel's tasks, from Карта (#462). One store for the card and
    /// the list it opens.
    @State private var tasks: ParcelTasksStore?
    /// The comments on the parcel's tasks and their closing notes (#465),
    /// part of its history, so from wherever the screen is opened.
    @State private var comments: ParcelCommentsStore
    /// Whether the parcel is in a nitrate vulnerable zone (agri-saas #3525),
    /// from wherever the screen is opened, as the comments are.
    @State private var nitrateZone: NitrateZoneStore
    /// The surface water near the parcel and the strips along it (agri-saas
    /// #3521), from wherever the screen is opened, as the zone is.
    @State private var waterStrips: WaterStripsStore
    /// The parcel's rules — the zone, water and slope answers combined on the
    /// server (agri-saas #3521) — shown inside the sections they belong to
    /// (`LandRuleLines`; owner, 2026-12-19).
    @State private var landRules: LandRulesStore
    /// The slope, drawn inside the field on the map with its details behind
    /// «i» (owner, 2026-12-18).
    @State private var slope: ParcelSlopeStore
    /// ДЗЕС 8 landscape features: confirm or delete here, redraw on the web
    /// (agri-saas #3576).
    @State private var landscape: LandscapeFeaturesStore
    @State private var showingSlope = false
    /// What the records mean for work here (agri-saas #4041).
    @State private var conclusions: FieldConclusionsStore

    init(parcelID: String, parcelName: String, recordIn: ParcelInBlock? = nil, outline: Parcel? = nil) {
        self.parcelName = parcelName
        self.parcelID = parcelID
        self.recordIn = recordIn
        self.outline = outline ?? recordIn?.parcel
        _store = State(initialValue: ParcelHistoryStore(parcelID: parcelID))
        // From Риск too (owner, 2026-11-07: "parcel risk accessed through the
        // risk section should open the same section as if entered through
        // history page"): the same screen whichever way it was reached.
        _risk = State(initialValue: recordIn == nil ? nil : ParcelRiskStore(parcelID: parcelID))
        _trend = State(initialValue: recordIn == nil ? nil : RiskTrendStore(parcelID: parcelID))
        _tasks = State(initialValue: recordIn == nil ? nil : ParcelTasksStore(parcelID: parcelID))
        _comments = State(initialValue: ParcelCommentsStore(parcelID: parcelID))
        _nitrateZone = State(initialValue: NitrateZoneStore(parcelID: parcelID))
        _waterStrips = State(initialValue: WaterStripsStore(parcelID: parcelID))
        _landRules = State(initialValue: LandRulesStore(parcelID: parcelID))
        _slope = State(initialValue: ParcelSlopeStore(parcelID: parcelID))
        _landscape = State(initialValue: LandscapeFeaturesStore(parcelID: parcelID))
        _removal = State(initialValue: HistoryRemoval(parcelID: parcelID))
        _conclusions = State(initialValue: FieldConclusionsStore(parcelID: parcelID))
    }

    var body: some View {
        content
            .inlineTitle(ParcelHistoryCopy.screenTitle)
            .asksAbout(.parcel(parcelID))
            // Once, on the screen, outside the List: a destination declared
            // inside a lazy row would come and go with the row.
            .navigationDestination(for: DrillIn.self) { list($0).floatingBack() }
            .navigationDestination(for: FieldCadastreRoute.self) {
                FieldCadastreView(locationID: $0.place.locationID, parcel: $0.place.parcel).floatingBack()
            }
            // EAGERLY, HERE — and cache-first through the store, which is
            // what makes reopening this screen instant on a bad connection.
            //
            // Deliberately not in the Риск list: fetching an archive per row
            // would be one request per parcel for data nobody asked to see,
            // on a connection this app assumes is poor.
            .task {
                if store.state.value == nil { await store.load() }
            }
            .task { _ = await people.load() }
            .task { await risk?.load() }
            // Once the reading's date is known, and again if it changes.
            .task(id: risk?.state.value?.acquiredDate) { await loadRain() }
            .task { await tasks?.load() }
            .task { if comments.state.value == nil { await comments.load() } }
            .task { if nitrateZone.state.value == nil { await nitrateZone.load() } }
            .task { if waterStrips.state.value == nil { await waterStrips.load() } }
            .task { if landRules.state.value == nil { await landRules.load() } }
            .task { if slope.state.value == nil { await slope.load() } }
            // A first look queues the parcel's scan; ask again while it runs.
            .task(id: landscape.answer?.scanPending) {
                if landscape.answer == nil { await landscape.load() }
                while landscape.answer?.scanPending == true, landscape.answer?.scannedAt == nil, !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(20))
                    await landscape.load()
                }
            }
            // Leaving inside the undo window sends the delete at once.
            .onDisappear { landscape.list.flush() }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if let going = landscape.list.undoable { LandscapeUndoBar(store: landscape, feature: going) }
            }
            .task { await thresholds.load() }
            // Again after a record or a task made here: it may be what it follows from.
            .task(id: store.state.value?.operations.items.count) { await conclusions.load() }
            .toolbar { addMenu }
            // On the screen, not on the row: a sheet on a list row goes when
            // the row scrolls away.
            .sheet(item: $analysing, onDismiss: {
                preparedEntry = pendingEntry
                pendingEntry = nil
            }) { asked in
                RiskAnalysisSheet(parcelID: parcelID, question: asked.text) { prepared in
                    pendingEntry = prepared
                    analysing = nil
                }
            }
            // Nothing to mark «Записано»: that conversation closed with its sheet.
            .sheet(item: $preparedEntry, onDismiss: FarmRecordAPI.removeGenerated) { entry in
                TreatmentEntryFlow(recorder: LiveTreatmentRecorder(), prefill: entry.draft) {}
            }
            .sheet(isPresented: $renaming) {
                if let block = recordIn, let parcel = store.state.value?.parcel {
                    ParcelRenameSheet(number: parcel.name, current: parcel.nickname) { name in
                        try await LocationsAPI.setDisplayName(locationID: block.locationID,
                                                              parcelID: parcelID, displayName: name)
                        store.applyNickname(name)
                    }
                }
            }
            .sheet(isPresented: $showingSlope) {
                if let measured = slope.state.value, measured.isMeasured {
                    // ДЗЕС 5 and the zone's slope rule, in their bands' sections.
                    SlopeDetailsSheet(words: SlopeWords(measured), landRules: landRules)
                }
            }
            .sheet(isPresented: $showingThresholds) {
                if let crop = thisYearsCrop {
                    ThresholdsSheet(cropName: crop.label, thresholds: thresholds.state.value?.for(crop.slug) ?? [])
                }
            }
            .sheet(item: $correctingSoil) { analysis in
                // Saved as a new one is: the same vibration, the same read again.
                SoilAnalysisSheet(parcelID: parcelID, editing: analysis, onSaved: creatingSheets(on: nil).onRecorded)
            }
            .modifier(creatingSheets(on: nil))
            .writeFeedback(feedback)
    }

    // MARK: - Making a new one

    /// What a «+» here makes (owner, 2026-11-06): "in each section there
    /// should be a '+' action button on the top right to create a new
    /// entry". РЕКОЛТИ a crop season, ДЕЙНОСТИ an operation, ПЛЕВЕЛИ a weed
    /// observation, Задачи a task for this parcel. In the screen's order.
    fileprivate enum Create: Hashable, CaseIterable {
        case season, yield, operation, weeds, soil, task

        var title: String {
            switch self {
            case .season: ParcelHistoryCopy.cropsAdd
            case .yield: ParcelHistoryCopy.yieldAdd
            case .operation: "Ново мероприятие"
            case .weeds: ParcelHistoryCopy.weedsAdd
            case .soil: ParcelHistoryCopy.soilAdd
            case .task: "Нова задача"
            }
        }

        var spoken: [String] {
            switch self {
            case .season: A11y.Spoken.addCrop
            case .yield: A11y.Spoken.addYield
            case .operation: A11y.Spoken.newOperation
            case .weeds: A11y.Spoken.addWeeds
            case .soil: A11y.spokenNames("Почвен анализ", "Анализ на почвата", "Soil analysis")
            case .task: A11y.Spoken.newTask
            }
        }

        /// A section's own; nil for «Коментари», which are written on tasks.
        init?(_ drillIn: DrillIn) {
            switch drillIn {
            case .seasons: self = .season
            case .operations: self = .operation
            case .weeds: self = .weeds
            case .tasks: self = .task
            case .comments: return nil
            }
        }
    }

    /// Who may, and from where.
    ///
    /// A season and an observation are the parcel's alone, so any writer
    /// may, from wherever the history was opened (`assertCanWrite`). An
    /// operation and a task need the parcel's block, which only Карта's
    /// map gives (`recordIn`): an operation is recorded IN a block, and a
    /// task's parcels are chosen by block. An operation for someone who may
    /// create one (`mayCreateOperations`, failing open, as the map's tap
    /// did); the rest for someone who may write, as «Задачи»'s + is.
    private func offers(_ kind: Create) -> Bool {
        switch kind {
        case .season, .yield, .weeds, .soil: people.user?.mayWrite ?? true
        case .operation: recordIn != nil && (people.user?.mayCreateOperations ?? true)
        case .task: recordIn != nil && (people.user?.mayWrite ?? true)
        }
    }

    /// A section list's «+», the rightmost item in its bar (`ScreenAction`).
    @ToolbarContentBuilder
    private func createAction(_ kind: Create?, on drillIn: DrillIn) -> some ToolbarContent {
        if let kind, offers(kind) {
            ScreenAction(title: kind.title, spoken: kind.spoken) {
                creating = Creating(kind: kind, on: drillIn)
            }
        }
    }

    /// The history's own «+», where «Ново мероприятие»'s wide bar was: a
    /// menu of what the person may make, as the screen's sections run, since
    /// one screen holds four sections. A section with nothing in it has no
    /// list to open, so this is the way to its first entry.
    @ToolbarContentBuilder
    private var addMenu: some ToolbarContent {
        let kinds = Create.allCases.filter(offers)
        if !kinds.isEmpty {
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    ForEach(kinds, id: \.self) { kind in
                        Button(kind.title) { creating = Creating(kind: kind, on: nil) }
                            .accessibilityInputLabels(kind.spoken)
                    }
                } label: {
                    Label("Добави", systemImage: "plus")
                }
                .accessibilityLabel("Добави")
                .accessibilityInputLabels(A11y.Spoken.add)
            }
        }
    }

    /// РЕКОЛТИ's «+»: two choices, «Култура» and «Добив» (owner,
    /// 2026-11-06: "For Rekolti the '+' sign should have 2 options - yield
    /// and crop").
    @ToolbarContentBuilder
    private var seasonsMenu: some ToolbarContent {
        if offers(.season) {
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    ForEach([Create.season, .yield], id: \.self) { kind in
                        Button(kind.title) { creating = Creating(kind: kind, on: .seasons) }
                            .accessibilityInputLabels(kind.spoken)
                    }
                } label: {
                    Label("Добави", systemImage: "plus")
                }
                .accessibilityLabel("Добави")
                .accessibilityInputLabels(A11y.Spoken.add)
            }
        }
    }

    /// One sheet's presence, on one screen.
    private func shows(_ kind: Create, on drillIn: DrillIn?) -> Binding<Bool> {
        Binding(get: { creating == Creating(kind: kind, on: drillIn) },
                set: { if !$0 { creating = nil } })
    }

    /// The sheets, presented from the screen the «+» is on: the history, or
    /// the section list pushed over it. One `creating`, read by each
    /// presenter only when it names that presenter, so the screen under a
    /// list never tries to present the same sheet as the list.
    private func creatingSheets(on drillIn: DrillIn?) -> CreatingSheets {
        CreatingSheets(
            season: shows(.season, on: drillIn), yield: shows(.yield, on: drillIn),
            operation: shows(.operation, on: drillIn),
            weeds: shows(.weeds, on: drillIn), soil: shows(.soil, on: drillIn), task: shows(.task, on: drillIn),
            parcelID: parcelID,
            recordIn: recordIn,
            seasons: store.state.value?.seasons.items ?? [],
            areaHa: outline?.areaHa,
            onRecorded: {
                feedback.saved()
                Task { await store.refresh() }
            },
            reloadTasks: { await tasks?.load() })
    }


    @ViewBuilder
    private var content: some View {
        switch store.state {
        case .loading:
            ProgressView(ParcelHistoryCopy.loading)
                .frame(maxWidth: .infinity, maxHeight: .infinity)

        case .failed(let message):
            // `.failed` means there was nothing cached to fall back on, so
            // this is the genuinely empty-handed case — the only one that
            // gets the error treatment and a way out. The risk is its own
            // read, so it stays above the failure rather than going with it.
            // Scrolls, as the loaded page does (#787): with the parcel's
            // sections above it the stack outgrew the screen, and «Назад»
            // and «Опитай отново» sat below its bottom edge, unreachable —
            // exactly when there is no signal on the field.
            ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                // The outline comes with the route, not the archive: shown
                // whether or not the archive could be read.
                if let outline, outline.geometry?.hasDrawableRing == true {
                    ParcelOutlineMap(parcel: outline, zoneInside: nitrateZone.state.value?.overlay,
                                     slopeLabel: SlopeWords.mapLabel(slope.state.value),
                                     onSlopeInfo: { showingSlope = true },
                                     landscape: landscape.features)
                        .padding(.horizontal, 20)
                        .padding(.top, 12)
                }
                if let risk {
                    riskSection(risk)
                        .padding(.horizontal, 20)
                        .padding(.top, 12)
                }
                if let tasks {
                    tasksCard(tasks, inList: false)
                        .padding(.horizontal, 20)
                        .padding(.top, 12)
                }
                commentsCard(inList: false)
                    .padding(.horizontal, 20)
                    .padding(.top, 12)
                NitrateZoneSection(store: nitrateZone, rules: landRules)
                    .padding(.horizontal, 20)
                    .padding(.top, 12)
                WaterStripsSection(store: waterStrips, rules: landRules)
                    .padding(.horizontal, 20)
                    .padding(.top, 12)
                LandscapeFeaturesSection(store: landscape, parcel: outline)
                    .padding(.horizontal, 20)
                    .padding(.top, 12)
                ErrorState(message: message) { await store.load() }
            }
            // Room for the floating «Назад» under the retry.
            .padding(.bottom, 80)
            }

        case .loaded(let archive, _):
            List {
                // Every row says how it sits on the page: the header and the
                // map plainly (`pageRow`), the rest in the boxes below. Nothing
                // wraps them all, so a box is never painted over from outside;
                // the per-list check in `FormSurfaceTests` sees each (#164).
                Group {
                    header(archive)
                    if let outline, outline.geometry?.hasDrawableRing == true {
                        ParcelOutlineMap(parcel: outline, zoneInside: nitrateZone.state.value?.overlay,
                                     slopeLabel: SlopeWords.mapLabel(slope.state.value),
                                     onSlopeInfo: { showingSlope = true },
                                     landscape: landscape.features)
                            .padding(.vertical, 4)
                            .formPageRow()
                    }
                }
                if let follows = conclusions.answer, follows.saysSomething {
                    FormListSection(FieldConclusions.title) { FieldConclusionRows(answer: follows) }
                }
                // Three boxes (owner, 2026-12-22): the land and the rules on
                // it; the care, with what threatens the field and what is
                // done to it; what it gave, season by season. The sections are
                // rows inside, under their own headings. The cards even for an
                // empty archive (owner, 2026-11-06): each opens onto its «+».
                FormListSection(ParcelHistoryCopy.land) {
                    if let fieldCadastre {
                        NavigationLink(value: fieldCadastre) {
                            Label(FieldCadastreWords.row, systemImage: "square.grid.3x3")
                        }
                        .accessibilityHint(FieldCadastreWords.rowHint)
                    }
                    NitrateZoneSection(store: nitrateZone, rules: landRules)
                    WaterStripsSection(store: waterStrips, rules: landRules)
                    LandscapeFeaturesSection(store: landscape, parcel: outline)
                }
                FormListSection(ParcelHistoryCopy.care) {
                    if let risk { riskSection(risk) }
                    SoilAnalysisSection(
                        analyses: archive.soil, isPartial: archive.soilIsPartial, mayWrite: offers(.soil),
                        onAdd: { creating = Creating(kind: .soil, on: nil) }, onEdit: { correctingSoil = $0 })
                    if let tasks { tasksCard(tasks, inList: true) }
                    commentsCard(inList: true)
                    cardRow(ParcelHistoryCard(title: ParcelHistoryCopy.operations, section: archive.operations,
                                              line: { $0.historyLine }), opens: .operations)
                    cardRow(ParcelHistoryCard(title: ParcelHistoryCopy.weeds, section: archive.weeds,
                                              line: { $0.historyLine }), opens: .weeds)
                }
                FormListSection(ParcelHistoryCopy.yield) {
                    cardRow(ParcelHistoryCard(title: ParcelHistoryCopy.seasons, section: archive.seasons,
                                              line: { $0.historyLine }), opens: .seasons)
                }
            }
            // The boxes' List (#801): plain, rows as short as their content.
            .formList()
            .pageBackground()
            // REFRESH LIVES HERE AND NOWHERE DEEPER.
            //
            // `refresh()` replaces the archive by design — stitching a fresh
            // first page onto pages read ten minutes ago produces a list with
            // a gap in the middle that nothing on screen could explain. On a
            // drill-in the same gesture would silently discard pages the
            // reader had just asked for, so the drill-ins have none.
            .refreshable {
                await PullToRefresh.bounded {
                    await store.refresh()
                    await tasks?.load()
                    await comments.load()
                    await nitrateZone.load()
                    await waterStrips.load()
                    await landRules.load()
                    await slope.load()
                    await landscape.load()
                }
            }
        }
    }

    // MARK: - Which parcel

    /// The parcel's name, and deliberately nothing else.
    ///
    /// `ParcelHistory.ParcelRef` also carries `cropType` — the CURRENT crop,
    /// one overwritten field with no year attached to it. The server is
    /// explicit that a client must not read that as part of the archive, and
    /// on a screen whose first card is a list of crops by harvest year it
    /// would read as exactly that. So it stays off: РЕКОЛТИ is the record,
    /// and the label on the parcel is not.
    ///
    /// The farmer's own name first (#667), with the field number under it —
    /// the number is what the ДНЕВНИК prints, so it stays in sight.
    private func header(_ archive: ParcelHistoryStore.Archive) -> some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text(archive.parcel.nickname ?? archive.parcel.name.recorded ?? parcelName)
                    .font(.headline)
                    .fixedSize(horizontal: false, vertical: true)
                if archive.parcel.nickname != nil {
                    Text(archive.parcel.name)
                        .font(.footnote)
                        .foregroundStyle(Palette.secondaryText)
                        .accessibilityLabel("номер \(archive.parcel.name)")
                }
            }
            Spacer()
            // «Преименувай», next to the name (owner, 2026-11-17, #667). Needs
            // the block — the parcel route is under it — so only from a block.
            if recordIn != nil, people.user?.mayWrite ?? false {
                Button { renaming = true } label: {
                    Label("Преименувай", systemImage: "pencil")
                        .labelStyle(.iconOnly)
                }
                .buttonStyle(.borderless)
                .accessibilityInputLabels(A11y.Spoken.rename)
            }
        }
        .formPageRow()
    }

    // MARK: - Risk

    /// «Риск», the parcel's reading as Риск shows it (`ParcelRiskReadings`),
    /// above the archive: what the field looks like now, then what was done
    /// to it. Nothing while it loads; a failure is one quiet line, as on Риск.
    /// Folded at first, as the zone and the landscape elements are.
    @ViewBuilder
    private func riskSection(_ risk: ParcelRiskStore) -> some View {
        switch risk.state {
        case .loading:
            EmptyView()
        case .failed(let message):
            VStack(alignment: .leading, spacing: 6) {
                FoldingTitle("Риск", font: ParcelHistoryCopy.sectionTitleFont, open: $riskOpen)
                if riskOpen {
                    Text(message)
                        .font(.footnote)
                        .foregroundStyle(Palette.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.vertical, 6)
        case .loaded(let reading, let freshness):
            VStack(alignment: .leading, spacing: 16) {
                // Behind «ⓘ» by the title: the reading below is one button
                // (it asks the assistant), which can hold no button of its own.
                FoldingTitle("Риск", font: ParcelHistoryCopy.sectionTitleFont, open: $riskOpen,
                             explains: [RiskExplanation.moistureNote])
                if riskOpen { riskDetails(reading, freshness) }
            }
            .padding(.vertical, 6)
        }
    }

    /// Four parts under their own small headings (owner, 2026-11-16:
    /// "too dense, it needs logical split for clarity"): what the
    /// satellite read, what that means, how even the field is, and
    /// the period. Each tap target is its own in the list row (a row
    /// with several controls needs them `.borderless`, or the whole
    /// row is one button): the reading asks the assistant for a short
    /// analysis (owner, 2026-11-07) while it is on; the chart's menu
    /// and period take their own taps; the analysis link says it in
    /// words.
    @ViewBuilder
    private func riskDetails(_ reading: ParcelRisk, _ freshness: Freshness?) -> some View {
        if AssistantAPI.analysesRisk {
            Button { analysing = RiskQuestion(text: question(reading, freshness)) } label: {
                riskReading(reading, freshness)
            }
            // `.plain`: its own tap area in the row as `.borderless`
            // gives, without tinting the readings in the accent.
            .buttonStyle(.plain)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(riskSpoken(reading, freshness))
            .accessibilityHint("Отваря кратък анализ от Агрент")
            .accessibilityAddTraits(.isButton)
        } else {
            riskReading(reading, freshness)
                // One stop, said from the values, as a Риск row is.
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(riskSpoken(reading, freshness))
        }
        if let trend {
            riskPart("Във времето") {
                RiskTrendView(store: trend, weather: weather, place: parcelCentre.map {
                    (latitude: $0.latitude, longitude: $0.longitude)
                })
            }
        }
        // What to look for on this year's crop and when treating
        // pays (#636, owner 2026-11-17): the crop the РЕКОЛТИ record
        // names for this year; nothing without one.
        if let crop = thisYearsCrop, thresholds.state.value?.for(crop.slug).isEmpty == false {
            Button { showingThresholds = true } label: {
                HStack(spacing: 4) {
                    Image(systemName: "ladybug")
                    Text(ThresholdWords.riskRow(crop.label))
                    Image(systemName: "chevron.right").font(.caption2)
                }
                .font(.footnote.weight(.medium))
                .foregroundStyle(Palette.Gold.text)
            }
            .buttonStyle(.borderless)
            .accessibilityInputLabels(A11y.spokenNames("Прагове", "Вредители", "Thresholds"))
        }
        if AssistantAPI.analysesRisk {
            Button { analysing = RiskQuestion(text: question(reading, freshness)) } label: {
                HStack(spacing: 4) {
                    Image(systemName: "sparkles")
                    Text("Кратък анализ от Агрент")
                    Image(systemName: "chevron.right").font(.caption2)
                }
                .font(.footnote.weight(.medium))
                .foregroundStyle(Palette.Gold.text)
            }
            .buttonStyle(.borderless)
            .accessibilityInputLabels(A11y.spokenNames("Кратък анализ", "Анализ", "Analysis"))
        }
    }

    /// This year's crop from РЕКОЛТИ, for the thresholds row (#636).
    private var thisYearsCrop: (slug: String, label: String)? {
        AgroThresholds.thisYearsCrop(store.state.value?.seasons.items ?? [])
    }

    /// One part of «Риск» under its own small heading.
    private func riskPart<Content: View>(_ title: String, @ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionTitle(title, font: .subheadline.weight(.semibold))
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func riskReading(_ reading: ParcelRisk, _ freshness: Freshness?) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            riskPart("Сега") {
                ParcelRiskReadings(risk: reading, freshness: freshness)
                // Beside the picture's date, which is what it qualifies.
                if let words = rainWords(reading) {
                    Label(words, systemImage: "cloud.rain")
                        .font(.footnote)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            // The app's own reading of the pair (owner, 2026-11-07), above
            // the assistant's longer one: the meaning first, its caveats
            // smaller under it.
            let meaning = explanation(reading, freshness)
            if let first = meaning.first {
                riskPart("Какво означава") {
                    Text(first)
                        .font(.subheadline)
                        .fixedSize(horizontal: false, vertical: true)
                    ForEach(Array(meaning.dropFirst().enumerated()), id: \.offset) { _, caveat in
                        Text(caveat)
                            .font(.footnote)
                            .foregroundStyle(Palette.secondaryText)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            // How even the field is (#562 stage 2), over the visible part:
            // a line per finding.
            let field = evenness(reading)
            if !field.isEmpty {
                riskPart("В полето") {
                    ForEach(Array(field.enumerated()), id: \.offset) { _, line in
                        Text(line)
                            .font(.subheadline)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }

    private func riskSpoken(_ reading: ParcelRisk, _ freshness: Freshness?) -> String {
        // In steps: one long `+` chain is more than CI's type checker will
        // solve in its time limit.
        var clauses: [String?] = ["Риск"]
        clauses += ParcelRiskReadings.spoken(reading, freshness)
        clauses.append(rainWords(reading))
        clauses += explanation(reading, freshness).map { Optional($0) }
        clauses += evenness(reading).map { Optional($0) }
        return A11y.sentence(clauses)
    }

    private func rainWords(_ reading: ParcelRisk) -> String? {
        guard let mm = rain.millimetres, let day = reading.acquired else { return nil }
        return RainSinceWords.text(mm, after: day)
    }

    /// The parcel's middle, from the outline the route carries.
    private var parcelCentre: CLLocationCoordinate2D? {
        guard let outline, outline.isDrawable else { return nil }
        return MKCoordinateRegion(fitting: [outline])?.center
    }

    private func loadRain() async {
        guard let day = risk?.state.value?.acquired, let centre = parcelCentre else { return }
        await rain.load(latitude: centre.latitude, longitude: centre.longitude, after: day)
    }

    private func evenness(_ reading: ParcelRisk) -> [String] {
        var sentences = reading.withinField.map { RiskWithinField.sentences($0, mean: reading.ndvi) } ?? []
        // Where in the field (#562 stage 2b); nothing when it cannot say.
        if let weakest = reading.weakest.flatMap(RiskWithinField.weakest) { sentences.append(weakest) }
        return sentences
    }

    private func explanation(_ reading: ParcelRisk, _ freshness: Freshness?) -> [String] {
        RiskExplanation.sentences(vegetation: reading.vegetation, moisture: reading.moisture,
                                  stale: FarmRiskView.acquisition(reading, freshness)?.isStale ?? false)
    }

    /// The question for the assistant, from what this screen holds.
    private func question(_ reading: ParcelRisk, _ freshness: Freshness?) -> String {
        let archive = store.state.value
        return RiskAnalysisQuestion.text(
            parcel: archive?.parcel.nickname ?? archive?.parcel.name ?? parcelName, risk: reading, freshness: freshness,
            trend: trend?.state.value.flatMap { RiskTrendWords.change($0) },
            rain: rainWords(reading),
            seasons: archive?.seasons.items ?? [], operations: archive?.operations.items ?? [],
            weeds: archive?.weeds.items ?? [])
    }

    // MARK: - The three cards

    /// Which list a card opens (agrent-ios#194): a VALUE on the stack's path,
    /// because the stack this screen is pushed onto takes values only — see
    /// `RoutedStack`. Its own type and destination, declared on this screen
    /// rather than as an `AppRoute`: the lists share this screen's store,
    /// which nothing outside the screen should hold.
    fileprivate enum DrillIn: Hashable { case seasons, operations, weeds, tasks, comments }

    /// «Парцели в блока» (owner, 2026-12-07, #743): for a field with an
    /// outline that names its settlement. Never for a MECHANISATOR, whom the
    /// server keeps off the cadastre.
    private var fieldCadastre: FieldCadastreRoute? {
        guard let recordIn, !(people.user?.isOperator ?? false),
              recordIn.parcel.geometry?.hasDrawableRing == true,
              CadastreQuery.fieldSettlement(of: recordIn.parcel) != nil else { return nil }
        return FieldCadastreRoute(place: recordIn)
    }

    fileprivate struct Creating: Equatable {
        let kind: Create
        let on: DrillIn?
    }

    /// The list a card opens, over the same store the cards read, with its
    /// section's «+».
    private func list(_ drillIn: DrillIn) -> some View {
        sectionList(drillIn)
            .toolbar {
                if drillIn == .seasons {
                    seasonsMenu
                } else {
                    createAction(Create(drillIn), on: drillIn)
                }
            }
            .modifier(creatingSheets(on: drillIn))
    }

    @ViewBuilder
    private func sectionList(_ drillIn: DrillIn) -> some View {
        switch drillIn {
        case .seasons:
            ParcelHistorySectionList(
                title: ParcelHistoryCopy.seasons,
                parcelName: parcelName,
                part: .seasons,
                store: store,
                section: { $0.seasons },
                line: { $0.historyLine },
                removal: removal,
                target: { HistoryRemoval.Target($0) },
                parcelID: parcelID,
                edit: { .season($0) },
                areaHa: outline?.areaHa
            )
        case .operations:
            ParcelHistorySectionList(
                title: ParcelHistoryCopy.operations,
                parcelName: parcelName,
                part: .operations,
                store: store,
                section: { $0.operations },
                line: { $0.historyLine }
            )
        case .weeds:
            ParcelHistorySectionList(
                title: ParcelHistoryCopy.weeds,
                parcelName: parcelName,
                part: .weeds,
                store: store,
                section: { $0.weeds },
                line: { $0.historyLine },
                removal: removal,
                target: { HistoryRemoval.Target($0) },
                parcelID: parcelID,
                edit: { .weeds($0) }
            )
        case .tasks:
            if let tasks {
                ParcelTasksView(parcelName: parcelName, store: tasks)
            }
        case .comments:
            ParcelCommentsView(parcelName: parcelName, store: comments, parcelID: parcelID)
        }
    }

    // MARK: - Tasks

    /// «Задачи»: the newest current task and how many there are, opening
    /// both tabs. Nothing while it loads; a failure is one quiet line, as
    /// «Риск» above it.
    ///
    /// `inList` is false above a failed archive, where the card is a link
    /// outside a List: plain, or the link's tint turns its text gold, and
    /// with a chevron of its own, as no row draws one there.
    @ViewBuilder
    private func tasksCard(_ tasks: ParcelTasksStore, inList: Bool) -> some View {
        switch tasks.state {
        case .loading:
            EmptyView()
        case .failed(let message):
            VStack(alignment: .leading, spacing: 6) {
                SectionTitle(ParcelTasksCard.title, font: ParcelHistoryCopy.sectionTitleFont)
                Text(message)
                    .font(.footnote)
                    .foregroundStyle(Palette.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.vertical, 4)
        case .loaded(let list, _):
            summaryCard(ParcelTasksCard(list), opens: .tasks, inList: inList)
        }
    }

    // MARK: - Comments

    /// «Коментари»: the newest comment or closing note, and how many, opening
    /// them all. Quiet while it loads and on a failure, as «Задачи» is.
    @ViewBuilder
    private func commentsCard(inList: Bool) -> some View {
        switch comments.state {
        case .loading:
            EmptyView()
        case .failed(let message):
            VStack(alignment: .leading, spacing: 6) {
                SectionTitle(ParcelCommentsCard.title, font: ParcelHistoryCopy.sectionTitleFont)
                Text(message)
                    .font(.footnote)
                    .foregroundStyle(Palette.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.vertical, 4)
        case .loaded(let list, _):
            summaryCard(ParcelCommentsCard(list), opens: .comments, inList: inList)
        }
    }

    /// A summing card and its push, when there is something to push to.
    @ViewBuilder
    private func summaryCard(_ card: some ParcelSummaryCard, opens drillIn: DrillIn, inList: Bool) -> some View {
        if !card.isTappable {
            summaryCardBody(card, chevron: false)
        } else if inList {
            NavigationLink(value: drillIn) { summaryCardBody(card, chevron: false) }
        } else {
            NavigationLink(value: drillIn) { summaryCardBody(card, chevron: true) }
                .buttonStyle(.plain)
        }
    }

    /// The history cards' look (`cardBody`), for a summing card's values.
    private func summaryCardBody(_ card: some ParcelSummaryCard, chevron: Bool) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                SectionTitle(card.title, font: ParcelHistoryCopy.sectionTitleFont)
                Spacer(minLength: 8)
                if let count = card.count {
                    Text(count)
                        .font(.footnote)
                        .foregroundStyle(Palette.secondaryText)
                }
                if chevron {
                    Image(systemName: "chevron.right")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Palette.secondaryText)
                }
            }
            if !card.line.text.isEmpty {
                Text(card.line.text)
                    .font(.headline)
                    .lineLimit(card.headlineLimit)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if !card.line.detailText.isEmpty {
                Text(card.line.detailText)
                    .font(.footnote)
                    .foregroundStyle(Palette.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.vertical, 4)
        // One stop, spoken from the values, as the history cards are.
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(card.spoken)
    }

    /// A card, and a push only when there is something to push to.
    ///
    /// An empty section renders the same card WITHOUT the link — so no
    /// chevron, no highlight, nothing that reads as a promise. Pushing to an
    /// empty list is the same broken promise as a disabled button.
    @ViewBuilder
    private func cardRow(_ card: ParcelHistoryCard, opens drillIn: DrillIn) -> some View {
        if card.isTappable {
            NavigationLink(value: drillIn) { cardBody(card) }
        } else {
            cardBody(card)
        }
    }

    private func cardBody(_ card: ParcelHistoryCard) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                SectionTitle(card.title, font: ParcelHistoryCopy.sectionTitleFont)
                Spacer(minLength: 8)
                // THE COUNT, OR NOTHING AT ALL.
                //
                // Nothing is the usual case: the envelope carries no total,
                // so a count is only available for a section that arrived
                // whole. See `ParcelHistoryCard` for why « 100+ » would be a
                // claim this data cannot support, and why no footnote is
                // offered in its place.
                if let count = card.count {
                    Text(count)
                        .font(.footnote)
                        .foregroundStyle(Palette.secondaryText)
                }
            }

            if let newest = card.newest {
                if !newest.text.isEmpty {
                    Text(newest.text)
                        .font(.headline)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if !newest.detailText.isEmpty {
                    Text(newest.detailText)
                        .font(.footnote)
                        .foregroundStyle(Palette.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } else {
                Text(ParcelHistoryCopy.emptySection)
                    .font(.footnote)
                    .foregroundStyle(Palette.secondaryText)
            }
        }
        .padding(.vertical, 4)
        // ONE STOP PER CARD, SPOKEN FROM THE VALUES.
        //
        // `children: .combine` would read the rendered text, which carries
        // the « · » between a year and its crop — "2026 middle dot Пшеница".
        // The separator is typography and has no business in the audio
        // channel, which is the lesson `A11y` was written to hold.
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(A11y.sentence(
            [card.title, card.count] + (card.newest?.parts ?? [ParcelHistoryCopy.emptySection])
        ))
    }
}

/// The history's «+» sheets, on whichever screen presents them: a crop
/// season and a weed observation for the parcel, «Ново мероприятие» for the
/// parcel in its block, and «Нова задача» with the parcel chosen
/// (`NewTaskComposer`, which opens the task it makes on this stack).
private struct CreatingSheets: ViewModifier {
    @Binding var season: Bool
    @Binding var yield: Bool
    @Binding var operation: Bool
    @Binding var weeds: Bool
    @Binding var soil: Bool
    @Binding var task: Bool
    let parcelID: String
    let recordIn: ParcelInBlock?
    /// For «Добив»: the year's own row, and a total's area.
    let seasons: [CropSeason]
    let areaHa: Double?
    /// A season, an observation or an operation saved: the archive again.
    let onRecorded: () -> Void
    let reloadTasks: @MainActor () async -> Void

    func body(content: Content) -> some View {
        content
            .sheet(isPresented: $season) {
                NewCropSeasonSheet(parcelID: parcelID, onSaved: onRecorded)
            }
            .sheet(isPresented: $yield) {
                NewCropSeasonSheet(parcelID: parcelID, forYield: true, seasons: seasons, areaHa: areaHa,
                                   onSaved: onRecorded)
            }
            // The same «Нов запис» as Дневник's (#608), opened on this parcel:
            // its crop chosen and the parcel ticked. It used to be a form of
            // its own, which the owner found did not match.
            .sheet(isPresented: $operation, onDismiss: FarmRecordAPI.removeGenerated) {
                if let recordIn {
                    TreatmentEntryFlow(recorder: LiveTreatmentRecorder(), preselect: [recordIn.parcel.id],
                                       cropValue: recordIn.parcel.storedCrop, onSaved: onRecorded)
                }
            }
            .sheet(isPresented: $weeds) {
                NewWeedObservationSheet(parcelID: parcelID, onSaved: onRecorded)
            }
            .sheet(isPresented: $soil) { SoilAnalysisSheet(parcelID: parcelID, onSaved: onRecorded) }
            .newTaskComposer(isPresented: $task, preset: recordIn, reload: reloadTasks)
    }
}

/// The assistant's question about a parcel's risk, as a sheet's item.
struct RiskQuestion: Identifiable {
    let id = UUID()
    let text: String
}

