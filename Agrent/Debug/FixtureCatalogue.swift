#if DEBUG
import Foundation

/// WHICH RECORDED PAYLOAD ANSWERS WHICH REQUEST.
///
/// Pure — a path and a query in, a file name out, no network and no bundle —
/// so the table can be checked by the unit suite rather than by looking at a
/// screenshot and deciding it looks right. `FixtureSeamTests` walks every
/// entry, loads the file it names and decodes it with the SAME function the
/// app calls on that route, so a fixture that would fail to decode on a
/// screen fails in CI instead.
///
/// ── The keys come from the app's own path builders ──
///
/// Not from string literals. `JournalAPI.listPath`, `LocationsAPI.itemsPath`
/// and the rest are the exact strings `APIClient.send` is handed, so a route
/// that moves takes its fixture with it and cannot half-move. The one thing
/// spelled out by hand is the location id inside the parcels path, and
/// `FixtureSeamTests` holds that against `locations-list.json` rather than
/// trusting it.
///
/// ── Two buckets, because the query matters on exactly one route ──
///
/// `/units` and `/units?measure=RATE` are different lists — 4 rate units
/// against 20, and the 20 include `kg`, `ha`, `t` and `%`, none of which is a
/// dose rate (`LocationsAPI.rateUnitsPath`). So a query-sensitive lookup runs
/// first. Everywhere else the query is paging or filtering that a single
/// recorded page cannot honour anyway, and matching on the path alone is what
/// lets one fixture answer `?limit=50` and `?limit=50&cursor=…` alike.
///
/// ── What is deliberately absent ──
///
/// Every write route, and every read this repo has no payload for: the agro
/// tile routes, every parcel's history but SYNTH-1's, the task detail of every task but the one
/// field operation (#138, below), the insurance catalogue, every Тенденции
/// price other than Табло's wheat, and every news filter other than
/// «Всички». They are answered `501 NO_FIXTURE` by `FixtureURLProtocol` and
/// the screen shows the ordinary server-error state. A screenshot of that is
/// a true report; a fabricated 200 would not be.
///
/// The parcel-line MARK is a write like any other here: 501 `WRITE_REFUSED`.
/// A 5xx reads as the server being unwell, so a tap on «Готово» under the
/// seam would keep the mark on the phone, and every replay would meet the
/// same 501 — nothing leaves the process either way. The harness taps none
/// regardless: a real mark deducts stock and files a ДНЕВНИК row, and the
/// first one is the owner's.
///
/// Табло, Новини, Риск and Админ WERE on that list until agrent-ios#115 put
/// the screenshot harness on this seam. They now have SYNTHETIC payloads —
/// invented, and labelled as invented in `Tests/Fixtures/README.md` — which
/// is a different claim from "recorded": what those four captures evidence
/// is layout, contrast and Dynamic Type over a payload of the right SHAPE,
/// not what the live tenant holds.
enum FixtureCatalogue {
    /// The only location `locations-list.json` contains.
    ///
    /// A request for any other location's parcels is answered `NO_FIXTURE`,
    /// which is the honest answer: in the fixture world that location does
    /// not exist.
    static let fixtureLocationID = "loc_synthetic_1"

    /// The only conversation `exchange-thread.json` holds, and the first row
    /// of `exchange-threads.json`. Any other thread id is `NO_FIXTURE`, for
    /// the reason above.
    ///
    /// Every messaging WRITE — open, send, read, close, block, unblock,
    /// retract — stays absent from this table and is answered 501
    /// `WRITE_REFUSED`. A conversation screen under the seam therefore sees
    /// its automatic mark-read fail, and must swallow that as it would in
    /// production.
    static let fixtureThreadID = "thr_synthetic_1"

    /// The three parcels `locations-parcels.json` holds, each with its own
    /// Риск reading (agrent-ios#115).
    ///
    /// One fixture PER parcel rather than one for all three, because
    /// `FarmRiskStore.readRisks` asks once per row and a shared answer would
    /// photograph three identical chips — which is exactly the screen whose
    /// three levels, the stale-reading caveat and the «Няма отчет» absence
    /// the checklist wants to see side by side. Spelled by hand for the same
    /// reason `fixtureLocationID` is; `FixtureSeamTests` holds them against
    /// the parcels file.
    ///
    /// ── The ids carry `_`, which is what found agrent-ios#122 ──
    ///
    /// `analysisPath` used to escape `_` and `url(for:)` escaped the `%`
    /// again, so the wire carried `par%255Fholes` while `url.path` decoded it
    /// back to the builder's string and this table matched anyway — the seam
    /// could not see the bug it was routing around. `_` now passes through
    /// untouched, and `byPath` keys on the DECODED path (see `decodedPath`),
    /// which is what `FixtureURLProtocol` compares against.
    /// The one FIELD OPERATION the fixtures hold — `tasks-list.json`'s third
    /// row — whose detail and parcel lines are served (agrent-ios#138), so
    /// A11yShots can photograph a task with lines in all three states. Every
    /// other task id but `fixtureTaskID` stays `NO_FIXTURE`. Spelled by hand for the reason
    /// `fixtureLocationID` is; `FixtureSeamTests` holds it against the files.
    static let fixtureFieldOperationTaskID = "tsk_fixture_fieldop"
    /// The journal fixture's one treatment (`journal-list.json`), read by its
    /// handle for «Виж на картата» (#399).
    static let fixtureTreatmentHandle = "tg_fixture_1"
    /// Its one harvest (`journal-list.json`'s last row), for «Коригирай» on
    /// other work (#439).
    static let fixtureHarvestHandle = "tg_fixture_harvest"

    /// `tasks-list.json`'s row 1, a plain `TASK` with linked parcels — for
    /// the parcels map every other kind of task has (agrent-ios#177).
    static let fixtureTaskID = "tsk_fixture_2"
    /// The personal conversation the fixtures answer (#593).
    static let fixtureDirectID = "dmc_synthetic_1"

    /// The synthetic tractor in `machines-list.json` (#574).
    static let fixtureTractorID = "ast_fixture_tractor"

    static let fixtureRiskParcels: [(parcelID: String, fixture: String)] = [
        ("par_holes", "risk-analysis-holes"),
        ("par_simple", "risk-analysis-simple"),
        ("par_nogeom", "risk-analysis-nogeom"),
    ]

    /// Routes whose QUERY changes which payload is correct. Consulted first.
    ///
    /// Prices and news joined `units-rate` here for #115, and for its reason:
    /// the query names WHICH commodity and WHICH category. Matched on the path
    /// alone, Тенденции's maize chart would draw the wheat fixture under the
    /// word «Царевица» and Новини's «Политика» filter would show market news
    /// — screenshots that look fine and are wrong. Only the exact request the
    /// captured screens make (Табло's wheat over three months, Новини's
    /// unfiltered first page) is answered; any other is `NO_FIXTURE`.
    static let byPathAndQuery: [String: String] = table([
        (LocationsAPI.rateUnitsPath, "units-rate"),
        (TrendsAPI.pricesPath(.wheat, range: .month3), "trends-prices"),
        // #417: the board filtered to Плевен from the map, so the screenshot
        // shows the filter's own answer rather than the unfiltered board.
        (ExchangeAPI.listingsPath(ExchangeQuery(regions: ["BG-15"])), "exchange-listings-pleven"),
        // #409: Тенденции opens on 1 год. The same payload, because the
        // screenshot is of the screen's shape — one price, one line, one row
        // — not of a year's numbers.
        (TrendsAPI.pricesPath(.wheat, range: .year1), "trends-prices"),
        // What the curve slides back over: five years, the older part from
        // another source.
        (TrendsAPI.pricesPath(.wheat, range: .all), "trends-prices-all"),
        (TrendsAPI.newsPath(.all), "trends-news"),
        // agrent-ios#231: the feed for the fixture person's topics, exactly
        // as `NewsStore` asks for it — sorted, no search, first page.
        (TrendsAPI.newsPath(tags: ["subsidies", "wheat"], query: nil, cursor: nil), "trends-news-mine"),
        // agrent-ios#245: «Култура»'s last sheet for the calculator fixture's
        // first crop, as `NewCostView` asks for it. Without the query this is
        // the overhead payload, which is `costs-defaults` on the path alone.
        (CostsAPI.cropDefaultsPath("WHEAT"), "costs-defaults-crop"),
        // agrent-ios#323: «Ферми» as it opens, unfiltered. A search or a
        // filter is another question, and `NO_FIXTURE` is its true answer.
        (FarmDirectoryAPI.searchPath(FarmDirectoryQuery()), "farm-directory"),
        // Борса's search for «Синтетично» (2026-10-24): a name, so `q=`. The
        // same answer, since the screenshot is of the «Ферми» section's shape.
        (FarmDirectoryAPI.searchPath(FarmDirectoryQuery(text: "Синтетично")), "farm-directory"),
        // agrent-ios#365: Членове's pending invitations, the members PATH
        // with `?view=invites`. Here, by its query, or the members payload
        // would answer it.
        (AdminAPI.invitesPath, "admin-invites"),
        // agrent-ios#384: «Ново мероприятие»'s step two, the one crop's
        // parcels, by the query that names the crop.
        (ParcelsByCropAPI.path(crop: "Wheat"), "parcels-by-crop-wheat"),
        // P9.8 «Канали»: the wheat channel's first page and one question's
        // thread, as the screens ask for them. Invented posts and people.
        (ChannelsAPI.feedPath("ch_wheat"), "channel-feed"),
        (ChannelsAPI.repliesPath("cp_q1"), "channel-replies"),
        // #562: SYNTH-1's last 14 days, as the history opens. Another period
        // is another question, and `NO_FIXTURE` is its true answer. One
        // cloudy pass, so the screenshot shows the line's break.
        (RiskTrendAPI.path("par_holes", days: 14), "risk-history-holes"),
        // #633: the agronomic calendar by region, the compiled МЗХ dataset in
        // the API's shape (public sources, nothing personal).
        (AgroCalendarAPI.path(region: .north), "agro-calendar-north"),
        (AgroCalendarAPI.path(region: .south), "agro-calendar-south"),
        // #638: national yields and support rates, the server's own answer
        // (public МЗХ figures, nothing personal).
        (AgroBenchmarksAPI.path, "agro-benchmarks"),
        // #635: МЗХ's field-campaign progress, the server's own answer for the
        // 05.11.2026 bulletin (public national figures, nothing personal).
        (CampaignProgressAPI.path, "agro-progress"),
        // #636: pest and disease thresholds, the server's own answer.
        (AgroThresholdsAPI.path, "agro-thresholds"),
        // #574: the synthetic tractor's day, as «Машини» opens it: today.
        (MachinesAPI.trackPath(fixtureTractorID, day: BgDate.isoDay(Date())), "machine-track"),
        (MachinesAPI.workedPath(fixtureTractorID, day: BgDate.isoDay(Date())), "machine-worked"),
        // #711: the national cadastre, for the two numbers the A11yShots
        // search types that the fixture farm does not have (SYNTH-1 is
        // 00000.1.1). One found, one not. Another set of numbers is another
        // question, and `NO_FIXTURE` is its true answer: the screen then says
        // the cadastre was not heard on, never that a number does not exist.
        (CadastreAPI.lookupPath(ids: ["00000.2.5", "00000.9.9"]), "cadastre-lookup"),
    ]) { $0 }

    /// Routes matched on the path alone.
    static let byPath: [String: String] = table([
        (MeAPI.path, "auth-me"),
        // #458: «Ортофотокарта»'s flight date and the physical blocks, by
        // path whatever the box asked for. Synthetic: the fixture farm's
        // bounds, invented numbers. Its tiles stay `NO_FIXTURE`, so the
        // screenshot shows the plain ground the map draws with no photo.
        (OrthophotoAPI.coveragePath(.init(minLon: 0, minLat: 0, maxLon: 1, maxLat: 1)), "ortho-coverage"),
        (OrthophotoAPI.blocksPath(.init(minLon: 0, minLat: 0, maxLon: 1, maxLat: 1)), "ortho-blocks"),
        (JournalAPI.listPath, "journal-list"),
        (LocationsAPI.listPath, "locations-list"),
        (LocationsAPI.parcelsPath(fixtureLocationID), "locations-parcels"),
        // One invented marker beside the synthetic parcels (#805). Adding,
        // editing and removing one are writes, answered 501.
        (FarmMarkersAPI.listPath, "map-markers"),
        // «По землища», which «Карта» opens on (#843): the fixture farm's three
        // parcels by an invented землище, for the current year.
        (FieldsReportAPI.path(year: nil), "fields-by-district"),
        (LocationsAPI.itemsPath, "items"),
        // agri-saas #4007: what a treatment would take from «Склад»: more
        // than is there. Invented, whatever the dose asked for.
        (InventoryAPI.usePreviewPath("itm_fixture_7"), "stock-use-preview"),
        // agri-saas #4036: a harvest inside a spray's period, and one spray with
        // none recorded. Invented, whatever parcels are asked about.
        (WaitingPeriodAPI.path, "waiting-period"),
        // agri-saas #4041: a planned harvest too early and a dose over the register's. Invented.
        (FieldConclusionsAPI.path, "field-conclusions"),
        // agri-saas #4037: three invented products, and two things that do not agree.
        (ProductRegisterAPI.productsPath, "register-products"),
        (ProductRegisterAPI.checkPath, "register-check"),
        // #905 «Склад»: five invented products in six lots — one of them
        // under its minimum, one below zero, one without a price — and every
        // unit, for «Нова доставка». A count and a price are writes: 501.
        (InventoryAPI.lotsPath(), "inventory-lots"),
        // One of them alone: a count reads its lot again before it is sent.
        (InventoryAPI.lotPath("lot_fixture_2"), "inventory-lot"),
        (InventoryAPI.unitsPath, "units"),
        // #906: a farm that has never counted. Saving one is a write: 501.
        (InventoryAPI.countPath, "inventory-count"),
        // agrent-ios#384: the farm's crops for «Ново мероприятие». ONE crop,
        // so the flow chooses it as it would on a one-crop farm.
        (ParcelsByCropAPI.path, "parcels-by-crop"),
        // agrent-ios#399: the journal treatment's summary, whose one task is
        // the field-operation fixture's, so «Виж на картата» draws its lines.
        (TreatmentAPI.treatmentPath(fixtureTreatmentHandle), "treatment-summary"),
        // agrent-ios#392: «Коригирай»'s prefill for the same treatment. Its
        // PUT, the correction, is a write: `WRITE_REFUSED`, as every write.
        (TreatmentCorrectionAPI.definitionPath(fixtureTreatmentHandle), "treatment-definition"),
        // agri-saas #2292: its corrections, one, so «Корекции» shows.
        (TreatmentCorrectionAPI.correctionsPath(fixtureTreatmentHandle), "treatment-corrections"),
        // #439, agri-saas #2375: the harvest's prefill. Its PUT is a write.
        (ActivityCorrectionAPI.definitionPath(fixtureHarvestHandle), "activity-definition"),
        (WorkItemAPI.listPath, "tasks-list"),
        // #471: «Известия», three synthetic notifications, two unread, one
        // linking to the fixture task. Marking read is a write: refused.
        (NotificationsAPI.listPath, "notifications-list"),
        // #507: «Какво помни асистентът», three synthetic points. Forgetting
        // and correcting are writes: refused, as every write.
        (AssistantMemoryAPI.path, "assistant-memory"),
        // #528: «Промоции», three synthetic offers: one asked already, one of
        // a kind this build doesn't know. Asking is a write: refused.
        (PromotionsAPI.listPath, "promotions-list"),
        // #536: a synthetic farm's public page, as Борса's directory names it.
        (PublicFarmAPI.path("sintetichno-stopanstvo"), "public-farm"),
        // #529: the superuser's console, a draft, a live ПРЗ offer with
        // enquiries and an expired one, and two suppliers. Every write is
        // refused, as every write is.
        (AdminPromotionsAPI.listPath, "admin-promotions"),
        (AdminPromotionsAPI.companiesPath, "admin-companies"),
        // «Кой е питал» on the live one: a message, and one the server could
        // not read (null), which the screen must call a fault.
        (AdminPromotionsAPI.leadsPath("apromo_live"), "admin-promotion-leads"),
        // #521: three synthetic past conversations, one without a question.
        (AssistantMemoryAPI.conversationsPath, "assistant-conversations"),
        // #525: one of them opened, its start left out and one turn unread.
        (AssistantMemoryAPI.conversationPath("conv_fixture_spray"), "assistant-conversation-spray"),
        // #468: «Документи», a synthetic library in every state a row can
        // be in, and its settings. Previews have no fixture (`NO_FIXTURE`),
        // and every write is refused as every write is.
        (DocumentsAPI.listPath, "documents-list"),
        (DocumentsAPI.settingsPath, "documents-settings"),
        // #465: the person's own queue, for a mechanisator's one screen, and
        // the field operation's parcels, for the numbers on its map.
        (FarmTasksAPI.queuePath, "farm-tasks-mine"),
        (WorkItemAPI.parcelsPath(fixtureFieldOperationTaskID), "task-parcels-fieldop"),
        // #462: SYNTH-1's tasks, for its «Задачи» card from Карта: two
        // current, two in the archive. Synthetic.
        (WorkItemAPI.parcelTasksPath("par_holes"), "parcel-tasks"),
        // #465: SYNTH-1's comments, a comment and a closing note. Synthetic.
        (ParcelCommentsAPI.path("par_holes"), "parcel-comments"),
        // SYNTH-1's archive (owner, 2026-11-06), for the history's sections
        // and their «+»: two seasons, one spray, one walk. Synthetic.
        (ParcelHistoryAPI.historyPath(parcelID: "par_holes"), "parcel-history"),
        (CalculatorAPI.path, "calculator-sample"),
        (CostsAPI.defaultsPath, "costs-defaults"),
        (CostsAPI.machineryPath, "costs-machinery"),
        // The calculator's «Разходи» (owner, 2026-10-29, gold titles): three
        // synthetic costs. Its POST is a write and stays `WRITE_REFUSED`.
        (CostsAPI.listPath, "costs-list"),
        // #503: the same five, summed as agri-saas #2656 sums them.
        (CostsAPI.summaryPath, "costs-summary"),
        (ExchangeAPI.listingsPath, "exchange-listings"),
        (ExchangeAPI.myListingsPath, "exchange-my-listings"),
        (ExchangeAPI.threadsPath, "exchange-threads"),
        (ExchangeAPI.threadPath(fixtureThreadID), "exchange-thread"),
        // ── Added for agrent-ios#115, so A11yShots can run on the seam ──
        //
        // Every screen the harness photographs from the menu — Риск, Новини,
        // Табло, Админ — used to be `NO_FIXTURE` here, which was right while
        // nothing photographed them under the seam: an error state is a true
        // report. Once the harness moved onto the seam those captures would
        // have been four pictures of «Грешка от сървъра», so each GET they
        // make got a SYNTHETIC payload. Provenance in Tests/Fixtures/README.md.
        //
        // Админ's invites view (`AdminAPI.invitesPath`) is the same PATH as
        // the members list, so it sits in `byPathAndQuery` with its own
        // fixture (#365); answered from here it would get the members.
        (AdminAPI.membersPath, "admin-members"),
        (AdminAPI.farmProfilePath, "admin-farm-profile"),
        (FarmRiskAPI.leadsPath, "insurance-leads"),
        (DashboardAPI.agPath, "dashboard-ag"),
        (DashboardAPI.taskTrendPath(days: DashboardAPI.DefaultWindow.tasks), "dashboard-task-trend"),
        (DashboardAPI.fieldBriefingPath, "dashboard-field-briefing"),
        // #715: «Ново от МЗХ», four invented documents — one with no title,
        // two with no summary, one from last year. The path alone: `limit`
        // asks for at most that many, which one recorded list answers.
        (MzhDocumentsAPI.path, "mzh-documents"),
        // agrent-ios#138: one field-operation task, its detail and its lines.
        (WorkItemAPI.detailPath(fixtureFieldOperationTaskID), "task-detail-fieldop"),
        (FieldOperationAPI.detailPath(fixtureFieldOperationTaskID), "field-operation-detail"),
        // agrent-ios#177: a plain task, its detail and its parcels.
        (WorkItemAPI.detailPath(fixtureTaskID), "task-detail-task"),
        (WorkItemAPI.parcelsPath(fixtureTaskID), "task-parcels"),
        // agrent-ios#179 stage 3: the person's farms, for Профил's list. A GET
        // only — the POST on the same path is a write, answered 501 as every
        // write is.
        (FarmsAPI.farmsPath, "me-farms"),
        // agrent-ios#231: Новини's tag catalogue and the person's topics.
        // GETs only — choosing a topic is a PUT, answered 501 as every write.
        (TrendsAPI.newsTagsPath, "trends-news-tags"),
        (NewsPreferencesAPI.path, "news-preferences"),
        // agrent-ios#258: the superuser's prices form. The GET only — the
        // day's prices (POST) and a clear (DELETE) are writes to every
        // farm's prices, answered 501 as every write is.
        (AdminPricesAPI.path, "admin-price-overrides"),
        // agrent-ios#323: «Публичен профил», a published page. The draft's
        // GET only — every write on it is answered 501, and the A6 card
        // (a GET below it) has no fixture: A11yShots never taps it.
        (FarmBrandAPI.draftPath, "farm-brand"),
        // #574 «Машини»: three invented machines, two trackers, the register.
        // GETs only — adding or removing a tracker is a write, answered 501.
        (MachinesAPI.listPath, "machines-list"),
        (MachinesAPI.trackersPath, "machine-trackers"),
        (MachinesAPI.assetsPath, "assets-list"),
        // A task's machine and where it was last heard from, and the
        // mechanisator's notice of which machines are tracked.
        (MachinesAPI.trackedPath, "machines-tracked"),
        (MachinesAPI.taskAssetsPath(fixtureTaskID), "task-machines"),
        (MachinesAPI.taskMachinePath(fixtureTaskID), "task-machine"),
        // P9.8: the channel directory. GETs only; posting, replying,
        // resolving and joining are writes, answered 501.
        (ChannelsAPI.listPath, "channels-list"),
        // «Пчелари (ЕПОРД)» (#780): no notices yet, so the walk starts a new
        // one. Saving it is a write, answered 501; its PREVIEW is answered
        // from `epord-preview.json` by the seam (a read: the server composes
        // the notice and stores nothing).
        (EpordAPI.listPath, "epord-notices"),
        // «Пръскания (Excel)»: the count and what is missing. The file is not served.
        (SprayRecordsAPI.path(2026), "spray-records"),
        // The task library (#824): three standard tasks and one invented farm
        // template. Saving and deleting a template are writes, answered 501.
        (TaskLibraryAPI.listPath, "task-templates"),
        // No name yet: the composer asks «Как да Ви наричаме?». Saving it is
        // a write, answered 501.
        (ChannelsAPI.profilePath, "channel-profile"),
        // #580 «Вдъхновение»: an invented two-chapter book, never a real text.
        (LibraryAPI.listPath, "library-books"),
        (LibraryAPI.bookPath("sintetichna-kniga"), "library-book"),
        // #593 personal messages: an invented request from «Синтетична ферма»
        // and an older conversation with no name. GETs only — sending,
        // answering and marking read are writes, answered 501.
        (DirectMessagesAPI.inboxPath, "dm-inbox"),
        (DirectMessagesAPI.conversationPath(fixtureDirectID), "dm-conversation"),
    ] + fixtureRiskParcels.map { (FarmRiskAPI.analysisPath($0.parcelID), $0.fixture) }
    ) { decodedPath(split($0).path) }

    /// A builder's path as `url.path` will report it.
    ///
    /// Builders return the PERCENT-ENCODED path (`URLEscape`), and
    /// `FixtureURLProtocol` looks up `url.path`, which is DECODED. For every id
    /// the fixtures use today the two spellings are identical; decoding here
    /// keeps them identical for an id that escapes to something else.
    static func decodedPath(_ path: String) -> String {
        path.removingPercentEncoding ?? path
    }

    /// The person and the farm list as a MECHANISATOR (#465), answered
    /// instead of the owner's when the seam runs with
    /// `UITestSeam.operatorArgument`. By the fixture they replace, so the
    /// routes stay in the tables above, once.
    static let operatorOverrides: [String: String] = [
        "auth-me": "auth-me-operator",
        "me-farms": "me-farms-operator",
    ]

    /// The person with the assistant's flag on (#483), answered instead of
    /// the owner's when the seam runs with `UITestSeam.assistantArgument`.
    static let assistantOverrides: [String: String] = [
        "auth-me": "auth-me-assistant",
    ]

    /// Every fixture the table can name, for the test that proves each one
    /// exists in the bundle and decodes.
    static var allFixtureNames: [String] {
        (Array(byPathAndQuery.values) + Array(byPath.values) + Array(operatorOverrides.values)
            + Array(assistantOverrides.values)).sorted()
    }

    /// The fixture that answers this request, or nil for "nothing recorded
    /// here".
    static func fixtureName(path: String, query: String?) -> String? {
        let path = inFixtureFarm(path)
        let full = query.map { "\(path)?\($0)" } ?? path
        let name = byPathAndQuery[full] ?? byPath[path]
        if UITestSeam.isOperator, let name, let swapped = operatorOverrides[name] { return swapped }
        if UITestSeam.isAssistant, let name, let swapped = assistantOverrides[name] { return swapped }
        return name
    }

    /// A farm path with NO farm in it, read as the fixture world's one farm.
    ///
    /// The tables are static, built on first use from the app's own path
    /// builders — and since #192 a builder with no farm open builds
    /// `/api/t//…` rather than the pinned farm's path (`FarmPath`). Built
    /// before the seam opened its farm, or in a unit test that opens none, a
    /// key would otherwise name no farm. Only the EMPTY farm is read this way:
    /// a path for any other farm stays itself, and is `NO_FIXTURE`.
    static func inFixtureFarm(_ path: String) -> String {
        let unscoped = FarmPath.prefix + "/"
        guard path.hasPrefix(unscoped) else { return path }
        return FarmPath.root(for: Config.pinnedFarmSlug) + "/" + path.dropFirst(unscoped.count)
    }

    /// `"/a/b?c=d"` → `(path: "/a/b", query: "c=d")`.
    ///
    /// The app's path constants carry their query inline, and
    /// `APIClient.url(for:)` splits them exactly this way before sending. The
    /// table has to split them too, or `byPath` would hold a key spelled
    /// `/api/t/agrent/journal?limit=50` that no `url.path` can ever equal.
    static func split(_ pathAndQuery: String) -> (path: String, query: String?) {
        let parts = pathAndQuery.split(separator: "?", maxSplits: 1,
                                       omittingEmptySubsequences: false)
        let query = parts.count > 1 && !parts[1].isEmpty ? String(parts[1]) : nil
        return (String(parts[0]), query)
    }

    /// Build a dictionary and REFUSE a duplicate key.
    ///
    /// A Swift dictionary literal traps on a duplicate, which would be a
    /// crash on first use with no indication of which two routes collided.
    /// Two paths can genuinely collapse onto one key here — `/units` and
    /// `/units?measure=RATE` differ only in the part `byPath` throws away —
    /// so the collision is a real possibility rather than a theoretical one,
    /// and it is worth a message naming both fixtures.
    private static func table(
        _ entries: [(String, String)], key: (String) -> String
    ) -> [String: String] {
        var result: [String: String] = [:]
        for (pathAndQuery, fixture) in entries {
            let k = inFixtureFarm(key(pathAndQuery))
            if let existing = result[k] {
                preconditionFailure(
                    "Two fixtures claim \(k): \(existing) and \(fixture). "
                    + "If they differ only by query string, the second belongs "
                    + "in byPathAndQuery."
                )
            }
            result[k] = fixture
        }
        return result
    }
}
#endif
