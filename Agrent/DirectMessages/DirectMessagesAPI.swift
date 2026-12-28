import Foundation

/// Personal messages, person to person (agri-saas P8.2, #593).
///
/// Person-scoped, under `/api/social/` rather than a farm, and switched on by
/// the server's `social.direct-messages` flag. A farm HANDLE names who to
/// write to; the server resolves it to that farm's active owner, so the phone
/// never supplies a person.
///
/// Owner, 2026-11-13: the conversations sit in «Съобщения» beside Борса's,
/// newest first, one list; the first version was text, mark read, and accept
/// or decline a request. Photos, reactions, edits, quotes and link cards since
/// agri-saas #3859. Retract is still not
/// offered.
///
/// ── NOT FIRED ──
///
/// Opening a conversation, sending, answering a request and marking read are
/// all writes another person sees. Built, wired, and never sent from
/// development, CI or A11yShots: the owner makes the first real send.
enum DirectMessagesAPI {
    static let flag = "social.direct-messages"

    /// The server has ANSWERED, and the flag is off. On a launch with no
    /// signal every flag reads off because none is known; this one then keeps
    /// its last value (#145, owner, 2026-10-20), which is that there are kept
    /// names at all: they are written only while it is on.
    @MainActor static var isSwitchedOff: Bool {
        FeatureFlags.shared.isKnown && !FeatureFlags.shared.isOn(flag)
    }

    /// Whether to read the inbox. The flag, or its last value while none is
    /// known: when the signal comes back to an app that was opened without
    /// it, `/me` is not read again until the next return to the app.
    @MainActor static var isOnAsLastKnown: Bool {
        FeatureFlags.shared.isKnown ? FeatureFlags.shared.isOn(flag) : !WaitingMessages.shared.conversations.isEmpty
    }

    /// Only the personal rows. The server's inbox also merges Борса's
    /// threads, but the phone reads those from the farm's own inbox, which
    /// carries the listing a row needs. An unknown `source` is a 400 there,
    /// never a fallback, so this is spelled exactly.
    static let inboxPath = "/api/social/inbox?source=dm"
    static let openPath = "/api/social/conversations"

    static func conversationPath(_ id: String, before cursor: String? = nil) -> String {
        let base = "\(openPath)/\(URLEscape.segment(id))"
        guard let cursor else { return base }
        return "\(base)?before=\(URLEscape.queryValue(cursor))"
    }

    static func messagesPath(_ id: String) -> String { "\(openPath)/\(URLEscape.segment(id))/messages" }
    static func readPath(_ id: String) -> String { "\(openPath)/\(URLEscape.segment(id))/read" }
    static func respondPath(_ id: String) -> String { "\(openPath)/\(URLEscape.segment(id))/respond" }
    static func messagePath(_ messageID: String) -> String { "/api/social/messages/\(URLEscape.segment(messageID))" }
    /// Where a photo is sent, and where a message's photo is read.
    static func photosPath(_ id: String) -> String { "\(openPath)/\(URLEscape.segment(id))/photos" }
    static func reactionsPath(_ messageID: String) -> String { "\(messagePath(messageID))/reactions" }
    static func photoPath(_ messageID: String) -> String { "\(messagePath(messageID))/photo" }

    // MARK: Reads

    static func inbox() async throws -> [DirectInboxItem] {
        try await decodeInbox(APIClient.shared.data(for: inboxPath))
    }

    /// A row this build cannot read costs that row, never the inbox.
    static func decodeInbox(_ data: Data) async throws -> [DirectInboxItem] {
        try await APIClient.shared.decode(data, as: DirectInboxPage.self).items.compactMap(\.value)
    }

    static func decodeConversation(_ data: Data, me: String?) async throws -> DirectConversation {
        try await APIClient.shared.decode(data, as: DirectConversation.Wire.self).resolved(me: me)
    }

    // MARK: Writes — NOT FIRED against production

    /// The conversation with this farm's owner, created if there is none.
    /// Idempotent on the server, and limited to five an hour.
    ///
    /// `farmSlug` is the farm the person writes AS (agri-saas #3772): the
    /// server records it once per person per conversation and names them
    /// by it there. It checks the membership itself and refuses a farm the
    /// person is not in (`NOT_A_MEMBER_OF_THAT_FARM`).
    static func open(handle: String, farmSlug: String? = ActiveFarm.shared.farm?.slug) async throws -> DirectOpened {
        let data = try await APIClient.shared.postReturningData(
            openPath, body: openBody(handle: handle, farmSlug: farmSlug), idempotencyKey: nil)
        return try await APIClient.shared.decode(data, as: DirectOpened.self)
    }

    /// `{handle}`, plus `tenantSlug` when there is a farm to write as.
    static func openBody(handle: String, farmSlug: String?) -> [String: String] {
        var body = ["handle": handle]
        if let farmSlug, !farmSlug.isEmpty { body["tenantSlug"] = farmSlug }
        return body
    }

    /// The key travels in the BODY here, not a header: a repeat with it
    /// returns the first attempt's message with `deduplicated: true`.
    static func send(_ id: String, text: String, replyTo: String? = nil, key: MessageSendKey,
                     farmSlug: String?) async throws -> DirectSent {
        let data = try await APIClient.shared.postReturningData(
            messagesPath(id), body: SendDirectMessage(body: text, idempotencyKey: key.value, farmSlug: farmSlug,
                                                      replyTo: replyTo),
            idempotencyKey: nil)
        UsageEvents.note(.messageSent)
        return try await APIClient.shared.decode(data, as: DirectSent.self)
    }

    /// One photo, with its caption if it has one (agri-saas P8.6). The
    /// server takes it only in an accepted conversation, and takes NO KEY:
    /// a repeat is a second photo — see `ChatEngine.sendPhoto`.
    static func sendPhoto(_ id: String, jpeg: Data, caption: String?, farmSlug: String?) async throws {
        _ = try await APIClient.shared.postMultipart(
            photosPath(id), file: jpeg, fileName: ChatPhotoDraft.fileName, mimeType: ChatPhotoDraft.mimeType,
            fields: photoFields(caption: caption, farmSlug: farmSlug), fileField: "photo")
        UsageEvents.note(.messageSent)
    }

    /// The caption is the message's `body`; both are left out when there are
    /// none, as `SendDirectMessage` leaves the farm out.
    static func photoFields(caption: String?, farmSlug: String?) -> [String: String] {
        var fields: [String: String] = [:]
        if let caption, !caption.isEmpty { fields["body"] = caption }
        if let farmSlug, !farmSlug.isEmpty { fields["tenantSlug"] = farmSlug }
        return fields
    }

    /// My reaction, put on or taken off. Putting on one that is there is no
    /// error on the server; taking off one that is not is a 404, which means
    /// what was wanted — see `DirectConversationStore.react`.
    static func react(_ messageID: String, emoji: String, on: Bool) async throws {
        let body = ["emoji": emoji]
        if on {
            _ = try await APIClient.shared.postReturningData(reactionsPath(messageID), body: body, idempotencyKey: nil)
        } else {
            _ = try await APIClient.shared.deleteReturningData(reactionsPath(messageID), body: body)
        }
    }

    /// New words for a message of mine. The server refuses anyone else's, a
    /// removed one, and any in a conversation not accepted.
    static func edit(_ messageID: String, text: String) async throws {
        _ = try await APIClient.shared.patchReturningData(messagePath(messageID), body: ["body": text])
    }

    /// A message's photo. Straight from the network, never `ResponseCache`.
    static func photo(_ messageID: String) async throws -> Data {
        try await APIClient.shared.data(for: photoPath(messageID))
    }

    /// Forward only on the server, so a repeat or a slow clock is harmless.
    static func markRead(_ id: String, at instant: Date) async throws {
        _ = try await APIClient.shared.postReturningData(
            readPath(id), body: ["readAt": BgDate.isoInstant(instant)], idempotencyKey: nil)
    }

    static func respond(_ id: String, accept: Bool) async throws -> DirectConversation.State {
        let data = try await APIClient.shared.postReturningData(
            respondPath(id), body: ["decision": accept ? "ACCEPT" : "DECLINE"], idempotencyKey: nil)
        return try await APIClient.shared.decode(data, as: DirectResponded.self).state
    }
}

// MARK: - The inbox

struct DirectInboxPage: Decodable, Sendable {
    let items: [Lossy<DirectInboxItem>]
}

/// One personal conversation in the inbox.
struct DirectInboxItem: Decodable, Equatable, Sendable, Identifiable {
    let id: String
    let lastMessageAt: Date
    let unread: Bool
    /// True only on a request someone else opened and I have not answered.
    /// `false` on my own request (waiting is not owing), `null` elsewhere.
    let awaitingMyAnswer: Bool?
    /// The server's `title`: the newest message's text, cut short, before
    /// #3772 as after it (agri-saas `inbox.ts`). Never a name: a server
    /// without `counterparty` has no name to give.
    let title: String?
    /// The newest message was deleted. Absent from a server that does not say.
    let newestDeleted: Bool
    /// Who the conversation is with, by their published name and farm.
    /// Absent from a server before #3772.
    let counterparty: DmCounterparty?

    private enum CodingKeys: String, CodingKey {
        case source, id, lastMessageAt, unread, awaitingMyAnswer, title, newestDeleted, counterparty
    }

    init(id: String, lastMessageAt: Date, unread: Bool, awaitingMyAnswer: Bool?, title: String?,
         newestDeleted: Bool = false, counterparty: DmCounterparty? = nil) {
        self.id = id
        self.lastMessageAt = lastMessageAt
        self.unread = unread
        self.awaitingMyAnswer = awaitingMyAnswer
        self.title = title
        self.newestDeleted = newestDeleted
        self.counterparty = counterparty
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        // `?source=dm` asks for these only; anything else is not this row.
        guard try c.decode(String.self, forKey: .source) == "dm" else {
            throw DecodingError.dataCorruptedError(forKey: .source, in: c, debugDescription: "not a personal row")
        }
        id = try c.decode(String.self, forKey: .id)
        lastMessageAt = try c.decode(Date.self, forKey: .lastMessageAt)
        unread = try c.decodeIfPresent(Bool.self, forKey: .unread) ?? false
        awaitingMyAnswer = try c.decodeIfPresent(Bool.self, forKey: .awaitingMyAnswer)
        title = try c.decodeIfPresent(String.self, forKey: .title)
        newestDeleted = try c.decodeIfPresent(Bool.self, forKey: .newestDeleted) ?? false
        // A shape this build cannot read costs the name, never the row.
        counterparty = (try? c.decodeIfPresent(DmCounterparty.self, forKey: .counterparty)) ?? nil
    }

    /// What the row and the conversation's title say: the person, by their
    /// published name and farm. With no `counterparty` (a server before
    /// #3772, or after a rollback) there is no name, and the row says what
    /// it is rather than quote a message as if it were one.
    var name: String { counterparty?.label ?? DirectWords.untitled }

    /// The newest message's text, under the name, from either server. None is
    /// a photo sent without words, or a deleted message (`newestDeleted`).
    var preview: String {
        guard let text = title?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else {
            return newestDeleted ? ChatWords.deleted : ChatWords.photo
        }
        return text
    }
}

// MARK: - Who a message is from (agri-saas #3772)

/// A person as a direct message names them (owner ruling, 2026-12-22): their
/// PUBLISHED display name and the farm they write as in this conversation —
/// its public name where it has one — never their account name. Either may
/// be missing.
struct DmPersonIdentity: Decodable, Equatable, Sendable {
    let displayName: String?
    let farmName: String?

    init(displayName: String?, farmName: String?) {
        self.displayName = displayName
        self.farmName = farmName
    }

    /// «{name}, {farm}», whichever one there is, else «Потребител»: never an
    /// id, never empty (the contract's rule, and the web's `chat.personUnknown`).
    var label: String { DirectWords.person(displayName: displayName, farmName: farmName) }
}

/// The other person in a conversation: who they are, and their id.
///
/// `userId` is null on my own request before the other person has written
/// (agri-saas #3772): the name still shows. «Блокирай» never reads it — it
/// takes the id from a message they wrote (`counterpartUserID`).
struct DmCounterparty: Decodable, Equatable, Sendable {
    let userId: String?
    let identity: DmPersonIdentity

    init(userId: String?, identity: DmPersonIdentity) {
        self.userId = userId
        self.identity = identity
    }

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        userId = try c.decodeIfPresent(String.self, forKey: .userId)
        identity = try DmPersonIdentity(from: decoder)
    }

    private enum CodingKeys: String, CodingKey { case userId }

    var label: String { identity.label }
}

// MARK: - One conversation

/// One page of a personal conversation, with `mine` resolved against the
/// signed-in person, since the server names senders by id only.
struct DirectConversation: ChatPage, Equatable, Sendable {
    enum State: String, Decodable, Sendable {
        case request = "REQUEST"
        case accepted = "ACCEPTED"
        case declined = "DECLINED"
    }

    let id: String
    let state: State
    /// Whether I opened it — the side that waits rather than answers.
    let openedByMe: Bool
    let messages: [DirectMessage]
    let olderCursor: String?
    /// The OTHER person, for «Блокирай потребителя» (agrent-ios #755): the
    /// one who opened it when that was not me, else whoever wrote back. Nil
    /// until they have — a person can only be blocked once they have written,
    /// the web's rule too (agri-saas P5.3).
    var counterpartUserID: String? = nil
    /// The other person, named; nil from a server before agri-saas #3772.
    var counterparty: DmCounterparty? = nil
    /// See `ReadReceipt`: nil says nothing, and never why.
    var readReceipt: ReadReceipt? = nil

    struct Wire: Decodable, Sendable {
        let id: String
        let state: State
        let initiatedByUserId: String
        let olderCursor: String?
        let messages: [Lossy<Message>]
        let counterparty: DmCounterparty?
        let readReceipt: ReadReceipt?

        private enum CodingKeys: String, CodingKey {
            case id, state, initiatedByUserId, olderCursor, messages, counterparty, readReceipt
        }

        init(from decoder: any Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            id = try c.decode(String.self, forKey: .id)
            state = try c.decode(State.self, forKey: .state)
            initiatedByUserId = try c.decode(String.self, forKey: .initiatedByUserId)
            olderCursor = try c.decodeIfPresent(String.self, forKey: .olderCursor)
            messages = try c.decode([Lossy<Message>].self, forKey: .messages)
            // A shape this build cannot read costs the name, never the page.
            counterparty = (try? c.decodeIfPresent(DmCounterparty.self, forKey: .counterparty)) ?? nil
            readReceipt = (try? c.decodeIfPresent(ReadReceipt.self, forKey: .readReceipt)) ?? nil
        }

        struct Message: Decodable, Sendable {
            let id: String
            let senderUserId: String
            let body: String?
            let createdAt: Date
            let deletedAt: Date?
            /// Kept on a deleted message too. Absent before agri-saas #3772.
            let sender: DmPersonIdentity?
            /// Present when the message carries a photograph. Only its presence
            /// is read: the bytes come from `DirectMessagesAPI.photo`.
            let attachment: Attachment?

            struct Attachment: Decodable, Sendable {}

            let reactions: [Reaction]

            struct Reaction: Decodable, Sendable {
                let userId: String
                let emoji: String
            }

            let editedAt: Date?
            let replyTo: Reply?
            let linkCard: Link?

            struct Reply: Decodable, Sendable {
                let senderUserId: String
                let body: String?
                let deleted: Bool?
            }

            struct Link: Decodable, Sendable {
                let url: String
                let title: String?
                let description: String?
            }

            private enum CodingKeys: String, CodingKey {
                case id, senderUserId, body, createdAt, deletedAt, attachment, sender, reactions
                case editedAt, replyTo, linkCard
            }

            func extras(me: String?, counterparty: DmPersonIdentity?) -> ChatExtras {
                ChatExtras(
                    hasPhoto: attachment != nil, reactions: Wire.grouped(reactions, me: me), edited: editedAt != nil,
                    quote: replyTo.map { reply in
                        let mine = me != nil && reply.senderUserId == me
                        return ChatQuote(author: DirectMessage.author(mine: mine, identity: counterparty), mine: mine,
                                         body: reply.body, deleted: reply.deleted ?? false)
                    },
                    link: linkCard.flatMap { ChatLinkCard(url: $0.url, title: $0.title, description: $0.description) })
            }

            init(from decoder: any Decoder) throws {
                let c = try decoder.container(keyedBy: CodingKeys.self)
                id = try c.decode(String.self, forKey: .id)
                senderUserId = try c.decode(String.self, forKey: .senderUserId)
                body = try c.decodeIfPresent(String.self, forKey: .body)
                createdAt = try c.decode(Date.self, forKey: .createdAt)
                deletedAt = try c.decodeIfPresent(Date.self, forKey: .deletedAt)
                attachment = try c.decodeIfPresent(Attachment.self, forKey: .attachment)
                sender = (try? c.decodeIfPresent(DmPersonIdentity.self, forKey: .sender)) ?? nil
                // A shape this build cannot read costs that reaction, never the message.
                let given = try? c.decode([Lossy<Reaction>].self, forKey: .reactions)
                reactions = (given ?? []).compactMap(\.value)
                editedAt = try? c.decodeIfPresent(Date.self, forKey: .editedAt)
                replyTo = try? c.decodeIfPresent(Reply.self, forKey: .replyTo)
                linkCard = try? c.decodeIfPresent(Link.self, forKey: .linkCard)
            }
        }

        /// One entry an emoji, in the order they came.
        static func grouped(_ reactions: [Message.Reaction], me: String?) -> [ChatReaction] {
            reactions.reduce(into: []) { grouped, reaction in
                let mine = me != nil && reaction.userId == me
                if let index = grouped.firstIndex(where: { ChatReaction.same($0.emoji, reaction.emoji) }) {
                    grouped[index].count += 1
                    // Mine as I wrote it: that is what takes it off.
                    if mine { grouped[index] = ChatReaction(emoji: reaction.emoji, count: grouped[index].count, mine: true) }
                } else {
                    grouped.append(ChatReaction(emoji: reaction.emoji, count: 1, mine: mine))
                }
            }
        }

        func resolved(me: String?) -> DirectConversation {
            DirectConversation(
                id: id, state: state, openedByMe: me != nil && initiatedByUserId == me,
                messages: messages.compactMap(\.value).map {
                    DirectMessage(id: $0.id, mine: me != nil && $0.senderUserId == me,
                                  body: $0.deletedAt == nil ? DirectMessage.words($0.body) : nil,
                                  createdAt: $0.createdAt, deleted: $0.deletedAt != nil,
                                  sender: $0.sender,
                                  extras: $0.deletedAt == nil ? $0.extras(me: me, counterparty: counterparty?.identity) : ChatExtras())
                },
                olderCursor: olderCursor,
                counterpartUserID: counterpart(me: me),
                counterparty: counterparty,
                readReceipt: readReceipt)
        }

        func counterpart(me: String?) -> String? {
            // Not `counterparty.userId`, though the server now names the
            // other person before they write: blocking stays for someone who
            // HAS written, the web's rule (agri-saas P5.3).
            guard let me else { return nil }
            if initiatedByUserId != me { return initiatedByUserId }
            return messages.compactMap(\.value).first { $0.senderUserId != me }?.senderUserId
        }
    }

    /// «Видяно» under the one message it names, when that is mine and still
    /// there. One on an older page not loaded yet has it nowhere.
    func receipt(under message: DirectMessage) -> ReadReceipt? {
        guard message.mine, !message.deleted, let readReceipt, readReceipt.messageID == message.id else { return nil }
        return readReceipt
    }

    /// The request is mine to answer.
    var awaitingMyAnswer: Bool { state == .request && !openedByMe }

    /// My request holds its one message: the server refuses a second until
    /// the other side accepts.
    var waitingForAnswer: Bool { state == .request && openedByMe && messages.contains(where: \.mine) }
}

struct DirectMessage: ChatMessage {
    let id: String
    let mine: Bool
    let body: String?
    let createdAt: Date
    /// From the server's `deletedAt`, never from the emptiness of `body`.
    ///
    /// The server stores a photograph with no caption as `body: null`
    /// (agri-saas P8.6), and a retracted message as `deletedAt` set — the two
    /// are different facts. Reading "no body" as "removed" showed every
    /// photo-only message as removed and hid the sender's
    /// own retract control (#681).
    let deleted: Bool
    /// Who wrote it, as the server names them (agri-saas #3772); nil from an
    /// older server, and then the caption says «the other side» as before.
    let sender: DmPersonIdentity?
    /// The photo and what else it carries; none on a removed message.
    var extras: ChatExtras

    init(id: String, mine: Bool, body: String?, createdAt: Date, deleted: Bool = false,
         sender: DmPersonIdentity? = nil, extras: ChatExtras = ChatExtras()) {
        self.id = id
        self.mine = mine
        self.body = body
        self.createdAt = createdAt
        self.deleted = deleted
        self.sender = sender
        self.extras = extras
    }

    /// Two people, so the other side is never a colleague.
    var speaker: MessageSpeaker { MessageSpeaker(mine: mine, fromMyFarm: false) }
    /// The other person's name and farm. Mine stays «Вие»: the person holding
    /// the phone does not need their own name read back to them.
    var senderName: String? { mine ? nil : sender?.label }
    var isTombstone: Bool { deleted }
    var tombstoneText: String { ChatWords.deleted }

    func tombstoned() -> DirectMessage {
        DirectMessage(id: id, mine: mine, body: nil, createdAt: createdAt, deleted: true, sender: sender)
    }

    /// With the new words the server took for it.
    func edited(_ text: String) -> DirectMessage {
        var extras = self.extras
        extras.edited = true
        return DirectMessage(id: id, mine: mine, body: text, createdAt: createdAt, deleted: deleted,
                             sender: sender, extras: extras)
    }

    /// Whose words a quote says it holds: what the caption over their bubble
    /// says, by the same rules for a name (`ChatMessage.displayName`).
    static func author(mine: Bool, identity: DmPersonIdentity?) -> String {
        let someone = DirectMessage(id: "", mine: mine, body: nil, createdAt: .distantPast, sender: identity)
        return someone.speaker.caption(name: someone.displayName)
    }

    /// This message, for the composer that is answering it.
    var asQuote: ChatQuote {
        ChatQuote(author: DirectMessage.author(mine: mine, identity: sender), mine: mine, body: body, deleted: deleted)
    }

    /// A live message's words, or nil for a photo sent without any.
    static func words(_ body: String?) -> String? { body.flatMap { $0.isEmpty ? nil : $0 } }
}

// MARK: - Write bodies and answers

struct SendDirectMessage: Encodable, Equatable, Sendable {
    let body: String
    let idempotencyKey: String
    /// The farm the person writes as (agri-saas #3772). Left out when there
    /// is none, which an older server never sees and a newer one accepts.
    let tenantSlug: String?
    /// The message it answers.
    let replyToMessageId: String?
    /// An address in the words, for the server to fetch and make a card of.
    /// Worked out from the words alone, so a retry carries the same one.
    let linkUrl: String?

    init(body: String, idempotencyKey: String, farmSlug: String? = nil, replyTo: String? = nil) {
        self.body = body
        self.idempotencyKey = idempotencyKey
        self.tenantSlug = farmSlug.flatMap { $0.isEmpty ? nil : $0 }
        self.replyToMessageId = replyTo
        self.linkUrl = ChatLinkCard.address(in: body)
    }
}

struct DirectSent: Decodable, Sendable {
    let messageId: String
    let deduplicated: Bool?
}

struct DirectOpened: Decodable, Sendable {
    let conversationId: String
    let state: DirectConversation.State
}

struct DirectResponded: Decodable, Sendable {
    let state: DirectConversation.State
}

// MARK: - Words

enum DirectWords {
    /// The chip that tells a personal row from a listing's.
    static let kind = "Лично"
    static let awaiting = "Чака вашия отговор"

    /// A conversation with no one to name yet.
    static let untitled = "Лично съобщение"

    /// A conversation's title as it was handed over (the inbox row's `name`,
    /// or nil from a push), or `untitled`.
    static func name(_ title: String?) -> String {
        guard let title = title?.trimmingCharacters(in: .whitespacesAndNewlines), !title.isEmpty else {
            return untitled
        }
        return title
    }

    /// A person with neither a published name nor a farm (the web's
    /// `chat.personUnknown`).
    static let personUnknown = "Потребител"

    /// The web's `channels.authorNameAndFarm`, «{name}, {farm}», or the one
    /// there is, or `personUnknown`.
    static func person(displayName: String?, farmName: String?) -> String {
        let parts = [displayName, farmName].compactMap { part -> String? in
            guard let trimmed = part?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else { return nil }
            return trimmed
        }
        return parts.isEmpty ? personUnknown : parts.joined(separator: ", ")
    }

    static let requestNote = "Това стопанство ви пише за първи път. Приемете, за да си пишете. Ако откажете, то няма да може да ви пише повече."
    static let waitingNote = "Съобщението е изпратено. Можете да пишете още, след като другата страна приеме."
    static let declinedNote = "Разговорът е отказан. Не можете да си пишете в него."
    static let firstMessageNote = "Първото съобщение е заявка. Другата страна решава дали да приеме разговора."
}
