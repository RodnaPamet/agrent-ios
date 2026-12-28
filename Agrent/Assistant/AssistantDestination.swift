import Foundation

/// Every screen of the app the assistant can open (#909), by the name the
/// server knows it by (agri-saas `src/lib/assistant/screens.ts`).
///
/// The names are the server's and permanent. A screen that exists only on
/// the website is in `AssistantWebScreen`, which also says in its `header`
/// what this build can open; the server answers with the website's address
/// for the rest.
enum AssistantDestination: String, CaseIterable, Sendable {
    case dashboard = "farm.dashboard"
    case diary = "diary.open"
    case diaryRecord = "diary.open-one"
    case beekeepers = "diary.epord-open"
    case tasks = "tasks.open"
    case task = "tasks.open-one"
    case map = "map.open"
    case block = "map.open-block"
    case parcel = "map.open-parcel"
    case risk = "map.risk"
    case stock = "stock.open"
    case stockProduct = "stock.open-one"
    case calculator = "grain.calculator"
    case costs = "grain.costs"
    case cost = "grain.cost-open"
    case calendars = "planning.calendar"
    case support = "planning.schemes"
    case exchange = "market.exchange"
    case ownListings = "market.my-listings"
    case ownInquiries = "market.my-inquiries"
    case promotions = "market.offers"
    case messages = "messages.open"
    case channels = "messages.channels"
    case channel = "messages.channel-open"
    case forYou = "messages.for-you"
    case inviteFarmer = "messages.invite-farmer"
    case notifications = "messages.notifications"
    case machines = "machines.open"
    case machine = "machines.open-one"
    case documents = "documents.open"
    case library = "knowledge.library"
    case news = "knowledge.news"
    case trends = "knowledge.trends"
    case soil = "knowledge.soil"
    case admin = "farm.admin"
    case members = "farm.members"
    case farmDetails = "farm.details"
    case publicPage = "farm.public-page"
    case profile = "account.open"
    case accountSecurity = "account.security"
    case blockedPeople = "account.safety"
    case switchFarm = "account.switch-farm"
    case accessKeys = "platform.access-keys"
    case platformCalendar = "platform.event-write"
    case platformPrices = "platform.prices"
    case platformPromotions = "platform.promotion-write"

    /// Where a destination is in the app.
    enum Opening: Hashable, Sendable {
        case surface(AppSurface)
        case route(AppRoute)
        case page(MenuPage)
        /// An expense in its form, over the conversation: it has no page.
        case cost(id: String)
    }

    /// The screen for this destination, or nil when it is one record's page
    /// and the answer named no record.
    ///
    /// `name` is the record's own name, for the one screen that shows a
    /// title before it has read anything.
    func opening(id: String?, name: String?) -> Opening? {
        switch self {
        case .dashboard: .surface(.dashboard)
        case .diary, .beekeepers: .surface(.journal)
        case .tasks: .surface(.tasks)
        case .map: .surface(.locations)
        case .risk: .surface(.farmRisk)
        case .stock: .surface(.inventory)
        case .stockProduct: id.map { .route(.stockProductID($0)) }
        case .cost: id.map { .cost(id: $0) }
        case .documents: .surface(.documents)
        case .calculator, .costs: .surface(.calculator)
        case .exchange, .ownListings, .ownInquiries: .surface(.exchange)
        case .promotions: .surface(.promotions)
        case .notifications: .surface(.notifications)
        case .news: .surface(.news)
        case .trends: .surface(.trends)
        case .diaryRecord: id.map { .route(.journalEntryID($0)) }
        case .task: id.map { .route(.taskID($0)) }
        case .block: id.map { .route(.locationID($0)) }
        case .parcel: id.map { .route(.parcelHistory(parcelID: $0, parcelName: name ?? "Парцел")) }
        case .channel: id.map { .route(.channelID($0, post: nil)) }
        case .machine: id.map { .route(.machineID($0)) }
        case .messages: .route(.exchangeInbox)
        case .forYou: .route(.forYou)
        case .publicPage: .route(.publicProfileEditor)
        case .calendars: .page(.calendars)
        case .support: .page(.support)
        case .soil: .page(.soil)
        case .library: .page(.library)
        case .channels: .page(.channels)
        case .inviteFarmer: .page(.invite)
        case .machines: .page(.machines)
        case .admin: .page(.admin)
        case .members: .page(.members)
        case .farmDetails: .page(.farmDetails)
        // «Профил» holds all three on the phone: the account, how it is
        // signed in to, and the farms it belongs to.
        case .profile, .accountSecurity, .switchFarm: .page(.profile)
        case .blockedPeople: .page(.blockedPeople)
        case .accessKeys: .page(.accessKeys)
        case .platformCalendar: .page(.platformCalendar)
        case .platformPrices: .page(.platformPrices)
        case .platformPromotions: .page(.platformPromotions)
        }
    }

    /// The same for a mechanisator, whose whole app is one screen (#465): it
    /// holds the farm's map and their tasks, so both words open it.
    func opening(id: String?, name: String?, onOneScreen: Bool) -> Opening? {
        onOneScreen && self == .map ? .surface(MechanisatorHomeView.surface) : opening(id: id, name: name)
    }

    /// Why this person cannot be shown the page here, or nil when they can.
    ///
    /// The server already checked the role. The phone checks again because
    /// its own menu hides these rows on the same conditions, and a page
    /// opened past them would show an error instead of a reason.
    func unavailable(for reader: AssistantReader) -> String? {
        switch self {
        case .machines, .members, .farmDetails:
            reader.isAdmin ? nil : AssistantText.notYourRole
        case .inviteFarmer:
            if !reader.has(ReferralsAPI.flag) { AssistantText.pageSwitchedOff }
            else { reader.isOperator ? AssistantText.notYourRole : nil }
        case .accessKeys, .platformCalendar, .platformPrices, .platformPromotions:
            reader.runsThePlatform ? nil : AssistantText.notYourRole
        case .channels, .channel, .forYou:
            reader.has(ChannelsAPI.flag) ? nil : AssistantText.pageSwitchedOff
        case .library:
            reader.has(LibraryAPI.flag) ? nil : AssistantText.pageSwitchedOff
        case .publicPage:
            reader.has(FarmBrandAPI.flag) ? nil : AssistantText.pageSwitchedOff
        case .blockedPeople:
            reader.has(SafetyAPI.blockFlag) ? nil : AssistantText.pageSwitchedOff
        default:
            // A surface the farm has switched off is in neither the bar nor
            // the menu, and the router would open nothing.
            if case .surface(let surface)? = opening(id: nil, name: nil, onOneScreen: reader.onOneScreen), !reader.surfaces.contains(surface) {
                AssistantText.pageSwitchedOff
            } else {
                nil
            }
        }
    }
}

/// What decides which pages a person has, read once per answer.
struct AssistantReader: Sendable {
    var isAdmin = false
    var isOperator = false
    var runsThePlatform = false
    /// A mechanisator's app (`MechanisatorHomeView`).
    var onOneScreen = false
    /// The surfaces in the bar and in «Меню».
    var surfaces: Set<AppSurface> = []
    var flags: Set<String> = []

    func has(_ flag: String) -> Bool { flags.contains(flag) }

    /// The flags `unavailable(for:)` asks about.
    static let askedFlags = [ReferralsAPI.flag, ChannelsAPI.flag, LibraryAPI.flag, FarmBrandAPI.flag,
                             SafetyAPI.blockFlag]

    @MainActor
    static func current(_ router: AppRouter) -> AssistantReader {
        let user = CurrentUserStore.shared.user
        return AssistantReader(
            isAdmin: user?.permissions?.canAdmin == true,
            // Unknown until the person is read, and then not an invitation.
            isOperator: user?.isOperator ?? true,
            runsThePlatform: FarmStore.shared.activeFarm?.offersPlatformPrices == true,
            onOneScreen: router.onOneScreen,
            surfaces: Set(router.bar).union(router.menu).union(router.onOneScreen ? MechanisatorHomeView.inTheMenu : []),
            flags: Set(askedFlags.filter { FeatureFlags.shared.isOn($0) }))
    }
}
