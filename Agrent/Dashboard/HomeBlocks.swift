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
/// server arrives as `unavailable` beside one that did not
/// (`HomeBlockState`).
///
/// ── Only when there is something (owner, 2026-12-22) ──
///
/// A block draws when it has rows, and is hidden otherwise (`isShown`): no
/// «nothing here», and no «could not load» for a block that may be empty.
///
/// ── Never on disk ──
///
/// «Чакат отговор» carries another person's words, and messaging never
/// touches disk here (`ResponseCache` holds none of it). So this read is not
/// cached, exactly as the web keeps it out of its persistent SWR store: with
/// no signal the blocks are not there.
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
    case ok, off, unavailable

    static var unknownCase: Self { .unavailable }
}

struct HomeBlocks: Decodable, Equatable, Sendable {
    let awaitingAnswer: AwaitingAnswer
    let topThreads: TopThreads

    struct AwaitingAnswer: Decodable, Equatable, Sendable {
        let state: HomeBlockState
        let items: [Item]
        /// The server read only the newest page of the inbox; a request older
        /// than that is not counted, and the block says so.
        let truncated: Bool

        var isShown: Bool { state == .ok && !items.isEmpty }

        struct Item: Decodable, Equatable, Identifiable, Sendable {
            let conversationId: String
            let lastMessageAtRaw: String
            /// The newest message's text. Nil when it was deleted, or is a
            /// photo without words.
            let preview: String?
            /// Which of the two. Nil from a server that does not say: then as
            /// before, «Изтрито съобщение».
            let newestDeleted: Bool?
            /// Who wrote: the same identity a direct message's sender carries
            /// (`DmPersonIdentity`, agri-saas #3772) — a name and a farm,
            /// never an id. Nil from a server before it, or one this build
            /// cannot read: the row is then as it was, with no name line.
            let from: DmPersonIdentity?

            var id: String { conversationId }
            var lastMessageAt: Date? { BgDate.parseInstantOrDay(lastMessageAtRaw) }
            /// «{name}, {farm}», whichever there is, «Потребител» for neither
            /// (as #878 names a sender); nil only when `from` is missing.
            var name: String? { from?.label }
            var words: String {
                preview?.recorded ?? (newestDeleted == false ? ChatWords.photo : HomeBlockWords.awaitingNoPreview)
            }

            init(conversationId: String, lastMessageAtRaw: String, preview: String?, newestDeleted: Bool? = nil,
                 from: DmPersonIdentity? = nil) {
                self.conversationId = conversationId
                self.lastMessageAtRaw = lastMessageAtRaw
                self.preview = preview
                self.newestDeleted = newestDeleted
                self.from = from
            }

            init(from decoder: any Decoder) throws {
                let c = try decoder.container(keyedBy: CodingKeys.self)
                conversationId = try c.decode(String.self, forKey: .conversationId)
                lastMessageAtRaw = try c.decode(String.self, forKey: .lastMessageAtRaw)
                preview = try c.decodeIfPresent(String.self, forKey: .preview)
                newestDeleted = try c.decodeIfPresent(Bool.self, forKey: .newestDeleted)
                // An odd `from` costs the name, never the row.
                from = (try? c.decodeIfPresent(DmPersonIdentity.self, forKey: .from)) ?? nil
            }

            enum CodingKeys: String, CodingKey {
                case conversationId, preview, newestDeleted, from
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

        var isShown: Bool { state == .ok && !items.isEmpty }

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
    static let awaitingTitle = "Чакат отговор"
    static let awaitingNoPreview = "Изтрито съобщение"
    static let awaitingTruncated = "Проверяват се само последните 20 разговора."

    static let threadsTitle = "Активни теми"
    /// A post with no text: a photo, or a voice note with no caption, so
    /// neither noun. The web uses the same words.
    static let threadNoText = "Публикация без текст"
    static func replies(_ n: Int) -> String { "Отговори: \(n)" }
}
