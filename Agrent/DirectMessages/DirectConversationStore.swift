import Foundation
import Observation

/// One personal conversation (#593): ChatKit's engine, plus the request —
/// accept or decline, and the one message a request may carry.
///
/// ── NOT FIRED ──
///
/// Built, wired, and never sent. Opening this screen marks the conversation
/// read, and answering a request is final, so neither happens against
/// production from development.
@Observable
@MainActor
final class DirectConversationStore {
    let conversationID: String
    let chat: ChatEngine<DirectChatTransport>
    @ObservationIgnored private let transport: DirectChatTransport
    /// The pictures on screen, in memory for as long as it is.
    @ObservationIgnored let photos: ChatPhotos

    /// Chosen and not sent yet. One per message, as on the server.
    var photo: ChatPhotoDraft?
    /// The library or the camera handed over something that is not a picture.
    var photoFailure: String?
    /// A chosen photo is being made ready. Send waits for it: the words typed
    /// meanwhile are its caption, and would go alone.
    var preparingPhoto = false

    /// Whether a text is written down and sent from the phone's own list
    /// (`WaitingMessages`), and so waits when there is no signal. Not for a message the
    /// assistant prepared: its card says «Изпратено» for what has gone, and
    /// one still waiting has not. There it stays in the field.
    @ObservationIgnored var keepsWithoutSignal = true

    /// The state as last answered — the newest page, or a decision the
    /// moment its 200 lands, before the refetch.
    private(set) var answered: DirectConversation.State?

    /// The app's messages without signal; this conversation's are `waiting`.
    @ObservationIgnored private let queue: WaitingMessages
    @ObservationIgnored private let generation: Int
    /// As the row or push that opened it said.
    @ObservationIgnored private let title: String?

    /// The server has said that personal messages are off for this person.
    @ObservationIgnored private let switchedOff: @MainActor () -> Bool

    init(conversationID: String, title: String? = nil, me: String? = CurrentUserStore.shared.user?.id,
         queue: WaitingMessages = .shared,
         switchedOff: @escaping @MainActor () -> Bool = { DirectMessagesAPI.isSwitchedOff }) {
        self.queue = queue
        let generation = queue.generation
        self.generation = generation
        self.title = title
        self.switchedOff = switchedOff
        self.conversationID = conversationID
        let transport = DirectChatTransport(conversationID: conversationID, me: me)
        self.transport = transport
        let photos = ChatPhotos { try await DirectMessagesAPI.photo($0) }
        self.photos = photos
        chat = ChatEngine(threadID: conversationID, transport: transport)
        chat.hooks = .init(
            newestPage: { [weak self] page in
                self?.answered = page.state
                // As in `keep`: a page may land after the person has gone.
                if queue.generation == generation { queue.opened(page) }
            },
            keep: { [weak self] in self?.keep($0, answering: $1, under: $2) ?? false },
            markedRead: { ExchangeUnreadStore.shared.markedRead(directID: conversationID) },
            unavailable: { [weak self] in
                ExchangeUnreadStore.shared.markedRead(directID: conversationID)
                photos.forget()
                if queue.generation == generation { queue.unavailable(conversationID) }
                self?.photo = nil
            }
        )
    }

    /// Not once the queue has been emptied under this screen: the person has
    /// signed out or was suspended.
    private func keep(_ text: String, answering replyTo: DirectMessage?, under key: MessageSendKey) -> Bool {
        guard keepsWithoutSignal, queue.generation == generation else { return false }
        queue.send(.init(conversationID: conversationID,
                         name: page?.counterparty?.label ?? title ?? queue.name(of: conversationID),
                         text: text, replyTo: replyTo, farmSlug: transport.farmSlug, key: key, writtenAt: Date()))
        return true
    }

    var page: DirectConversation? { chat.latestPage }
    var conversation: ChatConversation<DirectMessage>? { chat.conversation }
    var messages: [DirectMessage] { chat.messages }
    var loadFailure: String? { chat.loadFailure }
    var unavailable: Bool { chat.unavailable }
    var draft: String {
        get { chat.draft }
        set { chat.draft = newValue }
    }
    var sending: Bool { chat.sending }
    var sendFailure: String? { chat.sendFailure }
    var sendFeedback: WriteFeedback { chat.sendFeedback }
    var acting: Bool { chat.acting }
    var actionFailure: String? { chat.actionFailure }
    var loadingOlder: Bool { chat.loadingOlder }
    var olderFailure: String? { chat.olderFailure }

    /// Written here and not in the page yet: on its way, waiting, or handed
    /// back. First those that have gone since the page was read.
    var waiting: [WaitingMessages.Entry] { queue.sent(in: conversationID) + queue.entries(in: conversationID) }
    /// What the page has to be read again for: one more has gone.
    var sentCount: Int { queue.sent(in: conversationID).count }
    /// Why each of those handed back did not go.
    var handedBack: [String] {
        queue.entries(in: conversationID).compactMap { entry -> String? in
            guard case .failed(let why) = entry.state else { return nil }
            return why
        }
    }
    /// The last one written, once it waits after its first attempt and not at
    /// each later one.
    var nowWaiting: WaitingMessages.Entry? {
        guard let last = queue.entries(in: conversationID).last, last.state == .waiting, last.tries <= 1 else { return nil }
        return last
    }
    var waitingUnkept: Bool { queue.isUnkept }
    /// The message one of them answers, if its page is loaded.
    func answered(by entry: WaitingMessages.Entry) -> DirectMessage? {
        messages.first { $0.id == entry.replyToID }
    }

    /// Nothing of the conversation could be read, because there is no signal,
    /// and I may write here as far as the phone knows (#145). What I write
    /// waits. If that has changed meanwhile, the server says so when it
    /// goes, as it would to anyone.
    var writesUnread: Bool {
        conversation == nil && !unavailable && chat.loadUnanswered && keepsWithoutSignal && !switchedOff()
            && queue.mayWrite(in: conversationID)
    }
    func resend(_ entry: WaitingMessages.Entry) { queue.retry(entry.id) }
    func delete(_ entry: WaitingMessages.Entry) { queue.remove(entry.id) }

    func receipt(under message: DirectMessage) -> ReadReceipt? { page?.receipt(under: message) }

    var state: DirectConversation.State? { answered ?? page?.state }
    var awaitingMyAnswer: Bool { state == .request && page?.openedByMe == false }
    /// My request already holds its one message.
    var waitingForAnswer: Bool { state == .request && page?.openedByMe == true && messages.contains(where: \.mine) }

    /// Writing is open on an accepted conversation, and on my own request
    /// until it carries its one message. Never on a request I have not
    /// answered: accepting comes first.
    var mayCompose: Bool {
        switch state {
        case .accepted: true
        // One still on the phone is that one message too.
        case .request: page?.openedByMe == true && !waitingForAnswer && waiting.isEmpty
        case .declined: false
        case nil: writesUnread
        }
    }

    var canSend: Bool {
        if preparingPhoto { return false }
        // A photo needs no words, and has its own budget on the server.
        if photo != nil {
            if case .tooLong = MessageBody.validate(draft) { return false }
            // Not past the words sent just before it.
            return isAccepted && !sending && !waiting.contains { $0.state == .sending }
        }
        return mayCompose && ChatPolicy.canSend(
            draft: draft, sending: sending, paused: RateLimitPause.messages.isPaused, refused: false)
    }

    func run() async { await chat.run() }

    @discardableResult
    func refresh() async -> Error? { await chat.refresh() }

    func loadOlder() async { await chat.loadOlder() }

    func send() async {
        // Emptied under this screen: whoever wrote this is not here any more.
        guard queue.generation == generation else { return }
        guard let photo else { return await chat.send() }
        photoFailure = nil
        await chat.sendPhoto { caption in
            try await self.transport.sendPhoto(photo.jpeg, caption: caption)
            // Not one that became ready while this was on its way.
            if self.photo?.id == photo.id { self.photo = nil }
        }
    }

    /// Photos, reactions, edits and quotes need an accepted conversation
    /// (`DM_PHOTO_NEEDS_ACCEPTED`, `DM_REQUEST_NOT_ACCEPTED`): a request is
    /// one message of words.
    var isAccepted: Bool { state == .accepted }

    /// The message the next one answers.
    var replyTo: DirectMessage? { chat.replyTo }

    /// A photo and a quote replace each other, as on the web: the photo route
    /// takes no quote.
    func reply(to message: DirectMessage?) {
        guard !sending else { return }
        chat.reply(to: message)
        if message != nil { photo = nil }
    }

    /// My own words, still there. A photo sent without any has none to change.
    func mayEdit(_ message: DirectMessage) -> Bool {
        isAccepted && message.mine && !message.isTombstone && message.body != nil
    }

    /// Nil when the server took the new words, else what to say in the sheet.
    ///
    /// Not through `chat.act`, whose failure line is under the sheet. NOT
    /// FIRED against production: the other person sees it.
    func edit(_ message: DirectMessage, to text: String) async -> String? {
        do {
            try await DirectMessagesAPI.edit(message.id, text: text)
        } catch {
            // The same words again are the same edit, so this one IS safe.
            if ChatPolicy.outcomeUnknown(error) {
                return "Не е ясно дали промяната е запазена. Запазете я отново."
            }
            return ChatPolicy.failure("Промяната не е запазена.", error)
        }
        chat.update(message.id) { $0.edited(text) }
        Task { await chat.refresh() }
        return nil
    }

    /// Puts my `emoji` on this message, or takes it off if it is there.
    ///
    /// NOT FIRED against production: the other person sees it.
    ///
    /// A second tap waits for the first rather than being dropped, as `act`
    /// drops it: two emoji in a row is an ordinary thing to do. Whether it
    /// goes on or off is read after that wait, from the message as it is then.
    func react(to message: DirectMessage, with emoji: String) async {
        while chat.acting { try? await Task.sleep(for: .milliseconds(50)) }
        guard let now = messages.first(where: { $0.id == message.id }) else { return }
        let held = now.extras.reactions.first { ChatReaction.same($0.emoji, emoji) }
        let on = held?.mine != true
        let given = held?.emoji ?? emoji
        await chat.act(on ? "Реакцията не е добавена." : "Реакцията не е премахната.", rereads: false) {
            do {
                try await DirectMessagesAPI.react(message.id, emoji: given, on: on)
            } catch APIClient.APIError.http(let status, _, _, _, _) where !on && status == 404 {
                // Not there: taken off on another device, or the message is
                // gone. Either way it is off, and the page read next says which.
            }
            self.chat.update(message.id) {
                var changed = $0
                changed.extras = changed.extras.reacting(given, on: on)
                return changed
            }
        }
        await chat.refresh()
    }

    func attach(_ photo: ChatPhotoDraft) {
        photoFailure = nil
        chat.reply(to: nil)
        chat.nextIsAnotherMessage()
        self.photo = photo
    }

    /// Final on the server: a declined request keeps its row, so the same
    /// person cannot open it again.
    func respond(accept: Bool) async {
        await chat.act(accept ? "Разговорът не можа да бъде приет." : "Разговорът не можа да бъде отказан.") {
            self.answered = try await DirectMessagesAPI.respond(self.conversationID, accept: accept)
        }
        // What was read as a request does not count as seen: the server asks
        // for one more mark once it is accepted (agri-saas #3859).
        if accept, isAccepted { await chat.markReadAgain() }
    }
}

/// «Пиши» on a farm's page: open (or find) the conversation with that farm's
/// owner, then go to it. NOT FIRED — opening creates a request the other
/// side sees.
@Observable
@MainActor
final class DirectConversationOpener {
    private(set) var opening = false
    private(set) var failure: String?

    func open(handle: String) async -> String? {
        guard !opening else { return nil }
        opening = true
        failure = nil
        defer { opening = false }
        do {
            return try await DirectMessagesAPI.open(handle: handle).conversationId
        } catch {
            failure = ChatPolicy.failure("Разговорът не може да бъде отворен.", error)
            return nil
        }
    }
}
