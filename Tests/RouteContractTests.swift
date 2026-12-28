import XCTest
@testable import Agrent

/// Every path the app builds must be a route agri-saas serves (agrent-ios#132).
///
/// ── The defect this exists for ──
///
/// #130: agri-saas#1087 moved the vegetation tiles from
/// `/agro/<index>-tiles?locationId=` to `/agro/locations/{locationId}/
/// <index>-tiles`. The app kept calling the old shape, it 404'd, `tiles` came
/// back nil, and the overlay silently never mounted until the owner saw it on
/// a phone. Both repos' suites were green: each only checks its own callers,
/// and a rename is invisible from either side alone.
///
/// ── What it checks against ──
///
/// `Tests/Contract/agri-saas-routes.txt`, a SNAPSHOT of agri-saas's own
/// `src/generated/route-inventory.json`, stamped with the agri-saas commit it
/// came from (`scripts/refresh-agri-saas-routes.sh`). A snapshot and not a
/// live fetch: the server changes daily and a fetch would redden unrelated
/// PRs here on the other repo's schedule. Staleness is the scheduled job's
/// problem (`.github/workflows/agri-saas-routes.yml`), not every PR's.
///
/// Four outcomes per app path:
///
///   live, documented    — in openapi.json. Fine.
///   live, undocumented  — real, on agri-saas's undocumented baseline. Fine;
///                         239 of 368 routes are in this state, including
///                         `/api/auth/token/refresh`, which every launch hits.
///   retired             — FAILS, quoting the server's `reason`.
///   absent              — FAILS. The #130 class.
///
/// It checks the PATH, not the method. The inventory carries no methods for
/// undocumented routes, so a method check could cover a third of them at
/// most, and #130 was a path defect.
///
/// ── How "every path the app builds" is made honest ──
///
/// The list below calls each builder by hand, so it can fall behind the app.
/// Two source scans fail when it does: every path-shaped string literal under
/// `Agrent/` must be produced by some listed builder in the same file
/// (`testEveryPathLiteralIsCoveredByTheEnumeration`), and every `…Path`
/// builder must be named here (`testEveryPathBuilderIsEnumerated`). Fully
/// literal paths (`AuthClient`'s, `APIClient`'s refresh) need no builder and
/// are checked straight from the source.
final class RouteContractTests: XCTestCase {

    /// The farm the builders are evaluated under. Since #192 a builder with
    /// no farm open names NO farm (`/api/t//…`) rather than the pinned one, so
    /// a farm is opened for every test here, and `template` turns exactly
    /// this slug back into `{tenantSlug}`. `built` is evaluated once, lazily,
    /// inside a test — always under this farm.
    static let farm = "route-contract-farm"
    private var saved: Farm?

    override func setUp() {
        super.setUp()
        saved = ActiveFarm.shared.farm
        ActiveFarm.shared.set(Farm(slug: Self.farm, name: nil))
    }

    override func tearDown() {
        ActiveFarm.shared.set(saved)
        super.tearDown()
    }

    // MARK: - Fixtures

    private static let root = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent()

    private static func read(_ relative: String) throws -> String {
        try String(contentsOf: root.appendingPathComponent(relative), encoding: .utf8)
    }

    /// NextAuth endpoints the app calls, if it ever does.
    ///
    /// `/api/auth/[...nextauth]` is a catch-all, EXCLUDED from agri-saas's
    /// inventory on purpose — listing it would make every `/api/auth/<typo>`
    /// look served. So a NextAuth path the app calls on purpose goes here,
    /// by name, with a line saying why. Empty today: sign-in is the native
    /// flow (`/api/auth/native/*`, `/api/auth/token/refresh`), which are
    /// ordinary routes and in the inventory.
    private static let nextAuthAllowlist: Set<String> = []

    /// Routes the app calls BEFORE agri-saas serves them: the server side is
    /// an open PR, so the vendored snapshot cannot contain them yet.
    ///
    /// ── Why an allowlist, and not a snapshot refreshed from the PR branch ──
    ///
    /// The snapshot's claim is "agri-saas serves this", stamped with a commit.
    /// Refreshed from an unmerged branch it would claim a route production
    /// does not serve, stamped with a commit that may never land — and the
    /// scheduled job, which reads the script's `REF`, would contradict it
    /// on its next run. This list states the truth instead: the app calls a
    /// route that is NOT served yet, on purpose, and only where a 404 (or
    /// NextAuth's catch-all refusing it) is a harmless outcome.
    ///
    /// SELF-EXPIRING: `testPendingRoutesAreStillPending` fails once the
    /// snapshot serves the route, so the refresh that brings it in must also
    /// take it off this list. An entry cannot outlive its reason.
    ///
    /// Empty from agri-saas main a3df5f0, which served
    /// `/api/auth/native/revoke` (agri-saas#1206), until P4.4 (#193) — and
    /// empty again from b46192f, which serves both of P4.4's:
    /// `/api/auth/terms` (#1412) and `/api/auth/native/apple` (#1404), each
    /// taken off once live by `/api/health` ancestry.
    ///
    /// Empty again from agri-saas main 0699750: #226's task-scoped weed route
    /// (`/tasks/{taskId}/weed-observations`, agri-saas #1434) sat here until
    /// `/api/health` carried it (a11e72163, 2026-10-08) and was taken off by
    /// the refresh that brought it in.
    ///
    /// From 2026-10-08: Новини's two new routes (#231), built against
    /// agri-saas's written contract (#1446, merged as docs) before the server
    /// serves them. Until it does, the catalogue and the person's topics are
    /// a 404 and the feed shows everything, unfiltered — the state of a
    /// person who chose nothing. #231 merges only once `/api/health` carries
    /// both. The catalogue (`/trends/news/tags`, agri-saas #1480) was taken
    /// off by the refresh from main a4d00ab, once `/api/health` (264aa36dc,
    /// 2026-10-09) carried it. The person's topics followed with agri-saas
    /// #1578 (46aaae619, 2026-10-10), so the list is empty again.
    ///
    /// Empty again from agri-saas main 475000d: the superuser's daily prices
    /// (#258), built against agri-saas #1587's written contract before the
    /// server served it, sat here until `/api/health` carried agri-saas #1618
    /// (e4f567145, 2026-10-11) and were taken off by the refresh that brought
    /// them in. Админ still offers «Цени» to nobody until a farm's row says
    /// `isPlatform`, which none does before the owner creates the platform
    /// farm.
    ///
    /// Empty again from agri-saas main 9fb89a3: the Apple second-factor code
    /// (#274), built against agri-saas #1649's OpenAPI diff before the server
    /// served it, came off with the refresh from the merge that brought
    /// `/api/auth/native/mfa` in. Its PR merged only once `/api/health`
    /// carried #1649.
    ///
    /// Empty again from agri-saas main 96d695d: «Ново мероприятие»'s save and
    /// its read by handle (#293), drafted against agri-saas #1758's spec
    /// while that PR was open, came off with the refresh from its merge. The
    /// draft merged only once `/api/health` carried #1758.
    ///
    /// Empty again from agri-saas main 98ce46b: «Изтегли PDF» on a saved
    /// treatment (#293), built against agri-saas #1822 while that PR was
    /// open, came off with the refresh after its merge. «Нов запис» opened
    /// the treatment form only once `/api/health` carried #1822 (765fc4020,
    /// 2026-10-14).
    ///
    /// Empty again from agri-saas main 686bbfb: «Коригирай» on pruning,
    /// cultivation and a harvest (#439), built against agri-saas #2375 while
    /// that PR was open, came off with the refresh from its merge. The PR
    /// (#445) merged only once `/api/health` carried #2375 (2026-10-26).
    ///
    /// Empty again from agri-saas main b7b8e7f: «Ортофотокарта» (#458), built
    /// against the shape proposed to backend 1, came off with the refresh
    /// from agri-saas #2425's merge. The PR (#459) merged only once
    /// `/api/health` carried it (2026-10-27).
    ///
    /// Empty again from agri-saas main 4743a68: a parcel's tasks from
    /// Карта (#462), built against the shape agreed with backend 1, came
    /// off with the refresh from agri-saas #2462's merge. The PR (#463)
    /// merged only once `/api/health` carried it (2026-10-29).
    ///
    /// Empty again from agri-saas main 38fc372: a parcel's comments (#465),
    /// built against agri-saas #2476 while that PR was open, came off with
    /// the refresh from its merge. The PR (#467) merged only once
    /// `/api/health` carried it (2026-10-30).
    ///
    /// Empty again from agri-saas main 8cc4408: «Документи» (#468), built
    /// against agri-saas #2495's agreed shape step by step, came off as each
    /// step went live; the Drive copy (step 4, #2573) last, live 2026-10-31.
    ///
    /// Empty again from agri-saas main 324f7ba: the assistant's stream
    /// (#483), built against agri-saas #2578's agreed contract, came off with
    /// the refresh once #2599 was live (2026-11-01).
    ///
    /// Empty again from agri-saas main 3611e9b: the invoice read (#482),
    /// built against backend 1's agreed contract, came off with the refresh
    /// once agri-saas #2604 was live (2026-11-01).
    ///
    /// Empty again from agri-saas main 154a39f: the usage events (#493), built
    /// against backend 1's frozen contract, came off with the refresh once
    /// agri-saas #2658 was live (2026-11-01).
    ///
    /// Empty again from agri-saas main 071d614: «Промоции» (#528), built
    /// against backend 1's agreed contract, came off with the refresh once
    /// agri-saas #2744 was live (2026-11-05).
    ///
    /// And empty again from agri-saas main 59c2e98: a farm's public page as
    /// JSON (#536) came off once agri-saas #2786 was merged (2026-11-06).
    ///
    /// Empty again from agri-saas main 257a5b3: a parcel's readings over a
    /// period (#562) came off with the refresh once agri-saas #2839 was live
    /// (2026-11-07).
    private static let pendingServerRoutes: [String: String] = [
        // Until the refresh that brings it in.
        "/api/account/read-receipts": "agri-saas #3859: the «Видяно» switch",
        "/api/t/{tenantSlug}/journal/conclusions": "agri-saas #4041: what follows for a field",
        "/api/t/{tenantSlug}/journal/waiting-period": "agri-saas #4036: the sprays before a harvest",
        "/api/t/{tenantSlug}/journal/register-products": "agri-saas #4037: the register's names",
        "/api/t/{tenantSlug}/journal/register-check": "agri-saas #4037: a spraying beside the register",
        // «Машини» (#574), built against agri-saas #2948's contract (owner,
        // 2026-11-09) — off this list by the refresh that brings them in.
        // `/machines`, `/track` and `/worked` came off with agri-saas main
        // 0716a16, once stage 3a (4810e91) was live (2026-11-12); the three
        // `farm-tasks` reads with main f529bd6, once stage 3b (bd13985) was
        // live the same day; unlinking with main c1d8a78, once agri-saas
        // #3038 (0ee0eee) wrote a task's machines (#586, 2026-11-13).
        "/api/t/{tenantSlug}/machines/trackers": "agri-saas #2948: the tracker register",
        "/api/t/{tenantSlug}/machines/trackers/{id}": "agri-saas #2948: removing a tracker",
        // Google and Apple on an existing account (agri-saas #3872) and the
        // ЕИК added later (#3874) came off with agri-saas main 84a7251
        // once both were live (2026-12-24).
        // The parcel map's lookup by number (#711) came off with agri-saas
        // main 4c6800a, once #3310 was live (2026-12-03).
        // «Наклон на улица» (agri-saas #3597) came off with agri-saas main
        // 19ee15f, once #3599 had merged (2026-12-18).
        // A block's shapefile packs with the block in the path (#782) came
        // off with agri-saas main fd72bcc, once #3622 had merged (2026-12-19).
        // The СЕУ pack for selected ФБ (#796) came off with agri-saas main
        // 7618b63, once #3632 had merged (2026-12-19).
        // The farm's own logo for the gold «Дом» button (#802) came off with
        // agri-saas main f4395dd, once #3634 had merged (2026-12-20).
        // What a treatment takes from «Склад» (agri-saas #4007) and the soil
        // analysis with its report (#4012) came off with agri-saas main
        // 0b5cf47, once #4022 was live (2026-12-27).
    ]

    /// Files whose `/x` literals are not API paths at all.
    private static let notAPIPaths: [String: String] = [
        // The web app's page routes the bottom tabs map onto, compared with
        // `/api/account/bottom-tabs` values. Never requested.
        "AppSurface.swift": "web page routes, not API paths",
        // The site's own pages, shown in the app (#910). The one API path
        // there is written whole and checked as it is.
        "FarmWebAddress.swift": "web page routes, not API paths",
        // The usage page's screen names (#493): the web's page routes as
        // `surface` values, sent in a body. Never requested.
        "UsageSurface.swift": "web page routes as usage-event surfaces, not API paths",
        // The web's privacy notice, opened in Safari from «Изтрий профила».
        "DeleteAccountView.swift": "the web's /privacy page, not an API path",
        // The same notice, beside the consent «Поискай оферта» asks for (#528).
        "PromotionLeadSheet.swift": "the web's /privacy page, not an API path",
        // The notice, the terms and the contact page, from «Профил» (#853).
        "PolicyLinks.swift": "the web's /privacy, /terms and /dsa-contact pages, not API paths",
        // A farm's public page (#323), opened in Safari and shared.
        "PublicProfileLink.swift": "the public page /f/{handle}, not an API path",
        // The mechanisator invitation (P10.5): the server answers a root-relative
        // `/invite/{token}` page link, and the app accepts only that prefix.
        "ReferralsAPI.swift": "the web's /invite/{token} page, not an API path",
        // An assistant link (#483) read as a web page link, the way a
        // notification's is (`PushLink`). Never requested.
        "AssistantModels.swift": "a web page link for PushLink, not an API path",
        // «Почва»: the web page an assistant soil answer links to, which the
        // phone matches to open its own screen (agri-saas #3251). Never
        // requested; the guide's API path in the same file is still checked.
        "SoilGuide.swift": "the web's /knowledge/soil page, not an API path",
        // The record on screen, told to the assistant as the web names its
        // page (#909): templates, never requested.
        "OnScreen.swift": "the web page templates of the open record, not API paths",
        // The assistant's page context for a parcel (owner, 2026-11-07):
        // agri-saas's page TEMPLATE, never requested.
        "RiskAnalysisSheet.swift": "the web page template /t/[tenantSlug]/parcels/[parcelId], not an API path",
        // Open-Meteo's own forecast path, on its host (owner, 2026-11-06).
        "WindFieldSource.swift": "Open-Meteo's /v1/forecast, a third-party host, not agri-saas",
        // The rain since a parcel's picture (owner, 2026-11-08), the same host.
        "RainSince.swift": "Open-Meteo's /v1/forecast, a third-party host, not agri-saas",
        "DailyWeather.swift": "Open-Meteo's /v1/forecast, a third-party host, not agri-saas",
        "Rainfall.swift": "Open-Meteo's /v1/forecast, a third-party host, not agri-saas",
    ]

    // MARK: - Every path the app builds
    //
    // Ids are their own TEMPLATE NAMES in braces. `URLEscape.segment` escapes
    // the braces and `template(_:)` decodes them back, so a built path reads
    // `/api/t/{tenantSlug}/locations/{locationId}/parcels` — the spec's form,
    // with this app's parameter names. Query values are arbitrary; the query
    // is stripped before matching, as the server's router ignores it.

    private struct Built {
        let file: String
        let path: String
    }

    private static let built: [Built] = {
        let loc = "{locationId}", parcel = "{parcelId}", id = "{id}"
        var all: [(String, [String])] = [
            ("CurrentUser.swift", [MeAPI.path]),
            // A person's farms, outside any one farm (#179).
            ("FarmsAPI.swift", [FarmsAPI.farmsPath, FarmsAPI.eikCheckPath]),
            // Sign in with Apple and in-app terms acceptance (#193, P4.4).
            ("AppleSignIn.swift", [AppleSignIn.path, AppleSignIn.codePath]),
            ("PasskeyAPI.swift", [PasskeyAPI.signInOptionsPath, PasskeyAPI.signInPath, PasskeyAPI.listPath,
                                   PasskeyAPI.addOptionsPath, PasskeyAPI.removePath("{passkeyId}")]),
            // Google and Apple on an existing account (agri-saas #3872).
            ("SignInMethodsAPI.swift", [SignInMethodsAPI.listPath, SignInMethodsAPI.connectPath,
                                        SignInMethodsAPI.answerApplePath, SignInMethodsAPI.completePath,
                                        SignInMethodsAPI.removePath("{provider}")]),
            ("TermsAcceptance.swift", [TermsAPI.currentPath, TermsAPI.acceptPath]),
            // agri-saas #3463: spending an access key, and the platform's keys.
            ("AccessKey.swift", [AccessKeyAPI.path]),
            // agri-saas OD33: declaring the minimum age (18+).
            ("AgeConfirmation.swift", [AgeConfirmationAPI.path]),
            ("AccessKeysAdminAPI.swift", [AccessKeysAdminAPI.listPath, AccessKeysAdminAPI.revokePath("{id}")]),
            // The Админ account card's picture. The app no longer BUILDS this
            // path — it follows a root-relative `avatarUrl` from `/me` — but
            // it still CALLS it, so the route is held here in the shape the
            // spec documents for that value (`getUserAvatar`). A server that
            // retired it would leave every uploaded avatar on initials.
            ("AccountAvatar.swift", ["/api/account/avatar/{userId}"]),
            // Changing or removing that picture from Профил (#333).
            ("AccountPicture.swift", [AccountPicture.path]),
            // The farm's own logo, for the gold «Дом» button (#802).
            ("FarmLogo.swift", [FarmLogoStore.path(for: "{tenantSlug}")]),
            ("SessionReset.swift", [SessionRevocation.path]),
            // A farm's second factor, asked for in the app (#689).
            ("FarmSecondFactor.swift", [FarmSecondFactorAPI.verifyPath(in: "{tenantSlug}")]),
            // This phone's APNs token, per farm (#272).
            ("PushAPI.swift", [PushAPI.subscriptionsPath(in: "{tenantSlug}")]),
            // Who a farm's work can be given to (#371, #372).
            ("AssignableUsersAPI.swift", [AssignableUsersAPI.path]),
            // «Покани земеделец» (P10.5): the referral read/ensure, and the
            // mechanisator invitation, which is the staff invite (agri-saas #3651).
            ("ReferralsAPI.swift", [ReferralsAPI.path, MechanisatorInviteAPI.path]),
            // The beekeepers' notices prepared for ЕПОРД (#780, agri-saas #3638).
            // A farm's map markers (#805, agri-saas #3661).
            ("FarmMarkersAPI.swift", [FarmMarkersAPI.listPath, FarmMarkersAPI.markerPath(id), FarmMarkersAPI.photoPath(id)]),
            ("EpordAPI.swift", [EpordAPI.listPath, EpordAPI.previewPath, EpordAPI.noticePath(id),
                                EpordAPI.blockPath(id, "{blockId}")]),
            // The task library (#824, agri-saas #3656): the library and a
            // farm template.
            ("TaskLibraryAPI.swift", [TaskLibraryAPI.listPath, TaskLibraryAPI.templatePath(id)]),
            // «Документи» (#468): the list, settings, a document, its bytes,
            // a Drive retry, and the farm's Google connect for the copy.
            ("DocumentsAPI.swift", [
                DocumentsAPI.listPath, DocumentsAPI.settingsPath, DocumentsAPI.documentPath(id),
                DocumentsAPI.contentPath(id), DocumentsAPI.driveCopyPath(id),
            ]),
            ("GoogleDriveConnect.swift", [GoogleDriveConnect.connectPath]),
            // «Склад» (#905): the lots page by page, one lot, a count, a
            // delivery, and every unit.
            ("InventoryAPI.swift", [
                InventoryAPI.lotsPath(), InventoryAPI.lotsPath(cursor: id), InventoryAPI.lotPath("{lotId}"),
                InventoryAPI.productPath("{itemId}"), InventoryAPI.usePreviewPath("{itemId}"),
                InventoryAPI.adjustPath("{lotId}"), InventoryAPI.receiptsPath, InventoryAPI.unitsPath,
            ]),
            // A parcel's comments and closing notes (#465).
            ("ParcelCommentsAPI.swift", [ParcelCommentsAPI.path(parcel),
                                         ParcelCommentsAPI.notePath(parcel, "{commentId}")]),
            // Whether a parcel is in a nitrate vulnerable zone (agri-saas #3525).
            ("NitrateZoneAPI.swift", [NitrateZoneAPI.path(parcel)]),
            // The water near a parcel and the strips along it (agri-saas #3521).
            ("WaterStripsAPI.swift", [WaterStripsAPI.path(parcel)]),
            // «Какво важи» — the rules that apply to a parcel (agri-saas #3521).
            ("LandRulesAPI.swift", [LandRulesAPI.path(parcel)]),
            // The slope, as a label inside the field on its map (agri-saas #3539).
            ("ParcelSlopeAPI.swift", [ParcelSlopeAPI.path(parcel)]),
            // ДЗЕС 8 landscape features: the list and drawing one, confirm/delete/kind, and a redraw (agri-saas #3576, #3619).
            ("LandscapeFeaturesAPI.swift", [LandscapeFeaturesAPI.path(parcel), LandscapeFeaturesAPI.featurePath("{featureId}"),
                                            LandscapeFeaturesAPI.geometryPath("{featureId}")]),
            // The shapefile packs, the farm's and a block's (#782).
            ("ExportsAPI.swift", [ExportsAPI.previewPath(nil), ExportsAPI.seuPath(nil), ExportsAPI.terminalPath(nil),
                                  ExportsAPI.previewPath("{locationId}"), ExportsAPI.seuPath("{locationId}"),
                                  ExportsAPI.terminalPath("{locationId}"),
                                  ExportsAPI.seuBlocksPreviewPath, ExportsAPI.seuBlocksPath]),
            // «Наклон на улица»: a street search, and one street's slope (agri-saas #3597).
            ("StreetSlopeAPI.swift", [StreetSlopeAPI.searchPath("Шипка, София"), StreetSlopeAPI.slopePath("{osmId}")]),
            // «Известия» (#471): the list and marking one read.
            ("NotificationsAPI.swift", [NotificationsAPI.listPath, NotificationsAPI.readPath(id)]),
            // The usage page's events (#493), to the farm they happened in.
            ("UsageEvents.swift", [UsageEvents.path(farm: "{tenantSlug}")]),
            ("AssistantAPI.swift", [AssistantAPI.streamPath]),
            ("FileKindAPI.swift", [FileKindAPI.path]),
            ("DeliveryNote.swift", [DeliveryNoteAPI.path]),
            ("SoilReportReader.swift", [SoilReportAPI.path]),
            ("TableImport.swift", [TablesAPI.readPath, TablesAPI.savePath]),
            ("FirstCount.swift", [InventoryAPI.countPath]),
            // «Промоции» (#528): the list, a farm's request, and a picture
            // from the server's own route.
            // The superuser's console (#529): promotions, a picture, a
            // leaflet's read, and the suppliers.
            ("AdminPromotionsAPI.swift", [AdminPromotionsAPI.listPath, AdminPromotionsAPI.promotionPath(id),
                                          AdminPromotionsAPI.imagePath(id), AdminPromotionsAPI.leadsPath(id),
                                          AdminPromotionsAPI.leafletScanPath,
                                          AdminPromotionsAPI.companiesPath, AdminPromotionsAPI.companyPath(id)]),
            // A farm's public page and its pictures (#536).
            // The pictures are FOLLOWED, not built: a root-relative path the
            // profile names, held here in the spec's shape (as the avatar's).
            ("PublicFarmAPI.swift", [PublicFarmAPI.path("{handle}"), "/api/public/media/{hash}"]),
            ("PromotionsAPI.swift", [PromotionsAPI.listPath, PromotionsAPI.leadsPath,
                                     PromotionsAPI.imagePath(id)]),
            // «Какво помни асистентът» (#507): the person's points, across
            // farms, and one of them to correct or forget.
            ("AssistantMemoryAPI.swift", [AssistantMemoryAPI.path, AssistantMemoryAPI.pointPath(id),
                                          AssistantMemoryAPI.conversationsPath,
                                          AssistantMemoryAPI.conversationPath(id)]),
            ("InvoiceScan.swift", [InvoiceScanAPI.path]),
            // A mechanisator's own queue, for their one screen (#465).
            ("FarmTasksAPI.swift", [FarmTasksAPI.queuePath]),
            // «Нова задача» posts to the task list (#372).
            ("NewTaskAPI.swift", [NewTaskAPI.path]),
            // «Нова задача»'s parcels, one link each after the create (#388).
            ("TaskLinksAPI.swift", [TaskLinksAPI.path(id)]),
            // «Редактирай» on a task: the fields, then the assignee (#382).
            ("TaskEditAPI.swift", [WorkItemAPI.detailPath(id), TaskEditAPI.assignPath(id)]),
            ("BottomTabsStore.swift", [BottomTabsAPI.path]),
            ("WaitingPeriod.swift", [WaitingPeriodAPI.path]),
            ("FieldConclusions.swift", [FieldConclusionsAPI.path, FieldConclusionsAPI.path(parcelID: id, day: Date())]),
            ("ProductRegister.swift", [ProductRegisterAPI.productsPath, ProductRegisterAPI.checkPath]),
            ("JournalAPI.swift", [JournalAPI.listPath, JournalAPI.path(cursor: "c"), JournalAPI.entryPath(id),
                                    JournalAPI.recordPath(id)]),
            // «Подсказка по снимка» (agri-saas P10.8, #3652).
            ("PhotoHintAPI.swift", [PhotoHintAPI.path]),
            // «Ново мероприятие»'s save and its read by handle (#293).
            // #661: the block register the assistant may offer, agri-saas #3158.
            ("AssistantDocument.swift", [AssistantDocumentAPI.blockRegisterPath("{locationId}")]),
            ("TreatmentAPI.swift", [TreatmentAPI.recordPath, TreatmentAPI.treatmentPath("{treatmentGroupId}"),
                                    TreatmentAPI.documentPath("{treatmentGroupId}")]),
            // «Коригирай»: the prefill and the correction, one path (#392).
            // Other work from «Нов запис» (#439, agri-saas `/journal/activities`).
            ("ActivityAPI.swift", [ActivityAPI.recordPath(tenant: FarmPath.openSlug),
                                   ActivityAPI.diaryPath("{treatmentGroupId}")]),
            ("ActivityCorrectionAPI.swift", [ActivityCorrectionAPI.definitionPath("{treatmentGroupId}"),
                                             ActivityCorrectionAPI.correctionsPath("{treatmentGroupId}")]),
            ("TreatmentCorrectionAPI.swift", [TreatmentCorrectionAPI.definitionPath("{treatmentGroupId}"),
                                              TreatmentCorrectionAPI.correctionsPath("{treatmentGroupId}")]),
            ("ExchangeAPI.swift", [
                ExchangeAPI.listingsPath,
                ExchangeAPI.listingsPath(ExchangeQuery(text: "q", minTonnes: 1, maxTonnes: 2, cursor: "c")),
                ExchangeAPI.myListingsPath,
                ExchangeAPI.inquiriesPath,
                ExchangeAPI.inquiryPath("{inquiryId}"),
                ExchangeAPI.listingPath("{listingId}"),
                ExchangeAPI.threadsPath,
                ExchangeAPI.threadsPath(cursor: "c", limit: 10),
                ExchangeAPI.threadPath("{threadId}"),
                ExchangeAPI.threadPath("{threadId}", before: "b", limit: 10),
                ExchangeAPI.openThreadPath(listingID: "{listingId}"),
                ExchangeAPI.sharePath(listingID: "{listingId}"),
                ExchangeAPI.messagesPath(threadID: "{threadId}"),
                ExchangeAPI.readPath(threadID: "{threadId}"),
                ExchangeAPI.closePath(threadID: "{threadId}"),
                ExchangeAPI.blockPath(threadID: "{threadId}"),
                ExchangeAPI.messagePath(messageID: "{messageId}"),
            ]),
            // The farm's diary for a campaign (#436), which replaced the
            // per-block БАБХ period download.
            ("FarmRecordAPI.swift", [FarmRecordAPI.campaignPath(.init(startYear: 2024))]),
            ("AdminPricesAPI.swift", [AdminPricesAPI.path, AdminPricesAPI.clearPath("{commodity}")]),
            ("AccountDeletionAPI.swift", [AccountDeletionAPI.path]),
            // A sole owner's farms before deletion (owner, 2026-12-22), and a
            // sole administrator's organisations (agri-saas #3797).
            ("FarmHandover.swift", [FarmHandoverAPI.farmsPath, FarmHandoverAPI.handoverPath,
                                    FarmHandoverAPI.orgHandoverPath]),
            // «Ново мероприятие»'s crops and a crop's parcels (#293, agri-saas #1746).
            ("ParcelsByCropAPI.swift", [ParcelsByCropAPI.path, ParcelsByCropAPI.path(crop: "Wheat")]),
            // #711: the national cadastre by number, agri-saas #3307.
            // #743: partial numbers and a field's имоти, agri-saas #3424.
            // #807: «Полета по землища», agri-saas #3689.
            ("FieldsReportAPI.swift", [
                FieldsReportAPI.path(year: nil),
                FieldsReportAPI.path(year: 2026),
            ]),
            ("CadastreAPI.swift", [
                CadastreAPI.lookupPath(ids: ["00000.1.1", "00000.2.2"]),
                CadastreAPI.searchPath("00000.13"),
                CadastreAPI.localityPath("Синтетично", ekattes: ["00000"]),
                CadastreAPI.fieldPath(locationID: "{id}", parcelID: "{parcelId}"),
                CadastreAPI.withinPath,
            ]),
            ("OrthophotoAPI.swift", [
                OrthophotoAPI.tilePath("{z}", "{x}", "{y}"),
                OrthophotoAPI.coveragePath(.init(minLon: 0, minLat: 0, maxLon: 1, maxLat: 1)),
                OrthophotoAPI.blocksPath(.init(minLon: 0, minLat: 0, maxLon: 1, maxLat: 1)),
                OrthophotoAPI.blockSearchPath("00000-136"),
            ]),
            ("LocationsAPI.swift", [
                LocationsAPI.listPath,
                // «Нов блок» from the boundary import (#712): `createLocation`.
                LocationsAPI.createPath,
                LocationsAPI.parcelsPath(loc),
                LocationsAPI.itemsPath,
                LocationsAPI.rateUnitsPath,
                LocationsAPI.operationsPath(loc),
                LocationsAPI.parcelPath(locationID: loc, parcelID: parcel),
            ]),
            ("WorkItemAPI.swift", [
                WorkItemAPI.listPath, WorkItemAPI.detailPath(id), WorkItemAPI.statusPath(id),
                // agrent-ios#625: several tasks at once.
                WorkItemAPI.bulkDeletePath,
                // agrent-ios#462: one parcel's tasks, from Карта.
                WorkItemAPI.parcelTasksPath(parcel),
                // agrent-ios#177: any task's parcels (agri-saas #1410).
                WorkItemAPI.parcelsPath(id),
                // agrent-ios#225: a task's comment.
                WorkItemAPI.commentsPath(id),
                // agrent-ios#226: the weeds seen on a task's parcels.
                WorkItemAPI.weedObservationsPath(id),
            ]),
            // agrent-ios#138: a field operation's lines, and marking one.
            ("FieldOperationAPI.swift", [
                FieldOperationAPI.detailPath("{taskId}"),
                FieldOperationAPI.linePath(taskID: "{taskId}", lineID: "{lineId}"),
            ]),
            // agrent-ios #323: the farm's public profile, as its admins edit it.
            ("FarmBrandAPI.swift", [
                FarmBrandAPI.draftPath, FarmBrandAPI.handlePath,
                FarmBrandAPI.publicationPath, FarmBrandAPI.consentPath, FarmBrandAPI.shareCardPath,
                FarmBrandAPI.promptPath,
            ]),
            // agrent-ios #323: the directory of published farms, anonymous.
            ("FarmDirectoryAPI.swift", [
                FarmDirectoryAPI.path,
                FarmDirectoryAPI.searchPath(FarmDirectoryQuery(text: "q", oblast: "o", crop: "c")),
            ]),
            ("AdminAPI.swift", [
                AdminAPI.membersPath, AdminAPI.invitesPath, AdminAPI.farmProfilePath,
                AdminAPI.farmEikPath,
                AdminAPI.invitePath,
                AdminAPI.deactivatePath("{membershipId}"),
                AdminAPI.reactivatePath("{membershipId}"),
            ]),
            ("DashboardAPI.swift", [
                DashboardAPI.agPath, DashboardAPI.taskTrendPath(),
                DashboardAPI.taskTrendPath(days: 14), DashboardAPI.fieldBriefingPath,
            ]),
            // P10.4's four «Дом» (home) blocks, agri-saas #3753.
            ("HomeBlocks.swift", [HomeBlocksAPI.path]),
            ("CalculatorAPI.swift", [CalculatorAPI.path, CostsAPI.listPath, CostsAPI.defaultsPath,
                                     CostsAPI.cropDefaultsPath("wheat"),
                                     CostsAPI.machineryPath, CostsAPI.batchPath,
                                     CostsAPI.entryPath("{costEntryId}"), CostsAPI.invoiceScanPath]),
            // «Разходи»'s exact totals (#503, agri-saas #2656).
            ("CostSummary.swift", [CostsAPI.summaryPath]),
            ("ParcelHistoryAPI.swift", [
                ParcelHistoryAPI.cropSeasonsPath(parcel),
                ParcelHistoryAPI.weedObservationsPath(parcel),
                ParcelHistoryAPI.soilAnalysesPath(parcel),
                ParcelHistoryAPI.soilAnalysisPath(parcelID: parcel, analysisID: "{analysisId}"),
                ParcelHistoryAPI.cropSeasonPath(parcelID: parcel, seasonID: "{seasonId}"),
                ParcelHistoryAPI.weedObservationPath(parcelID: parcel, observationID: "{observationId}"),
                ParcelHistoryAPI.historyPath(parcelID: parcel),
                ParcelHistoryAPI.historyPath(parcelID: parcel, limit: 5, seasonsBefore: "s"),
            ]),
            ("SpatialImportAPI.swift", [
                SpatialImportAPI.uploadPath(locationID: loc),
                SpatialImportAPI.jobPath(locationID: loc, jobID: "{jobId}"),
            ]),
            ("FarmRiskModels.swift", [FarmRiskAPI.analysisPath(parcel), FarmRiskAPI.leadsPath]),
            // #574: «Машини», agri-saas #2948.
            ("MachinesAPI.swift", [
                MachinesAPI.listPath,
                MachinesAPI.trackPath("{assetId}", day: "2026-11-09"),
                MachinesAPI.workedPath("{assetId}", day: "2026-11-09"),
                MachinesAPI.trackersPath, MachinesAPI.trackerPath(id),
                MachinesAPI.assetsPath, MachinesAPI.trackedPath,
                MachinesAPI.taskMachinePath("{taskId}"), MachinesAPI.taskAssetsPath("{taskId}"),
                MachinesAPI.taskAssetPath("{taskId}", assetID: "{assetId}"),
            ]),
            // P9.8: «Канали», agri-saas #2986.
            ("ChannelsAPI.swift", [
                ChannelsAPI.listPath, ChannelsAPI.feedPath("{channelId}"),
                ChannelsAPI.repliesPath("{postId}"), ChannelsAPI.postPath("{channelId}"),
                ChannelsAPI.replyPath("{postId}"), ChannelsAPI.resolvedPath("{postId}"),
                ChannelsAPI.joinPath("{channelId}"), ChannelsAPI.profilePath,
                ChannelsAPI.mediaPath("{channelId}"), ChannelsAPI.attachmentPath("{postId}"),
                ChannelsAPI.readPath("{channelId}"),
                ChannelsAPI.mutePath("{channelId}"),
                ChannelsAPI.onePostPath("{postId}"),
                ChannelsAPI.activityPath(),
                ChannelsAPI.searchPath("x", scope: .joined),
                // #1001: agri-saas #3858.
                ChannelsAPI.directoryPath(farm: "ferma-1"),
                ChannelsAPI.mentionablePath("{channelId}", query: "xx"), ChannelsAPI.helpfulPath("{postId}"),
            ]),
            // #852: the AI-processing consent, agri-saas #3728.
            ("AIConsent.swift", [AIConsentAPI.path, AIConsentAPI.extraDataPath]),
            ("VoiceAPI.swift", [VoiceAPI.transcribePath, VoiceAPI.speakPath, VoiceAPI.farmPath, VoiceAPI.consentPath]),
            // #620: the channel digest switch, agri-saas #3076.
            ("ChannelDigest.swift", [ChannelDigestAPI.path]),
            // «Видяно» (agri-saas #3859), before the server has it: see
            // `pendingServerRoutes`.
            ("ReadReceipts.swift", [ReadReceiptsAPI.path]),
            ("FarmNotifications.swift", [FarmNotificationsAPI.path]),
            // «Напомняне за ЕПОРД», the person's own setting (#831, agri-saas #3654).
            ("EpordReminder.swift", [EpordReminderAPI.path]),
            // #611: «Лунен календар», agri-saas #3073.
            ("LunarAPI.swift", [LunarAPI.path(from: Date(), to: Date())]),
            ("AgroCalendarAPI.swift", [AgroCalendarAPI.path(region: .north)]),
            // #638: national yields and support rates, agri-saas #3157.
            ("AgroBenchmarks.swift", [AgroBenchmarksAPI.path]),
            // agri-saas#3095 stage 2: the calendar's corrections, #3176.
            ("CalendarOverridesAPI.swift", [CalendarOverridesAPI.listPath, CalendarOverridesAPI.windowPath("{windowId}")]),
            // #635: МЗХ's field-campaign progress, agri-saas #3174.
            ("CampaignProgress.swift", [CampaignProgressAPI.path]),
            // #715: «Ново от МЗХ» on «Дом», agri-saas #3308.
            ("MzhDocuments.swift", [MzhDocumentsAPI.path, MzhDocumentsAPI.pagePath,
                                    MzhDocumentsAPI.keyPointsPath("{id}")]),
            // #636: pest and disease thresholds, agri-saas #3157.
            ("AgroThresholds.swift", [AgroThresholdsAPI.path]),
            ("AgroSignals.swift", [AgroSignalsAPI.path(from: Date(), to: Date())]),
            // «Почва», the soil guide, agri-saas #3251.
            ("SoilGuide.swift", [SoilGuideAPI.path]),
            // #580: «Вдъхновение», agri-saas #2980.
            ("LibraryAPI.swift", [LibraryAPI.listPath, LibraryAPI.bookPath("{slug}")]),
            // #605: the person's live updates (agri-saas P7.6).
            ("LiveUpdates.swift", [LiveUpdates.path]),
            // #593: personal messages, agri-saas P8.2.
            ("DirectMessagesAPI.swift", [
                DirectMessagesAPI.inboxPath, DirectMessagesAPI.openPath,
                DirectMessagesAPI.conversationPath("{conversationId}"),
                DirectMessagesAPI.messagesPath("{conversationId}"), DirectMessagesAPI.readPath("{conversationId}"),
                DirectMessagesAPI.respondPath("{conversationId}"), DirectMessagesAPI.messagePath("{messageId}"),
                // agri-saas #3859: a message's photo and its reactions.
                DirectMessagesAPI.reactionsPath("{messageId}"),
                DirectMessagesAPI.photosPath("{conversationId}"), DirectMessagesAPI.photoPath("{messageId}"),
            ]),
            // #562: the same reading over a period (agri-saas #2837).
            ("RiskTrend.swift", [RiskTrendAPI.path(parcel, days: 14)]),
            ("InsuranceCatalogue.swift", [InsuranceCatalogueAPI.path]),
            ("NewsModels.swift",
             PriceRange.allCases.map { TrendsAPI.pricesPath(.wheat, range: $0) }
                + NewsCategory.allCases.map { TrendsAPI.newsPath($0) }
                // agrent-ios#231: the feed's filters, the catalogue, the
                // person's topics.
                + [TrendsAPI.newsPath(tags: ["wheat"], query: "q", cursor: "c"),
                   TrendsAPI.newsTagsPath, NewsPreferencesAPI.path,
                   // agri-saas #3473: the strip's ranked ten.
                   TrendsAPI.topNewsPath(tags: ["wheat"])]),
            // agri-saas #3474: a parcel's owners.
            ("ParcelOwners.swift", [ParcelOwnersAPI.path("{cadastralId}")]),
            ("SafetyAPI.swift", [SafetyAPI.reportsPath, SafetyAPI.blocksPath]),
        ]
        // Every index, because the index is a LITERAL segment (`ndvi-tiles`),
        // not a parameter: a server that dropped one would 404 that one only.
        all.append(("VegetationIndex.swift",
                    VegetationIndex.allCases.map { AgroAPI.path($0, locationID: loc) }))
        return all.flatMap { file, paths in paths.map { Built(file: file, path: $0) } }
    }()

    // MARK: - The checks

    /// THE GUARD. Every app path is live on the server, or the test names it.
    func testEveryPathTheAppBuildsIsServed() throws {
        let inventory = try Inventory.load()
        print("agri-saas routes snapshot from \(inventory.sha)")

        var counts = [String: Int]()
        var failures: [String] = []
        for (template, origin) in try Self.appTemplates().sorted(by: { $0.key < $1.key }) {
            let (outcome, failure) = Self.classify(template, in: inventory)
            if let failure { failures.append("\(failure)  [built in \(origin)]") }
            counts[outcome, default: 0] += 1
            print("  \(outcome.padding(toLength: 22, withPad: " ", startingAt: 0)) \(template)")
        }
        print("  " + counts.sorted { $0.key < $1.key }.map { "\($0.key): \($0.value)" }
            .joined(separator: ", "))

        XCTAssertGreaterThan(counts.values.reduce(0, +), 40,
                             "positive control: the enumeration collapsed")
        XCTAssertTrue(failures.isEmpty,
                      "\(failures.count) path(s) the app builds are not live on agri-saas "
                      + "(snapshot \(inventory.sha)):\n" + failures.joined(separator: "\n"))
    }

    /// The four outcomes, and the failure text each one prints.
    private static func classify(
        _ template: String, in inventory: Inventory,
        pending pendingServerRoutes: [String: String] = RouteContractTests.pendingServerRoutes
    ) -> (String, String?) {
        if nextAuthAllowlist.contains(template) { return ("nextauth (allowlisted)", nil) }
        guard let route = inventory.route(matching: template) else {
            // Absent AND pending is the one tolerated absence. A pending route
            // the snapshot HAS falls through to the ordinary outcomes (and
            // `testPendingRoutesAreStillPending` asks for the entry's removal).
            if pendingServerRoutes[template] != nil { return ("pending (allowlisted)", nil) }
            return ("ABSENT", "ABSENT   \(template) — agri-saas \(inventory.sha.prefix(12)) "
                    + "serves no route of this shape")
        }
        switch (route.live, route.documented) {
        case (true, true): return ("live, documented", nil)
        case (true, false): return ("live, undocumented", nil)
        case (false, _):
            return ("RETIRED", "RETIRED  \(template) — agri-saas retired \(route.path): "
                    + (route.reason ?? "no reason given"))
        }
    }

    /// Retired fails and quotes the server's reason; a live route of the same
    /// shape outranks it; an unknown shape is absent.
    func testTheOutcomesOnAKnownInventory() throws {
        let inv = try Inventory.parse("""
        # sha 0123
        retired documented   /api/t/{tenantSlug}/agro/ndvi-tiles moved under /agro/locations (#1087)
        live    undocumented /api/t/{tenantSlug}/admin/members
        retired undocumented /api/t/{tenantSlug}/things/{id}
        live    documented   /api/t/{tenantSlug}/things/{thingId}
        """)
        XCTAssertEqual(inv.sha, "0123")
        let retired = Self.classify("/api/t/{tenantSlug}/agro/ndvi-tiles", in: inv)
        XCTAssertEqual(retired.0, "RETIRED")
        XCTAssertTrue(retired.1?.contains("moved under /agro/locations (#1087)") == true,
                      "the server's reason is quoted: \(retired.1 ?? "nil")")
        XCTAssertEqual(Self.classify("/api/t/{tenantSlug}/admin/members", in: inv).0,
                       "live, undocumented")
        XCTAssertEqual(Self.classify("/api/t/{tenantSlug}/things/{x}", in: inv).0,
                       "live, documented")
        XCTAssertEqual(Self.classify("/api/t/{tenantSlug}/nope", in: inv).0, "ABSENT")
        XCTAssertThrowsError(try Inventory.parse("gone documented /api/x"))
    }

    /// Every pending entry is (a) a path the app really builds, so the list
    /// cannot hide a typo, and (b) still absent from the snapshot, so it
    /// expires the moment the server ships the route.
    func testPendingRoutesAreStillPending() throws {
        let inventory = try Inventory.load()
        let app = try Self.appTemplates()
        for (template, why) in Self.pendingServerRoutes {
            XCTAssertNotNil(app[template], "\(template) is allowlisted as pending but the app does not build it")
            XCTAssertNil(inventory.route(matching: template),
                         "\(template) is now in the snapshot (\(inventory.sha.prefix(12))); "
                         + "remove it from pendingServerRoutes (\(why))")
        }
        // The classification itself, on a known inventory and a known pending
        // list (the real one may be empty): pending tolerates ABSENT only; a
        // retired route of the same shape still fails.
        let pending = ["/api/auth/native/later": "a synthetic pending route"]
        let inv = try Inventory.parse("""
        # sha 0123
        retired documented   /api/auth/native/later withdrawn
        """)
        XCTAssertEqual(Self.classify("/api/auth/native/later", in: inv, pending: pending).0, "RETIRED")
        XCTAssertEqual(Self.classify("/api/auth/native/later", in: Inventory(sha: "x", routes: []),
                                     pending: pending).0, "pending (allowlisted)")
        XCTAssertEqual(Self.classify("/api/auth/native/nope", in: Inventory(sha: "x", routes: []),
                                     pending: pending).0, "ABSENT")
    }

    /// The #130 path itself, pinned. If this ever matches, the matcher has
    /// gone loose enough to have missed the defect it exists for.
    func testTheOldTilesRouteIsNotAccepted() throws {
        let inventory = try Inventory.load()
        let old = Self.template("\(FarmPath.root)/agro/ndvi-tiles?locationId=x")
        XCTAssertEqual(old, "/api/t/{tenantSlug}/agro/ndvi-tiles")
        XCTAssertNil(inventory.route(matching: old), "#130's route reads as served")
        XCTAssertNotNil(inventory.route(matching: Self.template(
            AgroAPI.path(.ndvi, locationID: "{locationId}"))), "positive control")
    }

    /// The spec spells parameters its own way (`{id}`, `{parcelId}`), this app
    /// spells them its own way. Matching is by SEGMENT SHAPE: a `{…}` segment
    /// matches any `{…}` segment, a literal matches only itself.
    func testParameterNamesDoNotHaveToAgree() {
        let inv = Inventory(sha: "x", routes: [
            Inventory.Route(path: "/api/t/{tenantSlug}/tasks/{id}/status", live: true,
                            documented: true, reason: nil),
        ])
        XCTAssertNotNil(inv.route(matching: "/api/t/{tenantSlug}/tasks/{taskId}/status"))
        XCTAssertNil(inv.route(matching: "/api/t/{tenantSlug}/tasks/status/{taskId}"))
        XCTAssertNil(inv.route(matching: "/api/t/{tenantSlug}/tasks/{taskId}"))
        // A literal segment never matches a parameter: `/agro/ndvi-tiles`
        // must not be read as served by some `/agro/{x}`.
        let loose = Inventory(sha: "x", routes: [
            Inventory.Route(path: "/api/t/{tenantSlug}/agro/{x}", live: true,
                            documented: true, reason: nil),
        ])
        XCTAssertNil(loose.route(matching: "/api/t/{tenantSlug}/agro/ndvi-tiles"))
    }

    /// The list the scheduled job intersects with removed server paths. It
    /// runs on Linux and cannot run this suite, so the app's templates are
    /// written down — and held exact here, so the file cannot rot.
    func testTheAppRoutesFileIsCurrent() throws {
        let expected = try Self.appTemplates().keys.sorted().joined(separator: "\n") + "\n"
        let committed = try Self.read("Tests/Contract/app-routes.txt")
            .split(separator: "\n", omittingEmptySubsequences: true)
            .filter { !$0.hasPrefix("#") }
            .joined(separator: "\n") + "\n"
        XCTAssertEqual(committed, expected,
                       "Tests/Contract/app-routes.txt is out of date. Its non-comment lines "
                       + "must be exactly:\n" + expected)
    }

    // MARK: - Completeness

    /// Every path-shaped literal in the app is produced by a builder listed
    /// above, in the same file — or it is fully literal and checked as is.
    ///
    /// "Path-shaped": starts `/api/`; or starts with an interpolation followed
    /// by `/word` or `/\(…)` (`"\(base)/listings"`); or starts `/word` (a
    /// fragment, `base + "/x"`). Adjacent literals joined by `+` are read as
    /// one, as `AgroAPI.path` is written across two lines.
    func testEveryPathLiteralIsCoveredByTheEnumeration() throws {
        var uncovered: [String] = []
        var seen = 0
        for file in try Self.appSources() {
            let source = try Self.read(file)
            let name = (file as NSString).lastPathComponent
            let literals = PathLiteralScanner.literals(in: source)
            let base = literals.first { $0.lineText.contains("static var base: String") }
            let built = Self.built.filter { $0.file == name }.map { Self.template($0.path) }
            for literal in literals {
                guard let kind = PathLiteralScanner.kind(literal.parts) else { continue }
                // A file's `base` is a PREFIX, never requested as written; it
                // is spliced into each `\(base)/…` literal and checked there.
                if let base, literal.line == base.line { continue }
                if kind == .fragment, Self.notAPIPaths[name] != nil { continue }
                seen += 1
                if !literal.hasInterpolation, kind == .anchored { continue }  // checked as is
                let pattern = PathLiteralScanner.pattern(literal.parts, kind: kind, base: base?.parts)
                let regex = try NSRegularExpression(pattern: pattern)
                let hit = built.contains {
                    regex.firstMatch(in: $0, range: NSRange($0.startIndex..., in: $0)) != nil
                }
                if !hit {
                    uncovered.append("\(file):\(literal.line)  \(literal.rendered)")
                }
            }
        }
        // A floor, not a count: 50 path literals as of the inquiry removal
        // (2026-10-01). Well under that means the scanner broke, not the app.
        XCTAssertGreaterThan(seen, 40, "positive control: the scanner stopped finding paths")
        XCTAssertTrue(uncovered.isEmpty,
                      "These path literals are not produced by any builder listed in "
                      + "RouteContractTests.built for their file, so the route guard never "
                      + "checks them. Add the builder call there:\n" + uncovered.joined(separator: "\n"))
    }

    /// Every `static … somethingPath` / `path` builder outside `Agrent/Debug`
    /// is called in `built`. Catches a builder made only of other builders
    /// and no literal, which the literal scan cannot see.
    func testEveryPathBuilderIsEnumerated() throws {
        let me = try Self.read("Tests/RouteContractTests.swift")
        let decl = try NSRegularExpression(
            pattern: #"^\s*static (?:func|var|let) (path|\w+Path)\b"#)
        let typeDecl = try NSRegularExpression(
            pattern: #"^(?:final )?(?:enum|struct|class|extension) (\w+)"#)
        var missing: [String] = []
        var found = 0
        for file in try Self.appSources() where !file.hasPrefix("Agrent/Debug/") {
            var owner = ""
            for line in try Self.read(file).components(separatedBy: "\n") {
                let r = NSRange(line.startIndex..., in: line)
                if let m = typeDecl.firstMatch(in: line, range: r) {
                    owner = String(line[Range(m.range(at: 1), in: line)!])
                }
                guard let m = decl.firstMatch(in: line, range: r) else { continue }
                found += 1
                let name = "\(owner).\(line[Range(m.range(at: 1), in: line)!])"
                if !me.contains(name) { missing.append("\(name)  (\(file))") }
            }
        }
        XCTAssertGreaterThan(found, 40, "positive control: no builders found")
        XCTAssertTrue(missing.isEmpty,
                      "Path builders not called in RouteContractTests.built:\n"
                      + missing.joined(separator: "\n"))
    }

    /// The scanner on a known input, so a scanner regression shows here and
    /// not as a silently smaller scan.
    func testTheScannerReadsWhatItClaimsTo() {
        let src = """
        // "/api/in/a/comment"
        /* "/api/in/a/block" */
        let a = "/api/one"
        let b = "/api/t/\\(slug)/x/"
            + "\\(URLEscape.segment(id))/y"
        let c = "\\(base)/members/\\(seg(f("q")))/z?k=\\(v)"
        let d = "\\(n) of \\(m)"
        """
        let found = PathLiteralScanner.literals(in: src).filter { PathLiteralScanner.kind($0.parts) != nil }
        XCTAssertEqual(found.map(\.rendered), [
            "/api/one",
            "/api/t/\\(slug)/x/\\(URLEscape.segment(id))/y",
            "\\(base)/members/\\(seg(f(\"q\")))/z?k=\\(v)",
        ])
        XCTAssertEqual(found.map(\.line), [3, 4, 6])
    }

    // MARK: - Helpers

    /// Every app template → where it was first seen. Builders, plus fully
    /// literal `/api/` strings from source (`AuthClient` has no builder).
    private static func appTemplates() throws -> [String: String] {
        var out: [String: String] = [:]
        for b in built { out[template(b.path)] = out[template(b.path)] ?? b.file }
        for file in try appSources() {
            for literal in PathLiteralScanner.literals(in: try read(file))
            where !literal.hasInterpolation && PathLiteralScanner.kind(literal.parts) == .anchored
                // `FarmPath.prefix`, the root every farm path starts from —
                // not a route, so not one the server has to serve (#192).
                && !(file == "Agrent/API/FarmPath.swift" && literal.rendered == FarmPath.prefix) {
                let t = template(literal.rendered)
                out[t] = out[t] ?? "\(file):\(literal.line)"
            }
        }
        return out
    }

    /// A built path in template form: query dropped, ids decoded back to their
    /// `{name}` placeholders, the tenant slug turned back into `{tenantSlug}`.
    static func template(_ pathAndQuery: String) -> String {
        let path = String(pathAndQuery.split(separator: "?", maxSplits: 1,
                                             omittingEmptySubsequences: false)[0])
        var segments = (path.removingPercentEncoding ?? path)
            .split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        if segments.count > 3, segments[1] == "api", segments[2] == "t",
           segments[3] == farm {
            segments[3] = "{tenantSlug}"
        }
        return segments.joined(separator: "/")
    }

    private static func appSources() throws -> [String] {
        let dir = root.appendingPathComponent("Agrent")
        guard let walk = FileManager.default.enumerator(atPath: dir.path) else {
            throw CocoaError(.fileReadNoSuchFile)
        }
        return walk.compactMap { $0 as? String }.filter { $0.hasSuffix(".swift") }
            .map { "Agrent/\($0)" }.sorted()
    }
}

// MARK: - The snapshot

/// `Tests/Contract/agri-saas-routes.txt`, parsed. Read through `#filePath`
/// rather than bundled: it is a test input, and nothing under `Tests/Contract`
/// may reach the app (only `Tests/Fixtures` is an app resource, Debug only).
private struct Inventory {
    struct Route {
        let path: String
        let live: Bool
        let documented: Bool
        let reason: String?
    }

    let sha: String
    let routes: [Route]

    static func load() throws -> Inventory {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("Contract/agri-saas-routes.txt")
        let inventory = try parse(String(contentsOf: url, encoding: .utf8))
        // A truncated or reformatted snapshot must not pass as "nothing is
        // served" (every path ABSENT) — or worse, as a partial list.
        guard inventory.sha.count == 40, inventory.routes.count > 300 else {
            throw CocoaError(.fileReadCorruptFile,
                             userInfo: [NSDebugDescriptionErrorKey: "snapshot header or size is wrong"])
        }
        return inventory
    }

    /// `<live|retired> <documented|undocumented> <path>[ <reason>]`, `#` lines
    /// are comments, `# sha <sha>` is the stamp.
    static func parse(_ text: String) throws -> Inventory {
        var sha = "", routes: [Route] = []
        for line in text.split(separator: "\n") {
            if line.hasPrefix("# sha ") { sha = String(line.dropFirst(6)) }
            if line.hasPrefix("#") { continue }
            let f = line.split(separator: " ", maxSplits: 2, omittingEmptySubsequences: true)
            guard f.count == 3, ["live", "retired"].contains(f[0]),
                  ["documented", "undocumented"].contains(f[1]) else {
                throw CocoaError(.fileReadCorruptFile, userInfo: [NSDebugDescriptionErrorKey: String(line)])
            }
            let rest = f[2].split(separator: " ", maxSplits: 1)
            routes.append(Route(path: String(rest[0]), live: f[0] == "live",
                                documented: f[1] == "documented",
                                reason: rest.count > 1 ? String(rest[1]) : nil))
        }
        return Inventory(sha: sha, routes: routes)
    }

    /// Every `{…}` segment is the same shape, whatever it is called.
    static func shape(_ template: String) -> String {
        template.split(separator: "/", omittingEmptySubsequences: false)
            .map { $0.hasPrefix("{") && $0.hasSuffix("}") ? "{}" : String($0) }
            .joined(separator: "/")
    }

    /// Live wins over retired: a server-side rename of a PARAMETER retires
    /// `/x/{id}` and adds `/x/{xId}` — one shape, and nothing broke.
    func route(matching template: String) -> Route? {
        let s = Self.shape(template)
        let hits = routes.filter { Self.shape($0.path) == s }
        return hits.first(where: \.live) ?? hits.first
    }
}

// MARK: - The source scan

/// Swift string literals out of source text, enough of the grammar to find
/// paths: skips `//` and `/* */` comments, multi-line `"""` and raw `#"…"#`
/// strings (no path is written that way), keeps `\(…)` interpolations whole
/// (nested parens and quotes included), and joins `"a" + "b"` across lines.
private enum PathLiteralScanner {
    enum Part: Equatable {
        case text(String)
        case interpolation(String)
    }

    struct Literal {
        let line: Int
        let parts: [Part]
        let lineText: String

        var hasInterpolation: Bool {
            parts.contains { if case .interpolation = $0 { return true } else { return false } }
        }

        var rendered: String {
            parts.map {
                switch $0 {
                case .text(let t): t
                case .interpolation(let e): "\\(\(e))"
                }
            }.joined()
        }
    }

    enum Kind { case anchored, leadingInterpolation, fragment }

    static func kind(_ parts: [Part]) -> Kind? {
        guard let first = parts.first else { return nil }
        let startsWord: (Substring) -> Bool = { $0.first.map { $0.isLowercase && $0.isASCII } ?? false }
        switch first {
        case .text(let t):
            if t.hasPrefix("/api/") { return .anchored }
            return t.hasPrefix("/") && startsWord(t.dropFirst()) ? .fragment : nil
        case .interpolation:
            guard parts.count > 1, case .text(let t) = parts[1], t.hasPrefix("/") else { return nil }
            let rest = t.dropFirst()
            return startsWord(rest) || (rest.isEmpty && parts.count > 2) ? .leadingInterpolation : nil
        }
    }

    /// A regex the TEMPLATE of the built path must match. `\(base)` is
    /// replaced by the file's own `base`, so most patterns are anchored at
    /// `/api/`. Any other interpolation: `.+` when it leads (an unknown
    /// prefix such as `\(threadPath(id))`), otherwise one segment.
    static func pattern(_ parts: [Part], kind: Kind, base: [Part]?) -> String {
        var expanded: [Part] = []
        for part in parts {
            if case .interpolation(let e) = part, e == "base" || e == "Self.base", let base {
                expanded += base
            } else {
                expanded.append(part)
            }
        }
        var p = ""
        loop: for (i, part) in expanded.enumerated() {
            switch part {
            case .text(let t):
                if let q = t.firstIndex(of: "?") {
                    p += NSRegularExpression.escapedPattern(for: String(t[..<q]))
                    break loop
                }
                p += NSRegularExpression.escapedPattern(for: t)
            case .interpolation:
                p += i == 0 ? ".+" : "[^/?]+"
            }
        }
        return (kind == .fragment ? "^.*" : "^") + p + "$"
    }

    static func literals(in source: String) -> [Literal] {
        let c = Array(source.unicodeScalars)
        let lines = source.components(separatedBy: "\n")
        var i = 0, line = 1
        var out: [Literal] = []

        func at(_ k: Int) -> Unicode.Scalar? { i + k < c.count ? c[i + k] : nil }
        func isTripleQuote() -> Bool { at(0) == "\"" && at(1) == "\"" && at(2) == "\"" }
        func advance() { if c[i] == "\n" { line += 1 }; i += 1 }

        /// `c[i]` is the opening quote. Appends parts; false if unterminated.
        func readLiteral(into parts: inout [Part]) -> Bool {
            i += 1
            var text = ""
            while i < c.count {
                let ch = c[i]
                if ch == "\n" { return false }
                if ch == "\"" {
                    i += 1
                    if !text.isEmpty { parts.append(.text(text)) }
                    return true
                }
                if ch == "\\", at(1) == "(" {
                    if !text.isEmpty { parts.append(.text(text)); text = "" }
                    i += 2
                    var depth = 1, expr = ""
                    while i < c.count {
                        let x = c[i]
                        if x == "\"" {           // a string inside the interpolation
                            expr.unicodeScalars.append(x); i += 1
                            while i < c.count, c[i] != "\"", c[i] != "\n" {
                                if c[i] == "\\" { expr.unicodeScalars.append(c[i]); i += 1 }
                                if i < c.count { expr.unicodeScalars.append(c[i]); i += 1 }
                            }
                            if i < c.count { expr.unicodeScalars.append(c[i]); i += 1 }
                            continue
                        }
                        if x == "(" { depth += 1 }
                        if x == ")" { depth -= 1; if depth == 0 { i += 1; break } }
                        expr.unicodeScalars.append(x); i += 1
                    }
                    parts.append(.interpolation(expr))
                    continue
                }
                if ch == "\\", let next = at(1) {
                    text.unicodeScalars.append(next == "n" ? "\n" : next == "t" ? "\t" : next)
                    i += 2
                    continue
                }
                text.unicodeScalars.append(ch); i += 1
            }
            return false
        }

        while i < c.count {
            if at(0) == "/", at(1) == "/" {
                while i < c.count, c[i] != "\n" { i += 1 }
                continue
            }
            if at(0) == "/", at(1) == "*" {
                i += 2
                while i < c.count, !(at(0) == "*" && at(1) == "/") { advance() }
                i += 2
                continue
            }
            if isTripleQuote() {
                i += 3
                while i < c.count, !isTripleQuote() { advance() }
                i += 3
                continue
            }
            if at(0) == "#", at(1) == "\"" {
                i += 2
                while i < c.count, !(at(0) == "\"" && at(1) == "#") { advance() }
                i += 2
                continue
            }
            if at(0) == "\"" {
                let start = line
                var parts: [Part] = []
                guard readLiteral(into: &parts) else { continue }
                // `"a"\n    + "b"`: one path written on two lines.
                while true {
                    var j = i, newlines = 0
                    while j < c.count, c[j] == " " || c[j] == "\n" || c[j] == "\t" {
                        if c[j] == "\n" { newlines += 1 }; j += 1
                    }
                    guard j < c.count, c[j] == "+" else { break }
                    j += 1
                    while j < c.count, c[j] == " " || c[j] == "\n" || c[j] == "\t" {
                        if c[j] == "\n" { newlines += 1 }; j += 1
                    }
                    guard j < c.count, c[j] == "\"",
                          !(j + 2 < c.count && c[j + 1] == "\"" && c[j + 2] == "\"") else { break }
                    i = j; line += newlines
                    guard readLiteral(into: &parts) else { break }
                }
                // Merge adjacent text runs from the join.
                var merged: [Part] = []
                for part in parts {
                    if case .text(let b) = part, case .text(let a)? = merged.last {
                        merged[merged.count - 1] = .text(a + b)
                    } else {
                        merged.append(part)
                    }
                }
                out.append(Literal(line: start, parts: merged,
                                   lineText: start <= lines.count ? lines[start - 1] : ""))
                continue
            }
            advance()
        }
        return out
    }
}
