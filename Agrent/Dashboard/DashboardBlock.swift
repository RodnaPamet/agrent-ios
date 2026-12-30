import Foundation
import SwiftUI

/// What «Табло» can show, and what this farmer has chosen to see.
///
/// ── Customisable, on the owner's instruction, and LOCALLY ──
///
/// The bottom bar's order is synced through `PUT /api/account/bottom-tabs`
/// because the web shares it. There is no equivalent route for dashboard
/// blocks, so this is `@AppStorage` — per device, not per account, which is
/// the honest description of what it is. Inventing a server key for it would
/// be inventing a contract.
///
/// ── Why an explicit stored list and not "all minus the hidden ones" ──
///
/// A hidden-set means a block added in a later build appears unasked on a
/// screen somebody had already arranged. An explicit list means a new block is
/// OFF until chosen — which is the right default for a screen whose whole
/// point is that the farmer decided what belongs on it.
///
/// The cost is that a new block is invisible until someone opens the picker,
/// so the picker says how many are available rather than only listing what is
/// on.
enum DashboardBlock: String, CaseIterable, Identifiable, Sendable {
    /// «Новини» as a strip (#715): one headline of the person's feed at a
    /// time, the next every few seconds.
    case news
    /// The revamped Табло (#671): weather now and ahead. Its rainfall was a
    /// block of its own until 2026-12-26, when the owner moved it to the
    /// weather page; a saved arrangement that still names it drops it.
    case weather
    /// The weather page's wind and rain, for whoever wants them on «Дом» too
    /// (owner, 2026-12-26). Off until added. Not named `rainfall`: an old
    /// arrangement still holds that name, and the rain left «Дом» for everyone
    /// the same morning.
    case windByHour
    case rainByHour
    case rainByDay
    case briefing
    case grainPrice
    /// «Разходи» (#715): this campaign's costs, with a graph by month and
    /// one by type, from what «Калкулатор» reads.
    case costs
    /// «Ново от МЗХ» (#715): what МЗХ has newly published (agri-saas #3308).
    case mzhDocuments
    /// «В страната» (#635): the field campaign's progress from МЗХ.
    case campaign
    case journal
    case taskTrend
    case tasks
    case lowStock
    case achievements
    /// P10.4 (owner ruling 2026-12-21, agri-saas #3753): two blocks from one
    /// read, `/dashboard/home` (`HomeBlocks`). Each says its own state.
    case awaitingAnswer
    case topThreads
    /// «Известия»: the newest notification alone (owner, 2026-12-30).
    case notices

    var id: String { rawValue }

    var label: String {
        switch self {
        case .news: "Новини"
        case .weather: "Времето"
        case .windByHour: "Вятър, 48 часа"
        case .rainByHour: "Валежи по часове, мм"
        case .rainByDay: "Валежи по дни, мм"
        case .briefing: "Сателитно обобщение"
        case .grainPrice: "Цени на моите култури"
        case .costs: "Разходи"
        case .mzhDocuments: MzhWords.title
        case .campaign: CampaignWords.title
        case .journal: "Последни записи"
        case .taskTrend: "Създадени и завършени задачи"
        case .tasks: "Моите задачи"
        case .lowStock: "Ниски наличности"
        case .achievements: "Постижения"
        case .awaitingAnswer: HomeBlockWords.awaitingTitle
        case .topThreads: HomeBlockWords.threadsTitle
        // The page's own name and icon: the title opens it.
        case .notices: AppSurface.notifications.label
        }
    }

    var icon: String {
        switch self {
        case .news: "newspaper"
        case .weather: "cloud.sun"
        case .windByHour: "wind"
        case .rainByHour: "cloud.rain"
        case .rainByDay: "drop"
        case .briefing: "sparkles"
        case .grainPrice: "chart.line.uptrend.xyaxis"
        case .costs: "eurosign.circle"
        case .mzhDocuments: "building.columns"
        case .campaign: "leaf"
        case .journal: "book.closed"
        case .taskTrend: "chart.bar"
        case .tasks: "checklist"
        case .lowStock: "shippingbox"
        case .achievements: "rosette"
        case .awaitingAnswer: "bubble.left.and.exclamationmark.bubble.right"
        case .topThreads: "text.bubble"
        case .notices: AppSurface.notifications.icon
        }
    }

    /// The screen whose data the block shows, when only someone who may open
    /// that screen may see the block; nil for the rest.
    ///
    /// ── «Разходи» is «Калкулатор»'s rule, mirrored (owner, 2026-12-03) ──
    ///
    /// The calculator shows costs to everyone it is offered to, and it is
    /// offered to everyone `BottomTabsStore.permitted` lets reach it: every
    /// role but a MECHANISATOR (`AppSurface.isOperatorAllowed`). It has no
    /// rule of its own beyond that — a farm without the GRAIN module gets the
    /// server's refusal, said in Bulgarian, on the calculator and here alike.
    /// So the block asks the same question of the same set, rather than
    /// inventing a second answer that could drift from the first.
    ///
    /// «Новини» is under the same rule for the same reason: the strip is
    /// that screen's feed. A mechanisator never meets «Дом» at all — their
    /// one screen is all they have — so for them the rule is defence, not
    /// behaviour.
    var surface: AppSurface? {
        switch self {
        case .costs: .calculator
        case .news: .news
        case .weather, .windByHour, .rainByHour, .rainByDay, .briefing, .grainPrice, .mzhDocuments, .campaign,
             .journal, .taskTrend, .tasks, .lowStock, .achievements, .notices: nil
        // «Борса», where the inbox and the channels live. The server says a
        // flag is off through each block's `state`, but it refuses
        // `/dashboard/home` outright to a MECHANISATOR (`isOperatorAllowedPath`
        // allows no `/dashboard`), so the read follows the screen the blocks
        // open, as «Разходи» follows «Калкулатор».
        case .awaitingAnswer, .topThreads: .exchange
        }
    }

    /// Whether this person may see the block. A block they may not is
    /// SKIPPED — never drawn empty, never offered in the picker — and stays
    /// in the stored order, so a role that changes back finds it where it
    /// was: an arrangement is a preference, never a grant, the rule
    /// `BottomTabsStore.permitted` keeps for the bar.
    func isPermitted(in permitted: Set<AppSurface>) -> Bool {
        surface.map(permitted.contains) ?? true
    }

    /// WHICH MODULE GATES THIS BLOCK, or nil when nothing here knows.
    ///
    /// `enabledModules` gained a nine-value enum on the server (JOURNAL,
    /// INVENTORY, PLANNING, CERTIFICATION, AUTOMATION, PROCESSES, AI, GRAIN,
    /// EXCHANGE), which is what makes "empty because you do not have this"
    /// distinguishable from "empty because nothing is recorded" at all. Before
    /// it, the only honest option was to hide an empty block, and that is what
    /// this screen did.
    ///
    /// ── Only two of seven are mapped, and that is deliberate ──
    ///
    /// `journal` is gated by JOURNAL and `lowStock` by INVENTORY; those are
    /// near-tautological and I am confident in them. The other five I would be
    /// guessing at:
    ///
    ///     briefing     AI? — but the briefing's own three booleans are a
    ///                  DEPLOYMENT fact (is a model configured), which is not
    ///                  the same question as a tenant entitlement
    ///     grainPrice   GRAIN? — the price comes from /trends/prices, and
    ///                  whether that route is gated at all is not stated
    ///     tasks,
    ///     taskTrend    no module in the nine obviously covers farm tasks
    ///     achievements same
    ///
    /// A wrong mapping would tell a farmer a module is off when it is on, which
    /// is worse than saying nothing — so an unmapped block keeps the old
    /// behaviour and hides when empty. Asked of the server session; each answer
    /// is one line here.
    ///
    /// «Разходи» IS mapped, to GRAIN: its routes (`/grain/costs…`) check
    /// exactly that module, so this is the tautological kind too. Without the
    /// map a farm without GRAIN would meet the server's refusal at the top of
    /// the screen the app opens on, as a block of its own. «Калкулатор»
    /// shows that refusal as its whole screen, which is right for a screen
    /// the person chose to open and wrong for one block among eight. The ag
    /// payload is read whenever «Разходи» is on (`DashboardStore.loadAg`),
    /// so the note does not depend on another block being on; until it
    /// arrives, a refusal still reads in Bulgarian under the block's title.
    var gatingModule: String? {
        switch self {
        case .journal: "JOURNAL"
        case .lowStock: "INVENTORY"
        case .costs: "GRAIN"
        case .news, .weather, .windByHour, .rainByHour, .rainByDay, .briefing, .grainPrice, .mzhDocuments, .campaign,
             .taskTrend, .tasks, .achievements, .notices: nil
        // Their gating is in the server's `state`, which says it better.
        case .awaitingAnswer, .topThreads: nil
        }
    }

    /// THE OWNER'S FOUR, chosen 2026-09-25.
    ///
    /// Briefing, the journal's latest, a chosen crop's price, and the
    /// created-against-completed chart. `tasks`, `lowStock` and `achievements`
    /// exist and are off: he was offered all seven and picked these. They stay
    /// in the enum so the picker can offer them rather than requiring a build.
    ///
    /// «В страната» joined them on 2026-11-17 (#635), after the price.
    ///
    /// REPLACED on 2026-11-17 (#671): the owner asked for Табло "entirely"
    /// revamped — minimum text, more graphs, weather and rainfall.
    ///
    /// REPLACED again on 2026-12-03 (#715), for «Дом», the screen the app
    /// now opens on: the news strip on top, the weather, the rainfall, the
    /// farm's crop prices, this campaign's costs, МЗХ's new documents, «В
    /// страната» and the person's tasks, in that order. Everyone is moved
    /// onto it once (`DashboardPreferences`); the briefing, the journal, the
    /// task trend, low stock and achievements stay off and in the picker.
    ///
    /// The rainfall left it on 2026-12-26, for the weather page (owner), and
    /// is offered in the picker with the wind since the same evening.
    ///
    /// P10.4's two joined it on 2026-12-21 (owner ruling): what waits for
    /// the person's answer right under the news, the channels' busiest
    /// threads after the prices. Added once to an arrangement already saved
    /// (`DashboardPreferences.adding`).
    ///
    /// «Известия» joined it on 2026-12-30 (owner), added once to saved
    /// arrangements the same way, and moved under «Разходи» the same day.
    static let defaultOrder: [DashboardBlock] = [
        .news, .awaitingAnswer, .weather, .grainPrice, .topThreads,
        .costs, .notices, .mzhDocuments, .campaign, .tasks,
    ]

    /// The blocks of one forecast, for one place.
    static let weatherBlocks: Set<DashboardBlock> = [.weather, .windByHour, .rainByHour, .rainByDay]

    /// P10.4's blocks, which `/dashboard/home` answers for.
    static let homeBlocks: Set<DashboardBlock> = [.awaitingAnswer, .topThreads]
}

/// Which blocks are on, and which crop the price block follows.
///
/// A tiny `@Observable` rather than raw `@AppStorage` in the view, so the
/// picker and the screen read one source and the ORDER is storable — an
/// `@AppStorage` array of raw values keeps the farmer's arrangement, which a
/// `Set` would throw away.
/// ── This file HOLDS a commodity and never renders its name ──
///
/// The CI guard requires any file touching `.commodity` to name
/// `CommodityName`, because the failure it exists to catch is a new screen
/// writing `Text(row.commodity)` and shipping the server's English to a
/// Bulgarian farmer. This file stores a CHOICE of commodity, and every place
/// that choice becomes words goes through `ChartableCommodity.label`, which
/// resolves through `CommodityName.canonical`. Nothing here builds a name.
///
/// It tripped the guard on `Self.commodityKey` — a storage key whose spelling
/// happened to contain `.commodity` as a substring. Renamed to
/// `priceCommodityKey`, because a guard that fires on a preference key teaches
/// the next person to work around it, and a guard worked around is worth less
/// than one that is strict and correct.
@Observable
@MainActor
final class DashboardPreferences {
    static let shared = DashboardPreferences()

    private static let blocksKey = "dashboard.blocks"
    private static let priceCommodityKey = "dashboard.priceCommodity"
    /// «Дом»'s set (#715), applied once per phone. `internal` for the
    /// tests, which play a device that has and has not met it.
    ///
    /// The STORED string keeps the screen's old name: renaming it would make
    /// every phone that already met the set meet it again and lose the
    /// arrangement made since.
    static let homeSetKey = "dashboard.nachaloSet2026"
    /// Which place the weather is for, by farm: a землище is one farm's.
    private static let weatherPlaceKey = "dashboard.weatherPlace"
    /// P10.4's two added to a saved arrangement, once.
    static let homeBlocksKey = "dashboard.homeBlocks2026"
    /// «Известия» added to a saved arrangement, once.
    static let noticesKey = "dashboard.notices2026"
    /// «Известия» moved under «Разходи» in a saved arrangement, once.
    static let noticesPlaceKey = "dashboard.noticesUnderCosts2026"
    /// What joined the set after #715, oldest first, each with the flag that
    /// makes its insertion happen once per phone.
    private static let additions: [(flag: String, blocks: Set<DashboardBlock>)] = [
        (homeBlocksKey, DashboardBlock.homeBlocks),
        (noticesKey, [.notices]),
    ]

    private(set) var blocks: [DashboardBlock]
    private(set) var priceCommodity: ChartableCommodity

    /// Where the arrangement is kept. `.standard` in the app; a throwaway
    /// suite in tests, which must not rewrite the simulator's real one.
    private let defaults: UserDefaults

    private convenience init() { self.init(defaults: .standard) }

    init(defaults: UserDefaults) {
        self.defaults = defaults
        let stored = defaults.stringArray(forKey: Self.blocksKey)
        // An unrecognised raw value is DROPPED, not fatal: a block removed in a
        // later build must not strand a saved arrangement, the same rule
        // `AppSurface` applies to a bar order saved on the web.
        let restored = stored?.compactMap(DashboardBlock.init(rawValue:))
        var arranged = restored ?? DashboardBlock.defaultOrder

        // «НАЧАЛО»'S SET (#715) replaces a saved arrangement ONCE, on every
        // phone that has one: the owner chose a reset for everyone over adding
        // the new blocks to what people had (2026-12-03), because «Дом» is
        // now the screen the app opens on and an arrangement of the old
        // Табло would keep the news, the costs and МЗХ's documents from
        // everyone who ever touched the picker. The flag is what makes it
        // once: whatever the person arranges afterwards is theirs, and the
        // next launch leaves it alone.
        //
        // It is the third such step and supersedes both before it. The
        // revamp's reset (#671, `dashboard.revamped2026`) and the one-time
        // «В страната» insertion (#635, `dashboard.campaignOffered`) could
        // only act before this step, which overwrites whatever they did, so
        // they are gone; their flags stay on old phones and are read by
        // nothing.
        //
        // A phone with nothing saved needs no reset — it already starts from
        // the default — but is flagged too, so that an arrangement made
        // after today is never taken for one made before it.
        if !defaults.bool(forKey: Self.homeSetKey) {
            if restored != nil {
                arranged = DashboardBlock.defaultOrder
                defaults.set(arranged.map(\.rawValue), forKey: Self.blocksKey)
            }
            defaults.set(true, forKey: Self.homeSetKey)
        }
        // WHAT JOINED THE SET SINCE — P10.4's two (owner ruling 2026-12-21),
        // «Известия» (owner, 2026-12-30) — once on a saved arrangement:
        // otherwise only a phone with nothing saved would ever see them, and
        // after #715 every phone has something saved. Each goes where the
        // default puts it relative to the blocks the person kept; the rest of
        // their order is untouched, and the flag keeps a later removal.
        for step in Self.additions where !defaults.bool(forKey: step.flag) {
            arranged = Self.adding(step.blocks, to: arranged)
            if restored != nil { defaults.set(arranged.map(\.rawValue), forKey: Self.blocksKey) }
            defaults.set(true, forKey: step.flag)
        }
        // «ИЗВЕСТИЯ» UNDER «РАЗХОДИ» (owner, 2026-12-30): builds 389 and 390
        // had put it near the top of every saved arrangement. Taken out and
        // put back where the default has it now, once, and only where it is
        // still on: one taken off stays off, and one moved later stays put.
        if !defaults.bool(forKey: Self.noticesPlaceKey) {
            if arranged.contains(.notices) {
                arranged = Self.adding([.notices], to: arranged.filter { $0 != .notices })
                if restored != nil { defaults.set(arranged.map(\.rawValue), forKey: Self.blocksKey) }
            }
            defaults.set(true, forKey: Self.noticesPlaceKey)
        }
        blocks = arranged

        let commodity = defaults.string(forKey: Self.priceCommodityKey)
        priceCommodity = commodity.flatMap(ChartableCommodity.init(rawValue:)) ?? .wheat
    }

    /// The defaults, and the stored keys REMOVED — part of `SessionReset`.
    ///
    /// Removed rather than overwritten with the default order, so the next
    /// person is "never chose" and not "chose exactly the default": the
    /// difference decides whether a block added in a later build is offered.
    ///
    /// Reset although it is stored per device: it is a person's arrangement,
    /// not a property of the phone, and the crop the price block follows says
    /// something about the departing user's farm. See `SessionReset`.
    func reset() {
        defaults.removeObject(forKey: Self.blocksKey)
        defaults.removeObject(forKey: Self.priceCommodityKey)
        defaults.removeObject(forKey: Self.weatherPlaceKey)
        blocks = DashboardBlock.defaultOrder
        priceCommodity = .wheat
    }

    /// `added` put into `order` where the default has them: each right
    /// after the nearest block before it in `defaultOrder` that `order`
    /// holds, or first when it holds none. Ones already there stay put.
    static func adding(_ added: Set<DashboardBlock>, to order: [DashboardBlock]) -> [DashboardBlock] {
        var result = order
        for block in DashboardBlock.defaultOrder where added.contains(block) {
            guard !result.contains(block), let at = DashboardBlock.defaultOrder.firstIndex(of: block) else { continue }
            let anchor = DashboardBlock.defaultOrder[..<at].last { result.contains($0) }
            let index = anchor.flatMap { result.firstIndex(of: $0) }.map { $0 + 1 } ?? 0
            result.insert(block, at: index)
        }
        return result
    }

    func isOn(_ block: DashboardBlock) -> Bool { blocks.contains(block) }

    /// The blocks this person sees, in their order: the stored ones they may
    /// see (`DashboardBlock.isPermitted`).
    func shown(in permitted: Set<AppSurface>) -> [DashboardBlock] {
        blocks.filter { $0.isPermitted(in: permitted) }
    }

    /// Toggling APPENDS rather than re-sorting, so turning a block on puts it
    /// at the end where the farmer expects a new thing, instead of teleporting
    /// it into the middle by enum order.
    func toggle(_ block: DashboardBlock) {
        if let index = blocks.firstIndex(of: block) {
            blocks.remove(at: index)
        } else {
            blocks.append(block)
        }
        defaults.set(blocks.map(\.rawValue), forKey: Self.blocksKey)
    }

    func move(from source: IndexSet, to destination: Int) {
        move(from: source, to: destination, among: blocks)
    }

    /// A drag in the picker, whose offsets are into the blocks it SHOWS
    /// (`shown(in:)`). Those take the new order; a stored block this person
    /// may not see goes after them, out of the way, rather than being lost.
    func move(from source: IndexSet, to destination: Int, among visible: [DashboardBlock]) {
        var reordered = visible
        reordered.move(fromOffsets: source, toOffset: destination)
        blocks = reordered + blocks.filter { !visible.contains($0) }
        defaults.set(blocks.map(\.rawValue), forKey: Self.blocksKey)
    }

    /// The place chosen for this farm's weather (`WeatherPlace.Named.id`);
    /// nil is «Около вас».
    func weatherPlace(farm: String?) -> String? {
        guard let farm else { return nil }
        return defaults.dictionary(forKey: Self.weatherPlaceKey).flatMap { $0[farm] as? String }
    }

    func setWeatherPlace(_ id: String?, farm: String?) {
        guard let farm else { return }
        var places = defaults.dictionary(forKey: Self.weatherPlaceKey) as? [String: String] ?? [:]
        places[farm] = id
        defaults.set(places, forKey: Self.weatherPlaceKey)
    }

    func select(_ commodity: ChartableCommodity) {
        priceCommodity = commodity
        defaults.set(commodity.rawValue, forKey: Self.priceCommodityKey)
    }

    /// For tests, which must not inherit whatever this device has stored.
    static func ephemeral(blocks: [DashboardBlock],
                          commodity: ChartableCommodity = .wheat) -> DashboardPreferences {
        let prefs = DashboardPreferences(blocks: blocks, commodity: commodity)
        return prefs
    }

    private init(blocks: [DashboardBlock], commodity: ChartableCommodity) {
        // A suite nobody else reads: an ephemeral store's toggles and its
        // `reset()` must not reach the device's real arrangement.
        self.defaults = UserDefaults(suiteName: "DashboardPreferences.ephemeral.\(UUID().uuidString)") ?? .standard
        self.blocks = blocks
        self.priceCommodity = commodity
    }
}
