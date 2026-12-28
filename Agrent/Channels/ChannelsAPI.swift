import Foundation

/// «Канали» (P9.8, #583; owner 2026-11-12): the public topic channels every
/// farm shares, by crop, by oblast and by input. Contract: agri-saas #2986.
///
/// ── Not a farm's data ──
///
/// `/api/social/…` has no farm in its path: a channel has no tenant, and a
/// member of three farms sees the same channels under all three. The
/// server's MECHANISATOR confinement only engages on a tenant path, so every
/// role reaches these routes (#2986 §1).
///
/// ── What the server does not do yet, so the phone does not pretend ──
///
/// No realtime: the open feed polls. No unread counts until the server
/// writes a read cursor (owner chose to add one). No author names until the
/// server sends them (owner chose name + farm): a post never shows an id.
/// No mentions inbox and no mute: both are inert server-side (#2987).
/// Behind `social.channels`, off in production until the owner switches it.
enum ChannelsAPI {
    static let flag = "social.channels"

    static let listPath = "/api/social/channels"
    /// The directory. With a farm (agri-saas #3858) the server also marks the
    /// channels that suit it: a crop it grows, the region its blocks are in.
    static func directoryPath(farm: String?) -> String {
        guard let farm, !farm.isEmpty else { return listPath }
        return "\(listPath)?tenantSlug=\(URLEscape.queryValue(farm))"
    }
    static func feedPath(_ channelID: String, before: Date? = nil, beforeID: String? = nil, limit: Int = 50) -> String {
        "\(listPath)/\(URLEscape.segment(channelID))?limit=\(limit)" + page(before: before, id: beforeID)
    }
    static func repliesPath(_ postID: String, after: Date? = nil, limit: Int = 50) -> String {
        var path = "/api/social/channel-posts/\(URLEscape.segment(postID))/replies?limit=\(limit)"
        if let after { path += "&after=\(cursor(after))" }
        return path
    }
    static func postPath(_ channelID: String) -> String { "\(listPath)/\(URLEscape.segment(channelID))/posts" }
    static func replyPath(_ postID: String) -> String { "/api/social/channel-posts/\(URLEscape.segment(postID))/replies" }
    static func resolvedPath(_ postID: String) -> String { "/api/social/channel-posts/\(URLEscape.segment(postID))/resolved" }
    /// One post by id (agri-saas #3030): the post a permalink names, its
    /// channel, and its parent when it is a reply. A removed post answers 200
    /// collapsed, since a link can predate the removal.
    static func onePostPath(_ postID: String) -> String { "/api/social/channel-posts/\(URLEscape.segment(postID))" }
    static func joinPath(_ channelID: String) -> String { "\(listPath)/\(URLEscape.segment(channelID))/join" }
    /// Moves the person's read cursor to NOW (agri-saas #2990). No body: the
    /// server takes its own clock, so a phone with a wrong one cannot park
    /// the cursor in the future.
    static func readPath(_ channelID: String) -> String { "\(listPath)/\(URLEscape.segment(channelID))/read" }
    /// Muting stops the mention and reply PUSH in this channel (#601,
    /// agri-saas #3050). From the next post on: a push already on its way is
    /// not withdrawn.
    static func mutePath(_ channelID: String) -> String { "\(listPath)/\(URLEscape.segment(channelID))/mute" }
    /// A photo or a voice note as a post (P9.6, agri-saas #3045).
    static func mediaPath(_ channelID: String) -> String { "\(listPath)/\(URLEscape.segment(channelID))/media" }
    /// The bytes, for MEMBERS only: a non-member reads the post and gets a
    /// 404 here, by design (a recording carries the speaker's voice).
    static func attachmentPath(_ postID: String) -> String {
        "/api/social/channel-posts/\(URLEscape.segment(postID))/attachment"
    }

    /// Who «@» may name (agri-saas #3858): members of this channel with a
    /// published name, at most eight, never the member list.
    static func mentionablePath(_ channelID: String, query: String) -> String {
        "\(listPath)/\(URLEscape.segment(channelID))/mentionable?q=\(URLEscape.queryValue(query))"
    }
    /// «Полезно» on a post or a reply: PUT says it, DELETE takes it back.
    static func helpfulPath(_ postID: String) -> String { "/api/social/channel-posts/\(URLEscape.segment(postID))/helpful" }

    /// The page cursor: the server's own ISO instant, percent-escaped (`+`
    /// and `:` in a query).
    static func cursor(_ date: Date) -> String {
        BgDate.isoInstant(date).addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? BgDate.isoInstant(date)
    }

    /// The page cursor's query: the oldest row's instant AND its id.
    ///
    /// Posts written by one statement share an instant to the millisecond
    /// (the server's `now()` holds for a transaction; a batch of cards is one
    /// `createMany`), and with the instant alone a strict `before` dropped
    /// every row tied with the page's last one: five tied, paged two at a
    /// time, came back as two (backend 2, 2026-11-15). The id breaks the tie.
    /// A server from before `beforeId` reads its parameters by name and never
    /// reads this one, so it is sent either way.
    static func page(before: Date?, id: String?) -> String {
        guard let before else { return "" }
        var query = "&before=\(cursor(before))"
        if let id { query += "&beforeId=\(URLEscape.queryValue(id))" }
        return query
    }

    static let maxBody = 4000

    static func channels() async throws -> [Channel] { try await directory().channels }

    static func directory(farm: String? = nil) async throws -> ChannelDirectory {
        let data = try await APIClient.shared.data(for: directoryPath(farm: farm))
        return try await APIClient.shared.decode(data, as: ChannelDirectory.self)
    }

    static func mentionable(_ channelID: String, query: String) async throws -> [Mentionable] {
        struct People: Decodable, Sendable { let people: [Mentionable] }
        let data = try await APIClient.shared.data(for: mentionablePath(channelID, query: query))
        return try await APIClient.shared.decode(data, as: People.self).people
    }

    struct Mentionable: Decodable, Identifiable, Equatable, Sendable {
        let userId: String
        let displayName: String
        var id: String { userId }
    }

    static func feed(_ channelID: String, before: Date? = nil, beforeID: String? = nil) async throws -> ChannelPage {
        let data = try await APIClient.shared.data(for: feedPath(channelID, before: before, beforeID: beforeID))
        return try await APIClient.shared.decode(data, as: ChannelPage.self)
    }

    static func replies(_ postID: String, after: Date? = nil) async throws -> ChannelPage {
        let data = try await APIClient.shared.data(for: repliesPath(postID, after: after))
        return try await APIClient.shared.decode(data, as: ChannelPage.self)
    }

    // MARK: - Writes (the person's own acts; never from tests, CI or A11yShots)

    /// `tenantSlug` (agri-saas #2989): the farm the post is made AS, the one
    /// open on the phone. Recorded at write time and never back-filled, so a
    /// post sent without it names no farm for ever. Channel routes carry no
    /// farm in their path; this is the only place it goes.
    struct NewPost: Encodable, Sendable {
        let body: String
        /// `POST` or `QUESTION`; the server refuses `CARD`.
        let kind: String
        let tenantSlug: String?
        /// The people the text still names (`ChannelMentions.ids`), at most
        /// five; nil when it names nobody.
        var mentionUserIds: [String]? = nil
    }

    struct NewReply: Encodable, Sendable {
        let body: String
        let alsoToChannel: Bool
        let tenantSlug: String?
        var mentionUserIds: [String]? = nil
    }

    /// `idempotencyKey` belongs to the COMPOSED message, minted once by the
    /// composer and reused on a retry (#676). Minting it here gave every
    /// attempt a fresh key, so a send whose answer was lost and was tapped
    /// again published the post twice once the server honours the key.
    static func post(_ channelID: String, _ post: NewPost, idempotencyKey: String) async throws {
        _ = try await APIClient.shared.postReturningData(postPath(channelID), body: post, idempotencyKey: idempotencyKey)
    }

    static func reply(_ postID: String, _ reply: NewReply, idempotencyKey: String) async throws {
        _ = try await APIClient.shared.postReturningData(replyPath(postID), body: reply, idempotencyKey: idempotencyKey)
    }

    static func setResolved(_ postID: String, _ resolved: Bool) async throws {
        _ = try await APIClient.shared.putReturningData(resolvedPath(postID), body: ["resolved": resolved])
    }

    /// The post's count and mine as the server has them after a press, given
    /// or taken back: both answer with them. NOT FIRED from tests, CI or
    /// A11yShots.
    static func setHelpful(_ postID: String, _ helpful: Bool) async throws -> ChannelPost.Helpful {
        let path = helpfulPath(postID)
        let data = try await helpful
            ? APIClient.shared.putReturningData(path, body: EmptyBody())
            : APIClient.shared.deleteReturningData(path)
        return try await APIClient.shared.decode(data, as: ChannelPost.Helpful.self)
    }

    /// My own post or reply (agri-saas #3876). The author's alone, 204 again
    /// when it was already gone, and with no way back: `ChannelPostRemoval`
    /// waits out «Отмени» first. NOT FIRED against production.
    static func deletePost(_ postID: String) async throws {
        _ = try await APIClient.shared.deleteReturningData(onePostPath(postID))
    }

    /// One post carrying a photo or a voice note, with an optional caption.
    /// The field name says which; the server checks the type by its bytes.
    /// `idempotencyKey` is the composed message's, as for `post` (#676): a
    /// retried upload whose first answer was lost returns the first post
    /// instead of publishing the photo or recording twice (agri-saas #3195).
    /// NOT FIRED from tests, CI or A11yShots.
    static func postMedia(_ channelID: String, _ media: ChannelMedia, mentioning: [String], caption: String,
                          tenantSlug: String?, idempotencyKey: String) async throws {
        var fields: [String: String] = [:]
        // The farm it is made as, as in `NewPost`: without it the post names no farm.
        if let tenantSlug { fields["tenantSlug"] = tenantSlug }
        if !caption.isEmpty { fields["body"] = caption }
        if let durationMs = media.durationMs { fields["durationMs"] = String(durationMs) }
        _ = try await APIClient.shared.postMultipart(
            mediaPath(channelID), file: media.data, fileName: media.fileName, mimeType: media.mimeType,
            // One field for each person: the route reads them all by one name.
            fields: fields, repeated: mentioning.map { (name: "mentionUserIds", value: $0) },
            fileField: media.field, idempotencyKey: idempotencyKey)
    }

    static func post(_ postID: String) async throws -> PostLookup {
        let data = try await APIClient.shared.data(for: onePostPath(postID))
        return try await APIClient.shared.decode(data, as: PostLookup.self)
    }

    struct PostLookup: Decodable, Sendable {
        let post: ChannelPost
        let channelId: String
        let parentPostId: String?
    }

    /// «За Вас» (P9.7, agri-saas #2941): mentions of the person and replies
    /// to their posts, across every channel, newest first. `before` is the
    /// oldest item's instant; a bad one is a 400, never page one again.
    static func activityPath(before: Date? = nil, beforeID: String? = nil, limit: Int = 50) -> String {
        "/api/social/activity?limit=\(limit)" + page(before: before, id: beforeID)
    }

    static func activity(before: Date? = nil, beforeID: String? = nil) async throws -> ActivityPage {
        let data = try await APIClient.shared.data(for: activityPath(before: before, beforeID: beforeID))
        return try await APIClient.shared.decode(data, as: ActivityPage.self)
    }

    struct ActivityPage: Decodable, Sendable {
        let items: [ActivityItem]
        let hasMore: Bool
    }

    /// One thing that happened to the person. `reason` is a descriptor, not
    /// a sentence: the phone words it (`ChannelWords.reason`). A post that
    /// both mentions and replies reads `mention`, as its push does.
    struct ActivityItem: Decodable, Identifiable, Equatable, Hashable, Sendable {
        enum Reason: String, Decodable, Sendable { case mention, reply, unknown }
        let post: ChannelPost
        let channelId: String
        let channelNameBg: String
        let reason: Reason
        /// Set on a reply. The row opens the thread either way:
        /// `ChannelLinkView` reads the post and climbs to its parent.
        let parentPostId: String?
        var id: String { post.id }

        private enum CodingKeys: String, CodingKey { case post, channelId, channelNameBg, reason, parentPostId }
        init(from decoder: any Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            post = try c.decode(ChannelPost.self, forKey: .post)
            channelId = try c.decode(String.self, forKey: .channelId)
            channelNameBg = try c.decode(String.self, forKey: .channelNameBg)
            reason = Reason(rawValue: (try? c.decode(String.self, forKey: .reason)) ?? "") ?? .unknown
            parentPostId = try c.decodeIfPresent(String.self, forKey: .parentPostId)
        }
    }

    /// Search (P9.7, agri-saas #3072): posts whose text holds the needle,
    /// NEWEST FIRST. There is no relevance score in this product, so nothing
    /// here may read as "best match". A needle under two characters is a 400
    /// `SEARCH_TOO_SHORT`, so the phone does not send one.
    static let searchMinimum = 2
    /// Over 100 characters after trimming is a 400 `SEARCH_TOO_LONG`
    /// (agri-saas #3725). Counted in UTF-16 units, as the server's string
    /// length is, so an emoji counts as the server counts it.
    static let searchMaximum = 100

    /// The needle cut to what the server takes, never mid-character: a
    /// pasted paragraph searches its first hundred characters rather than
    /// failing.
    static func searchCapped(_ needle: String) -> String {
        guard needle.utf16.count > searchMaximum else { return needle }
        var kept = ""
        var units = 0
        for character in needle {
            let size = character.utf16.count
            guard units + size <= searchMaximum else { break }
            kept.append(character)
            units += size
        }
        return kept.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    enum SearchScope: String, Decodable, Sendable { case joined, all }

    static func searchPath(_ needle: String, scope: SearchScope, before: Date? = nil, beforeID: String? = nil,
                           limit: Int = 50) -> String {
        "/api/social/channel-search?q=\(URLEscape.queryValue(needle))&scope=\(scope.rawValue)&limit=\(limit)"
            + page(before: before, id: beforeID)
    }

    static func search(_ needle: String, scope: SearchScope, before: Date? = nil,
                       beforeID: String? = nil) async throws -> SearchPage {
        let data = try await APIClient.shared.data(for: searchPath(needle, scope: scope, before: before, beforeID: beforeID))
        return try await APIClient.shared.decode(data, as: SearchPage.self)
    }

    /// `scope` is what the server APPLIED, which the screen says, rather
    /// than what was asked.
    struct SearchPage: Decodable, Sendable {
        let hits: [SearchHit]
        let hasMore: Bool
        let scope: SearchScope
    }

    struct SearchHit: Decodable, Identifiable, Equatable, Hashable, Sendable {
        let post: ChannelPost
        let channelId: String
        let channelNameBg: String
        var id: String { post.id }
    }

    static func attachment(_ postID: String) async throws -> Data {
        try await APIClient.shared.data(for: attachmentPath(postID))
    }

    /// The person's own act, from an open feed only: never from tests, CI or
    /// A11yShots.
    static func markRead(_ channelID: String) async throws {
        _ = try await APIClient.shared.postReturningData(readPath(channelID), body: EmptyBody(), idempotencyKey: nil)
    }

    /// The person's own act: never from tests, CI or A11yShots. Idempotent
    /// both ways.
    static func setMuted(_ channelID: String, _ muted: Bool) async throws {
        if muted {
            _ = try await APIClient.shared.postReturningData(mutePath(channelID), body: EmptyBody(), idempotencyKey: nil)
        } else {
            _ = try await APIClient.shared.deleteReturningData(mutePath(channelID))
        }
    }

    static func join(_ channelID: String) async throws {
        _ = try await APIClient.shared.postReturningData(joinPath(channelID), body: EmptyBody(), idempotencyKey: nil)
    }

    static func leave(_ channelID: String) async throws {
        _ = try await APIClient.shared.deleteReturningData(joinPath(channelID))
    }

    private struct EmptyBody: Encodable, Sendable {}

    // MARK: - One's own display name (agri-saas #2989)

    /// GET says whether channels show a name for this person; PUT sets it.
    /// Behind `social.channels` like the rest: 404 while it is off.
    static let profilePath = "/api/social/profile"

    static func profile() async throws -> PersonName {
        let data = try await APIClient.shared.data(for: profilePath)
        return try await APIClient.shared.decode(data, as: PersonName.self)
    }

    /// Setting a name PUBLISHES it: giving it is the consent, which is why
    /// the prompt says where it will be seen (`ChannelWords.nameHint`).
    static func setDisplayName(_ name: String) async throws {
        _ = try await APIClient.shared.putReturningData(profilePath, body: ["displayName": name])
    }
}

/// A channel in the directory.
struct Channel: Decodable, Identifiable, Equatable, Hashable, Sendable {
    let id: String
    /// `crop:wheat`, `oblast:…`, `input:…`: the PREFIX groups it (#2986 §2).
    let key: String
    let nameBg: String
    let memberCount: Int?
    let slowModeSeconds: Int?
    /// The caller's own membership.
    var joined: Bool
    /// Shown, so a ban is never a silent refusal.
    let banned: Bool
    /// Joined channels only, once the server writes a read cursor.
    let unreadCount: Int?
    /// Mention and reply pushes switched off (#601). Nil when not joined.
    let muted: Bool?
    /// It suits the farm the list was asked for (`directoryPath`). Offered,
    /// never joined for the person.
    var suggested = false
    /// Closed by a moderator: read by its members, written in by nobody. The
    /// directory leaves such a channel out (`ChannelDirectory.closed`).
    var closed = false

    /// Whether this person may write here, or say «Полезно», now.
    var mayWrite: Bool { joined && !banned && !closed }

    private enum CodingKeys: String, CodingKey {
        case id, key, nameBg, memberCount, slowModeSeconds, joined, banned, unreadCount, muted, suggested
    }
    init(id: String, key: String, nameBg: String, memberCount: Int?, slowModeSeconds: Int?, joined: Bool, banned: Bool,
         unreadCount: Int? = nil, muted: Bool? = nil) {
        self.id = id
        self.key = key
        self.nameBg = nameBg
        self.memberCount = memberCount
        self.slowModeSeconds = slowModeSeconds
        self.joined = joined
        self.banned = banned
        self.unreadCount = unreadCount
        self.muted = muted
    }
    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        key = try c.decode(String.self, forKey: .key)
        nameBg = try c.decode(String.self, forKey: .nameBg)
        memberCount = try? c.decodeIfPresent(Int.self, forKey: .memberCount)
        slowModeSeconds = try? c.decodeIfPresent(Int.self, forKey: .slowModeSeconds)
        joined = (try? c.decodeIfPresent(Bool.self, forKey: .joined)) ?? false
        banned = (try? c.decodeIfPresent(Bool.self, forKey: .banned)) ?? false
        unreadCount = try? c.decodeIfPresent(Int.self, forKey: .unreadCount)
        muted = try? c.decodeIfPresent(Bool.self, forKey: .muted)
        suggested = (try? c.decodeIfPresent(Bool.self, forKey: .suggested)) ?? false
    }
}

/// A post or a reply.
struct ChannelPost: Decodable, Identifiable, Equatable, Hashable, Sendable {
    let id: String
    let authorUserId: String
    let body: String
    /// `POST`, `QUESTION`, `CARD`.
    let kind: String
    let createdAt: Date
    /// Retracted, removed or hidden: one state, by design (a disclosure
    /// rule), and the body is empty. Never told apart.
    let deleted: Bool
    var resolvedAt: Date?
    let replyCount: Int
    /// Name and farm (owner: name + farm; agri-saas #2989). Either half can
    /// be missing: the name is the person's PUBLISHED display name, and the
    /// farm is the one the post was made as. Null on a removed post.
    let author: Author?

    struct Author: Decodable, Equatable, Hashable, Sendable {
        let displayName: String?
        let farmName: String?
        /// The handle of the farm the author posted AS, only where that farm
        /// has a published page (agri-saas #3043) — what makes «Пиши»
        /// possible from a post. A message to it reaches the farm's active
        /// OWNER, not necessarily this author.
        var farmHandle: String? = nil
    }

    /// A photo or a voice note (P9.6). The post's body may then be empty
    /// with `deleted: false` — the attachment IS the content; an empty body
    /// with `deleted: true` is a removed post.
    let attachment: Attachment?

    struct Attachment: Decodable, Equatable, Hashable, Sendable {
        let mime: String?
        let bytes: Int?
        let durationMs: Int?

        var isVoice: Bool { mime?.hasPrefix("audio/") == true || durationMs != nil }
    }

    /// How many members found it useful, and whether I did (agri-saas #3858).
    /// Nobody on a hidden post, and on a server that does not send it yet.
    var helpful = Helpful()

    struct Helpful: Decodable, Equatable, Hashable, Sendable {
        var count = 0
        var mine = false
    }

    /// A machine-written card (P9.4, #629): its kind and FACTS, the words
    /// being the reader's. Only NEWS is drawn so far; any other kind, or a
    /// payload this build cannot read, is nil here and the post shows its
    /// plain-text `body`, which the server writes for every card. Null on a
    /// hidden card, as the body is emptied.
    var card: Card? = nil

    struct Card: Equatable, Hashable, Sendable {
        let kind: String
        let news: News?
        var listing: Listing? = nil
        var scheme: Scheme? = nil
        var event: Event? = nil
        /// The offer behind a LISTING card has gone: withdrawn, expired,
        /// removed or frozen for deletion (agri-saas #3720). The server then
        /// nulls the facts and serves «Обявата вече не е налична» as the
        /// body, which is what the post shows. Read on its own as well, so a
        /// stale fact the server ever left in place is never drawn as an
        /// offer.
        var unavailable: Bool = false

        /// A LISTING card (agri-saas #3084): decimals as STRINGS, never a
        /// double; a price counts only with its currency.
        struct Listing: Decodable, Equatable, Hashable, Sendable {
            let listingId: String?
            let commodity: String
            let quantityTonnes: String
            let pricePerTonne: String?
            let priceCurrency: String?
        }

        /// A support SCHEME: the source's own title; days as day keys.
        struct Scheme: Decodable, Equatable, Hashable, Sendable {
            let title: String
            let authority: String?
            let closesOn: String?
            let url: String?
        }

        /// An EVENT: `startsAt` an instant, as a fair has a time of day.
        struct Event: Decodable, Equatable, Hashable, Sendable {
            let title: String
            let startsAt: Date?
            let place: String?
            let url: String?
        }

        /// Only a web address opens: anything else is not followed.
        static func webLink(_ url: String?) -> URL? {
            guard let url, let parsed = URL(string: url), ["http", "https"].contains(parsed.scheme?.lowercased()) else { return nil }
            return parsed
        }

        /// A NEWS card's facts: `{tag, title, url, source, publishedAt}`.
        struct News: Decodable, Equatable, Hashable, Sendable {
            let title: String
            let url: String?
            let source: String?
            let publishedAt: Date?

            var link: URL? { Card.webLink(url) }
        }
    }

    private struct CardWire: Decodable {
        let card: Card
        private enum CodingKeys: String, CodingKey { case kind, payload, unavailable }
        init(from decoder: any Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            let kind = try c.decode(String.self, forKey: .kind)
            func payload<T: Decodable>(_ type: T.Type, if wanted: String) -> T? {
                kind == wanted ? (try? c.decodeIfPresent(T.self, forKey: .payload)) ?? nil : nil
            }
            card = Card(kind: kind, news: payload(Card.News.self, if: "NEWS"),
                        listing: payload(Card.Listing.self, if: "LISTING"),
                        scheme: payload(Card.Scheme.self, if: "SCHEME"),
                        event: payload(Card.Event.self, if: "EVENT"),
                        unavailable: (try? c.decodeIfPresent(Bool.self, forKey: .unavailable)) ?? false)
        }
    }

    var isQuestion: Bool { kind == "QUESTION" }

    private enum CodingKeys: String, CodingKey {
        case id, authorUserId, body, kind, createdAt, deleted, resolvedAt, replyCount, author, attachment, card, helpful
    }
    init(id: String, authorUserId: String, body: String, kind: String, createdAt: Date, deleted: Bool,
         resolvedAt: Date?, replyCount: Int, author: Author? = nil, attachment: Attachment? = nil) {
        self.id = id
        self.authorUserId = authorUserId
        self.body = body
        self.kind = kind
        self.createdAt = createdAt
        self.deleted = deleted
        self.resolvedAt = resolvedAt
        self.replyCount = replyCount
        self.author = author
        self.attachment = attachment
    }
    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        authorUserId = try c.decode(String.self, forKey: .authorUserId)
        body = (try? c.decodeIfPresent(String.self, forKey: .body)) ?? ""
        kind = (try? c.decodeIfPresent(String.self, forKey: .kind)) ?? "POST"
        createdAt = try c.decode(Date.self, forKey: .createdAt)
        deleted = (try? c.decodeIfPresent(Bool.self, forKey: .deleted)) ?? false
        resolvedAt = try? c.decodeIfPresent(Date.self, forKey: .resolvedAt)
        replyCount = (try? c.decodeIfPresent(Int.self, forKey: .replyCount)) ?? 0
        author = try? c.decodeIfPresent(Author.self, forKey: .author)
        // A removed post serves no bytes, so it carries no attachment here.
        attachment = deleted ? nil : (try? c.decodeIfPresent(Attachment.self, forKey: .attachment)) ?? nil
        card = deleted ? nil : (try? c.decodeIfPresent(CardWire.self, forKey: .card))?.card
        helpful = deleted ? Helpful() : (try? c.decodeIfPresent(Helpful.self, forKey: .helpful)) ?? Helpful()
    }
}

/// What a composer sends as a post's media (P9.6).
struct ChannelMedia: Equatable, Sendable {
    enum Kind: Equatable, Sendable { case photo, voice(durationMs: Int) }
    let kind: Kind
    let data: Data

    var field: String { if case .voice = kind { "voice" } else { "photo" } }
    var durationMs: Int? { if case .voice(let ms) = kind { ms } else { nil } }
    var fileName: String { if case .voice = kind { "glas.m4a" } else { "snimka.jpg" } }
    var mimeType: String { if case .voice = kind { "audio/mp4" } else { "image/jpeg" } }

    /// The server's ceiling for a voice note (1.5 MB) — the real bound on
    /// «до 2:00», since it measures bytes, not seconds.
    static let maxVoiceBytes = 1_500_000
    static let maxVoiceMs = 120_000

    /// A LOCATION atom in an audio file: `©xyz` (Apple's) or `loci` (3GPP).
    /// The server refuses one (agri-saas #3044); this says so before upload.
    /// Encoder tags (`©too`) are not location and are left alone.
    ///
    /// Walks the BOX TREE rather than searching the bytes: four bytes that
    /// spell `loci` occur by chance inside a megabyte of audio often enough
    /// to refuse an honest recording, and a box header cannot.
    static func carriesLocation(_ data: Data) -> Bool {
        let bytes = [UInt8](data)
        let containers: Set<String> = ["moov", "trak", "mdia", "minf", "udta", "meta", "ilst"]
        func walk(_ start: Int, _ end: Int, depth: Int) -> Bool {
            var offset = start
            while depth < 8, offset + 8 <= end {
                var size = Int(bytes[offset]) << 24 | Int(bytes[offset + 1]) << 16
                    | Int(bytes[offset + 2]) << 8 | Int(bytes[offset + 3])
                let type = String(decoding: bytes[(offset + 4)..<(offset + 8)].map { $0 == 0xA9 ? 0x40 : $0 }, as: UTF8.self)
                var header = 8
                if size == 1, offset + 16 <= end {
                    size = Int(bytes[(offset + 8)..<(offset + 16)].reduce(UInt64(0)) { $0 << 8 | UInt64($1) })
                    header = 16
                } else if size == 0 {
                    size = end - offset
                }
                guard size >= header, offset + size <= end else { return false }
                if type == "@xyz" || type == "loci" { return true }
                if containers.contains(type) {
                    // `meta` is a full box: a version and flags first.
                    let inner = offset + header + (type == "meta" ? 4 : 0)
                    if walk(inner, offset + size, depth: depth + 1) { return true }
                }
                offset += size
            }
            return false
        }
        return walk(0, bytes.count, depth: 0)
    }
}

/// One's own name in the channels. `displayName` is null whenever a channel
/// would show none: never set, cleared, or not published. That is the
/// prompt's whole signal.
struct PersonName: Decodable, Equatable, Sendable {
    let displayName: String?
    let published: Bool

    private enum CodingKeys: String, CodingKey { case displayName, published }
    init(displayName: String?, published: Bool) {
        self.displayName = displayName
        self.published = published
    }
    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        displayName = ((try? c.decodeIfPresent(String.self, forKey: .displayName)) ?? nil)
            .flatMap { $0.trimmingCharacters(in: .whitespaces).isEmpty ? nil : $0 }
        published = (try? c.decodeIfPresent(Bool.self, forKey: .published)) ?? false
    }

    /// The composer asks for a name.
    var needsName: Bool { displayName == nil }
}

/// A page of posts (the feed, newest first) or replies (a thread, oldest
/// first): the two reads share the shape and differ in direction.
struct ChannelPage: Decodable, Equatable, Sendable {
    let posts: [ChannelPost]
    let hasMore: Bool
    /// A thread whose post a moderator removed, or that reports hid (agri-saas
    /// #3719): the server answers 200 with no replies and this set, rather
    /// than a 404, and refuses a reply under it. Absent everywhere else. A
    /// post its author retracted is not this: its thread still reads.
    var parentHidden = false

    private enum CodingKeys: String, CodingKey { case posts, replies, hasMore, parentHidden }
    init(posts: [ChannelPost], hasMore: Bool, parentHidden: Bool = false) {
        self.posts = posts
        self.hasMore = hasMore
        self.parentHidden = parentHidden
    }
    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let rows = (try? c.decode([ChannelLossy<ChannelPost>].self, forKey: .posts))
            ?? (try? c.decode([ChannelLossy<ChannelPost>].self, forKey: .replies)) ?? []
        posts = rows.compactMap(\.value)
        hasMore = (try? c.decodeIfPresent(Bool.self, forKey: .hasMore)) ?? false
        parentHidden = (try? c.decodeIfPresent(Bool.self, forKey: .parentHidden)) ?? false
    }
}

/// `GET /channels`: the directory, and apart from it the closed channels this
/// person is a member of. Those are in no list on screen: a link, a search
/// result or «За Вас» leads to one, and it still has a name to show.
struct ChannelDirectory: Decodable, Equatable, Sendable {
    let channels: [Channel]
    let closed: [Channel]

    func channel(_ id: String) -> Channel? {
        channels.first { $0.id == id } ?? closed.first { $0.id == id }
    }

    private struct Closed: Decodable, Sendable {
        let id: String
        let key: String
        let nameBg: String
        let banned: Bool?
    }
    private enum CodingKeys: String, CodingKey { case channels, closed }
    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        channels = ((try? c.decode([ChannelLossy<Channel>].self, forKey: .channels)) ?? []).compactMap(\.value)
        closed = ((try? c.decode([ChannelLossy<Closed>].self, forKey: .closed)) ?? []).compactMap(\.value).map {
            var channel = Channel(id: $0.id, key: $0.key, nameBg: $0.nameBg, memberCount: nil, slowModeSeconds: nil,
                                  joined: true, banned: $0.banned ?? false)
            channel.closed = true
            return channel
        }
    }
}

/// One bad row costs that row, never the list.
private struct ChannelLossy<T: Decodable & Sendable>: Decodable, Sendable {
    let value: T?
    init(from decoder: any Decoder) throws { value = try? T(from: decoder) }
}
