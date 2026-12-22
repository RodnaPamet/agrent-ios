import Foundation

/// P10.4: «Начало»'s four blocks from the server, in ONE read (owner ruling
/// 2026-12-21; agri-saas #3753, `getHomeBlocks`).
///
///   «Чакат отговор»       direct messages waiting for THIS person's answer
///   «Цени на зърното»     the benchmark price of the four headline crops
///   «Днес в стопанството» open tasks due today or overdue, today's journal
///   «Активни теми»        the busiest threads in channels the person joined
///
/// Followed farms are deliberately absent: the ruling dropped them.
///
/// ── Each block answers for itself ──
///
/// One request, but four `state`s, and a block that failed on the server
/// arrives as `unavailable` beside three that did not. Read as the server
/// means them (`HomeBlockState`): `off` draws NOTHING, `restricted` says the
/// farm is past due and offers no way to pay (App Store 3.1.1),
/// `unavailable` says the block could not be read, and only `ok` with an
/// empty list means there is nothing.
///
/// ── Never on disk ──
///
/// «Чакат отговор» carries another person's words, and messaging never
/// touches disk here (`ResponseCache` holds none of it). So this read is not
/// cached, exactly as the web keeps it out of its persistent SWR store: with
/// no signal the blocks say they could not load.
enum HomeBlocksAPI {
    /// `GET /api/t/{slug}/dashboard/home` (`getHomeBlocks`), `no-store`.
    static var path: String { "\(FarmPath.root)/dashboard/home" }

    static func load() async throws -> HomeBlocks {
        try await APIClient.shared.get(path, as: HomeBlocks.self)
    }
}

/// A block's state. An unknown value is `unavailable` (the coordinator's
/// rule): a state this build cannot read is a block it cannot vouch for, and
/// drawing it as `ok` could say «nothing here» about something that is there.
enum HomeBlockState: String, LenientDecodable, Sendable {
    case ok, off, restricted, unavailable

    static var unknownCase: Self { .unavailable }
}

struct HomeBlocks: Decodable, Equatable, Sendable {
    /// The Europe/Sofia day the blocks describe, `YYYY-MM-DD`.
    let today: String
    let awaitingAnswer: AwaitingAnswer
    let prices: Prices
    let farmToday: FarmToday
    let topThreads: TopThreads

    struct AwaitingAnswer: Decodable, Equatable, Sendable {
        let state: HomeBlockState
        let items: [Item]
        /// The server read only the newest page of the inbox; a request older
        /// than that is not counted, and the block says so.
        let truncated: Bool

        struct Item: Decodable, Equatable, Identifiable, Sendable {
            let conversationId: String
            let lastMessageAtRaw: String
            /// The newest message's text, or nil when it was deleted.
            let preview: String?

            var id: String { conversationId }
            var lastMessageAt: Date? { BgDate.parseInstantOrDay(lastMessageAtRaw) }

            enum CodingKeys: String, CodingKey {
                case conversationId, preview
                case lastMessageAtRaw = "lastMessageAt"
            }
        }

        init(from decoder: any Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            state = try c.decode(HomeBlockState.self, forKey: .state)
            items = try c.decodeIfPresent([Item].self, forKey: .items) ?? []
            truncated = try c.decodeIfPresent(Bool.self, forKey: .truncated) ?? false
        }

        init(state: HomeBlockState, items: [Item], truncated: Bool) {
            self.state = state
            self.items = items
            self.truncated = truncated
        }

        private enum CodingKeys: String, CodingKey { case state, items, truncated }
    }

    struct Prices: Decodable, Equatable, Sendable {
        let state: HomeBlockState
        let items: [Item]
        /// Crops with no usable price at all: named, never silently dropped.
        let missing: [String]

        struct Item: Decodable, Equatable, Identifiable, Sendable {
            /// A slug (`wheat`), said through `CommodityName`.
            let commodity: String
            let pricePerTonne: Double
            let currency: String
            /// `YYYY-MM-DD` of the observation.
            let observedAt: String
            let source: String
            /// Older than its source's freshness window. Shown with its date
            /// and a «Неактуална» mark, never hidden.
            let stale: Bool

            var id: String { commodity }
            var observedDay: Date? { BgDate.parseISODay(observedAt) }
        }

        init(from decoder: any Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            state = try c.decode(HomeBlockState.self, forKey: .state)
            items = try c.decodeIfPresent([Item].self, forKey: .items) ?? []
            missing = try c.decodeIfPresent([String].self, forKey: .missing) ?? []
        }

        init(state: HomeBlockState, items: [Item], missing: [String]) {
            self.state = state
            self.items = items
            self.missing = missing
        }

        private enum CodingKeys: String, CodingKey { case state, items, missing }
    }

    struct FarmToday: Decodable, Equatable, Sendable {
        let state: HomeBlockState
        let tasks: Tasks
        let journal: Journal

        struct Tasks: Decodable, Equatable, Sendable {
            let dueToday: Int
            let overdue: Int
            let items: [DueTask]
        }

        struct DueTask: Decodable, Equatable, Identifiable, Sendable {
            let id: String
            let title: String
            let status: WorkItemStatus
            let dueAtRaw: String
            let overdue: Bool

            var dueAt: Date? { BgDate.parseInstantOrDay(dueAtRaw) }

            enum CodingKeys: String, CodingKey {
                case id, title, status, overdue
                case dueAtRaw = "dueAt"
            }
        }

        /// `off` when the farm has no JOURNAL module: then the line is not
        /// drawn at all.
        struct Journal: Decodable, Equatable, Sendable {
            let state: HomeBlockState
            let count: Int
        }

        init(from decoder: any Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            state = try c.decode(HomeBlockState.self, forKey: .state)
            tasks = try c.decodeIfPresent(Tasks.self, forKey: .tasks) ?? Tasks(dueToday: 0, overdue: 0, items: [])
            journal = try c.decodeIfPresent(Journal.self, forKey: .journal) ?? Journal(state: .off, count: 0)
        }

        init(state: HomeBlockState, tasks: Tasks, journal: Journal) {
            self.state = state
            self.tasks = tasks
            self.journal = journal
        }

        private enum CodingKeys: String, CodingKey { case state, tasks, journal }
    }

    struct TopThreads: Decodable, Equatable, Sendable {
        let state: HomeBlockState
        let items: [Item]

        struct Item: Decodable, Equatable, Identifiable, Sendable {
            let postId: String
            let channelId: String
            let channelNameBg: String
            /// Empty for a post that is only a photo.
            let body: String
            let replyCount: Int

            var id: String { postId }
        }

        init(from decoder: any Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            state = try c.decode(HomeBlockState.self, forKey: .state)
            items = try c.decodeIfPresent([Item].self, forKey: .items) ?? []
        }

        init(state: HomeBlockState, items: [Item]) {
            self.state = state
            self.items = items
        }

        private enum CodingKeys: String, CodingKey { case state, items }
    }
}

/// The blocks' words: the web's `homeBlocks` strings (`messages/bg/app.json`).
enum HomeBlockWords {
    static let restricted = "Не е налично, докато има неплатено задължение по профила."
    static let unavailable = "В момента не може да се зареди."

    static let awaitingTitle = "Чакат отговор"
    static let awaitingEmpty = "Никой не чака Вашия отговор."
    static let awaitingNoPreview = "Изтрито съобщение"
    static let awaitingTruncated = "Проверяват се само последните 20 разговора."

    /// «Цени на зърното» for now; it may later open «Цени днес».
    static let pricesTitle = "Цени на зърното"
    static let pricesEmpty = "Все още няма цени."
    /// The link to «Тенденции» under the prices.
    static let allPrices = "Всички цени"
    static let stale = "Неактуална"
    static func asOf(_ day: String) -> String { "към \(day)" }
    static func missing(_ crops: [String]) -> String { "Няма цена за: \(crops.joined(separator: ", "))" }

    static let farmTodayTitle = "Днес в стопанството"
    static let noTasks = "Няма задачи за днес."
    static let overdue = "Просрочена"
    static let dueToday = "Днес"
    static func dueTodayCount(_ n: Int) -> String { "За днес: \(n)" }
    static func overdueCount(_ n: Int) -> String { "Просрочени: \(n)" }
    static func journalCount(_ n: Int) -> String { "Записи в дневника днес: \(n)" }

    static let threadsTitle = "Активни теми"
    static let threadsEmpty = "Няма активни теми във Вашите канали тази седмица."
    static let threadNoText = "Снимка"
    static func replies(_ n: Int) -> String { "Отговори: \(n)" }

    /// The sentence a block in a state other than `ok` says; nil for `ok`
    /// and `off`, which say nothing of their own.
    static func notice(for state: HomeBlockState) -> String? {
        switch state {
        case .restricted: restricted
        case .unavailable: unavailable
        case .ok, .off: nil
        }
    }

    /// `212,50 EUR/т`, the exchange's own way of printing a price.
    static func price(_ item: HomeBlocks.Prices.Item) -> String {
        "\(amount(item.pricePerTonne)) \(item.currency)/т"
    }

    /// `212,50 евро на тон`: the printed «EUR/т» is read out as letters.
    static func spokenPrice(_ item: HomeBlocks.Prices.Item) -> String {
        "\(amount(item.pricePerTonne)) \(CurrencyWords.name(item.currency, afterNumber: true)) на тон"
    }

    private static func amount(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(2)).grouping(.automatic).locale(BgDate.locale))
    }
}
