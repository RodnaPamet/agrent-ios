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

    /// The state as last answered — the newest page, or a decision the
    /// moment its 200 lands, before the refetch.
    private(set) var answered: DirectConversation.State?

    init(conversationID: String, me: String? = CurrentUserStore.shared.user?.id) {
        self.conversationID = conversationID
        let transport = DirectChatTransport(conversationID: conversationID, me: me)
        self.transport = transport
        let photos = ChatPhotos { try await DirectMessagesAPI.photo($0) }
        self.photos = photos
        chat = ChatEngine(threadID: conversationID, transport: transport)
        chat.hooks = .init(
            newestPage: { [weak self] page in self?.answered = page.state },
            markedRead: { ExchangeUnreadStore.shared.markedRead(directID: conversationID) },
            unavailable: { [weak self] in
                ExchangeUnreadStore.shared.markedRead(directID: conversationID)
                photos.forget()
                self?.photo = nil
            }
        )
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
        case .request: page?.openedByMe == true && !waitingForAnswer
        case .declined, nil: false
        }
    }

    /// A photo needs an accepted conversation (`DM_PHOTO_NEEDS_ACCEPTED`): a
    /// request is one message of words.
    var mayAttach: Bool { state == .accepted }

    var canSend: Bool {
        // A photo needs no words, and has its own budget on the server.
        if photo != nil {
            if case .tooLong = MessageBody.validate(draft) { return false }
            return mayAttach && !sending
        }
        return mayCompose && ChatPolicy.canSend(
            draft: draft, sending: sending, paused: RateLimitPause.messages.isPaused, refused: false)
    }

    func run() async { await chat.run() }

    @discardableResult
    func refresh() async -> Error? { await chat.refresh() }

    func loadOlder() async { await chat.loadOlder() }

    func send() async {
        guard let photo else { return await chat.send() }
        photoFailure = nil
        await chat.sendPhoto { caption in
            try await self.transport.sendPhoto(photo.jpeg, caption: caption)
            // Not one that became ready while this was on its way.
            if self.photo?.id == photo.id { self.photo = nil }
        }
    }

    /// Reactions need an accepted conversation too (`DM_REQUEST_NOT_ACCEPTED`).
    var mayReact: Bool { state == .accepted }

    /// Puts my `emoji` on this message, or takes it off if it is there.
    ///
    /// NOT FIRED against production: the other person sees it.
    func react(to message: DirectMessage, with emoji: String) async {
        let on = !message.extras.reactions.contains { $0.emoji == emoji && $0.mine }
        await chat.act(on ? "Реакцията не е добавена." : "Реакцията не е премахната.") {
            do {
                try await DirectMessagesAPI.react(message.id, emoji: emoji, on: on)
            } catch APIClient.APIError.http(let status, _, _, _, _) where !on && status == 404 {
                // Not there: taken off on another device, or the message is
                // gone. Either way it is off, and the page read next says which.
            }
            self.chat.update(message.id) {
                var changed = $0
                changed.extras = changed.extras.reacting(emoji, on: on)
                return changed
            }
        }
    }

    func attach(_ photo: ChatPhotoDraft) {
        photoFailure = nil
        self.photo = photo
    }

    /// Final on the server: a declined request keeps its row, so the same
    /// person cannot open it again.
    func respond(accept: Bool) async {
        await chat.act(accept ? "Разговорът не можа да бъде приет." : "Разговорът не можа да бъде отказан.") {
            self.answered = try await DirectMessagesAPI.respond(self.conversationID, accept: accept)
        }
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
