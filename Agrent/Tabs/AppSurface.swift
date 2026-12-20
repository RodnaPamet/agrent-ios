import SwiftUI

/// Every screen that can sit in the bottom row, keyed by the web's own
/// route suffix.
///
/// ── Why the raw values are paths ──
///
/// The stored order is ONE array shared with the web, and `BottomTabBar`
/// there matches on `href.endsWith(suffix)`. If iOS invented `"journal"`
/// while the web used `"/journal"`, the sync would be per-client while
/// looking like it worked. Suffixes are opaque strings and two of the
/// web's are two segments deep, so nothing here may assume one path
/// component.
///
/// ── Unknown ids are ignored, not errors ──
///
/// The web offers twenty-two surfaces and this app has nine of them. An
/// order saved from a laptop will contain suffixes iOS cannot draw — that is
/// normal and must degrade to "not shown", never to a failed load or a refused
/// save.
///
/// `/dashboard` USED TO BE ONE OF THOSE and no longer is. It is the first
/// entry in the web's default order, so every order ever saved from a laptop
/// already carries it, and adding the case means those orders resolve rather
/// than silently dropping an entry.
///
/// ── «Начало» and «Задачи», the phone's own rule (owner, 2026-12-03, #714) ──
///
/// `/dashboard` is «Начало» on the phone and stays «Табло» on the web; the
/// path is shared, so it did not change. On the phone it is PINNED first on
/// everyone's bar but a mechanisator's, and «Задачи» never sits on the bar:
/// it is a menu screen. The stored order is still the web's too, so the rule
/// is applied when the phone READS the order (`BottomTabsStore.bottomTabs`)
/// and undone when it WRITES one (`BottomTabsStore.savedOrder`), never by
/// rewriting what is stored.
enum AppSurface: String, CaseIterable, Identifiable, Sendable {
    case journal = "/journal"
    case calculator = "/grain/calculator"
    case exchange = "/exchange"
    case locations = "/locations"
    case tasks = "/farm-tasks"
    case trends = "/trends"
    case news = "/news"
    case farmRisk = "/farm-risk"
    case dashboard = "/dashboard"
    /// «Известия» (#471): the server's notifications, the web's bell. In
    /// the menu with the unread count, choosable for the bar (owner,
    /// 2026-10-30). The web's page is `/notifications` as well.
    case notifications = "/notifications"
    /// «Документи» (#468): in the menu by default, choosable for the bar
    /// (owner, 2026-10-30). The web uses the same suffix if it gets a page,
    /// so an order saved on either client resolves on the other.
    case documents = "/documents"
    /// «Промоции» (#528, owner 2026-11-02): supplier offers for every farm,
    /// in the menu by default, choosable for the bar. `/offers` is the
    /// web's page, and its word is «Промоции» there too (owner's choice).
    case promotions = "/offers"
    /// The four hubs of the bottom-bar trial's layout B (agri-saas ADR 0003,
    /// `nav.hub-trial`): launchers over the screens each holds. On the bar
    /// ONLY while that layout is in force, never in the menu, never
    /// choosable (`isHub`). The paths are the web's hub pages, verbatim.
    case hubHome = "/hubs/home"
    case hubField = "/hubs/field"
    case hubConversations = "/hubs/conversations"
    case hubProfile = "/hubs/profile"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .journal: "Дневник"
        case .calculator: "Калкулатор"
        case .exchange: "Борса"
        case .locations: "Карта"
        case .tasks: "Задачи"
        case .trends: "Тенденции"
        case .news: "Новини"
        case .farmRisk: "Риск"
        // «Табло» until 2026-12-03 (owner, #714), «Начало» until 2026-12-20
        // (owner, #802: «Дом» on the gold button, the page and the menu). The
        // web keeps «Табло».
        case .dashboard: "Дом"
        case .notifications: "Известия"
        case .documents: "Документи"
        case .promotions: "Промоции"
        // The hub nouns are `docs/nav-vocabulary.md`'s rows in agri-saas.
        // «Начало» is the hub; the dashboard inside it stays «Дом».
        case .hubHome: "Начало"
        case .hubField: "Поле"
        case .hubConversations: "Разговори"
        case .hubProfile: "Профил"
        }
    }

    var icon: String {
        switch self {
        case .journal: "book.closed"
        case .calculator: "plusminus"
        case .exchange: "arrow.left.arrow.right"
        case .locations: "map"
        case .tasks: "checklist"
        case .trends: "chart.line.uptrend.xyaxis"
        case .news: "newspaper"
        case .farmRisk: "exclamationmark.shield"
        // A house for «Начало», as the first tab of most apps has. The grid
        // it had is also «Долна лента»'s glyph in Админ.
        case .dashboard: "house"
        case .notifications: "bell"
        case .documents: "doc.on.doc"
        case .promotions: "tag"
        case .hubHome: "square.grid.2x2"
        case .hubField: "mappin.and.ellipse"
        case .hubConversations: "bubble.left.and.bubble.right"
        case .hubProfile: "person.crop.circle"
        }
    }

    /// Reachable by a MECHANISATOR.
    ///
    /// Derived from the server's own allowlist — a screen qualifies only
    /// if every tenant-scoped call it makes is inside
    /// `farm-tasks|field-operations|tasks|locations|agro`:
    ///
    ///   Локации   → locations, agro, field-operations   ✓
    ///   Задачи    → farm-tasks, tasks                   ✓
    ///   Дневник   → journal                             403
    ///   Калкулатор → grain                              403
    ///   Борса     → exchange                            403
    ///   Тенденции → trends                              403
    ///   Новини    → trends/news                         403
    ///
    /// Which is the same division the rest of the app already records:
    /// an operator's job is COMPLETION, not creation.
    var isOperatorAllowed: Bool {
        switch self {
        // The READINGS are reachable: `/agro` and `/locations` are both in
        // the operator allowlist. Only `/insurance` is not, so a
        // MECHANISATOR sees every parcel's vegetation and moisture and is
        // not offered the ask — which is the right division. Knowing a
        // field is stressed is field work; contacting an insurer is not.
        case .locations, .tasks, .farmRisk: true
        // VERIFIED 2026-09-26, and the guess was right for the role this
        // actually gates.
        //
        // This flag is consulted ONLY when `isOperator` is true, and
        // `CurrentUser.isOperator` is MECHANISATOR alone — so `false` here
        // hides «Начало» from MECHANISATOR and from nobody else. READER and
        // AUDITOR have never been affected by it, which is a thing I said
        // wrongly to the owner before reading this function.
        //
        // The server agrees, traced in its source: the path lockdown tests
        // `role === 'MECHANISATOR'` and no other role, and the operator API
        // allowlist is `(farm-tasks|field-operations|tasks|locations|agro)`.
        // Neither `dashboard` nor `reports` is in it, so a MECHANISATOR 403s on
        // all four of the screen's requests — including `/reports/field-briefing`,
        // which is not under `/dashboard` and would have needed `reports`
        // listed separately even if it were.
        //
        // READER and AUDITOR pass: every one of the four gates on
        // `assertCanRead` or weaker, and `canRead` is `level >= 1` with READER
        // at 1 and AUDITOR at 2.
        case .dashboard: false
        case .journal, .calculator, .exchange, .trends, .news: false
        // `notifications` is outside the server's operator allowlist (raised
        // on agri-saas #2510); an operator's task pushes still reach them.
        case .notifications: false
        // The library will hold lease contracts naming third parties; the
        // operator's confinement to field work stands (owner, 2026-10-30).
        case .documents: false
        // Not on a mechanisator's one screen (owner, 2026-11-02), and
        // `/offers` is outside the server's operator allowlist besides.
        case .promotions: false
        // The trial never changes a mechanisator's one screen.
        case .hubHome, .hubField, .hubConversations, .hubProfile: false
        }
    }

    /// A hub of the trial's layout B: a tab only while that layout is in
    /// force (`BottomTabsStore.permitted`), never in the menu, never saved.
    var isHub: Bool {
        switch self {
        case .hubHome, .hubField, .hubConversations, .hubProfile: true
        default: false
        }
    }

    /// «Начало» (owner, 2026-12-03, #714): first on the bar of everyone but a
    /// mechanisator, PINNED there — «Долна лента» can neither move nor remove
    /// it — and the tab the app opens on at every cold start and every farm
    /// switch (`AppRouter`).
    static let start = AppSurface.dashboard

    /// What a person arranges in «Долна лента»: every screen but «Начало»,
    /// which is pinned first, and «Задачи», which the phone keeps in the menu
    /// (owner, 2026-12-03, #714). Both stay in the stored order, which is the
    /// web's bar too (`BottomTabsStore.savedOrder`).
    var isChoosable: Bool { self != Self.start && self != .tasks && !isHub }

    /// The bar of a person who never arranged theirs: «Начало», then the
    /// four that were the default before it (#714), «Задачи» gone to the
    /// menu.
    ///
    /// NOT the web's default, which is `/dashboard /farm-tasks /locations
    /// /journal /exchange`. The two clients have had different defaults
    /// since the phone's bar was first drawn, and a save from the phone keeps
    /// the web's own ids where they were (`BottomTabsStore.savedOrder`).
    static let fallback: [AppSurface] = [.dashboard, .journal, .calculator, .exchange, .locations]

    /// A MECHANISATOR's, written out rather than filtered from `fallback`.
    /// Their bar is never drawn — their one screen is — but the menu is
    /// worked out from it, and it is what keeps Карта and Задачи out of their
    /// menu («The menu keeps Риск and Админ», PARITY.md). Filtering the
    /// default would leave only Карта, and Задачи would join their menu the
    /// day it left everyone else's bar.
    static let operatorFallback: [AppSurface] = [.locations, .tasks]

    /// The bar drawn when nothing was chosen: a mechanisator's as written,
    /// everyone else's laid out as a chosen one is (`phoneBar`).
    static func fallback(isOperator: Bool) -> [AppSurface] {
        isOperator ? operatorFallback : phoneBar(fallback)
    }

    /// The bar the phone draws from an order that resolved to `resolved`, for
    /// everyone but a mechanisator: what the person chose that may sit on the
    /// bar, up to four, with «Дом» in the MIDDLE — the gold button (owner,
    /// 2026-12-20, #802: Дневник, Калкулатор, Дом, Борса, Карта). With an odd
    /// number of others it sits just left of the middle.
    static func phoneBar(_ resolved: [AppSurface]) -> [AppSurface] {
        var bar = Array(resolved.filter(\.isChoosable).prefix(capacity - 1))
        bar.insert(start, at: bar.count / 2)
        return bar
    }

    /// iOS collapses a sixth tab and everything after it into "More",
    /// which buries features behind an extra tap and reads as a bug.
    static let capacity = 5

    /// On the main actor, where views are built (#195). Each opening is a
    /// `screen_opened` for the usage page (#493), by this static route.
    @MainActor
    var screen: some View {
        // A hub's too (agri-saas #3648 accepts `/hubs/*`): which hub a trial
        // tab opens is the trial's evidence, and the screens a hub opens
        // count as themselves besides.
        surfaceScreen.onAppear { UsageEvents.shared.screen(.app(self)) }
    }

    @MainActor @ViewBuilder
    private var surfaceScreen: some View {
        switch self {
        case .journal: JournalListView()
        case .calculator: CalculatorView()
        case .exchange: ExchangeView()
        case .locations: LocationsView()
        case .tasks: TasksListView()
        case .trends: TrendsView()
        case .news: NewsView()
        case .farmRisk: FarmRiskView()
        case .dashboard: DashboardView()
        case .notifications: NotificationsView()
        case .documents: DocumentsView()
        case .promotions: PromotionsView()
        case .hubHome: HomeHubView()
        case .hubField: FieldHubView()
        case .hubConversations: ConversationsHubView()
        case .hubProfile: ProfileHubView()
        }
    }
}
