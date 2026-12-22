import Foundation

/// P10.4: two of «Дом»'s blocks from the server, in ONE read (owner ruling
/// 2026-12-21; agri-saas #3753, `getHomeBlocks`).
///
///   «Чакат отговор»   direct messages waiting for THIS person's answer
///   «Активни теми»    the busiest threads in channels the person joined
///
/// The ruling's other two, today's grain prices and today on the farm, were
/// dropped on 2026-12-22 (coordinator, after the owner pointed it out):
/// «Дом» already has «Цени на моите култури» (opening «Тенденции») and
/// «Моите задачи» in its default set, with «Последни записи» in the picker.
/// The server stops sending `prices` and `farmToday`; the phone never read
/// them, so a server that still does is decoded past. Followed farms are
/// absent too: the ruling dropped them.
///
/// ── Each block answers for itself ──
///
/// One request, but a `state` per block, and a block that failed on the
/// server arrives as `unavailable` beside one that did not. Read as the server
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
}
