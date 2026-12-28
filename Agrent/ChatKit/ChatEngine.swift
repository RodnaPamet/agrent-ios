import Foundation
import Observation

/// One conversation's engine (agrent-ios#196, P4.7): its pages, its poll,
/// its composer's send, retract, and marking read — everything a chat
/// surface does that is not about its own product.
///
/// Lifted out of Борса's `ConversationStore`, which now wraps it with what
/// IS Борса's: the thread's header, close and block, the badge. A later
/// surface wraps it the same way with its own `ChatTransport`.
///
/// ── NOTHING HERE TOUCHES `ResponseCache` ──
///
/// Every read goes through the transport straight to the network and lives
/// in memory for as long as its screen does. Another person's words must not
/// outlive a lost phone, and the app's cache survives sign-out. Offline, a
/// conversation is an honest «Няма интернет връзка.», not yesterday's copy.
/// What the person themselves wrote and could not send is another matter, and
/// not the engine's: the surface that takes it (`Hooks.keep`) says where.
///
/// ── Every write is BUILT AND UNFIRED ──
///
/// Send, retract and mark-read are each seen by someone else. None has been
/// called against production from development, CI or A11yShots; under the UI
/// test seam each is answered 501, which is why a failed mark is swallowed.
@Observable
@MainActor
final class ChatEngine<Transport: ChatTransport> {
    typealias Message = Transport.Page.Message

    /// What the surface around the engine hears about. Set once, by its
    /// owner, after both exist — the owner's closures capture it, so they
    /// capture it weakly.
    struct Hooks {
        /// Every newest page, before it is merged: Борса reads its header.
        var newestPage: @MainActor (Transport.Page) -> Void = { _ in }
        /// A send's 201, before the refetch.
        var sent: @MainActor (Transport.Sent) -> Void = { _ in }
        /// A text about to be sent, with what it answers and its key. True when
        /// the surface takes it: it keeps the text, sends it itself, and says
        /// what became of it. Asked BEFORE the first attempt, because one that
        /// is only in this screen is lost with it, or with the app. By default
        /// none does, and the text stays in the field until its answer.
        var keep: @MainActor (String, Message?, MessageSendKey) -> Bool = { _, _, _ in false }
        /// A mark-read the server accepted.
        var markedRead: @MainActor () -> Void = {}
        /// The conversation turned out not to be available (`unavailable`).
        var unavailable: @MainActor () -> Void = {}
    }

    let threadID: String
    @ObservationIgnored private let transport: Transport
    @ObservationIgnored var hooks = Hooks()

    /// The newest page as last read — the surface's header, for one that has
    /// one. Messages are in `conversation`, merged across pages.
    private(set) var latestPage: Transport.Page?
    private(set) var conversation: ChatConversation<Message>?

    /// Only before anything has loaded. A failed POLL keeps the conversation
    /// on screen: one missed request must not blank what the farmer is
    /// reading, which is what the web does.
    private(set) var loadFailure: String?

    /// `loadFailure` is the network's and not an answer: the server has said
    /// nothing about this conversation.
    private(set) var loadUnanswered = false

    /// The server said this conversation is not available to this PERSON
    /// (`ChatTransport.isUnavailable`). Final for this screen — the messages
    /// already shown are cleared, polling stops, and the screen says so
    /// instead of offering a retry.
    ///
    /// Cleared rather than kept on screen: mid-conversation it means the
    /// person has left its audience, and the server has just said they may
    /// not read it.
    private(set) var unavailable = false

    var draft = "" {
        didSet {
            // Emptied: what is typed next is another message, though it may
            // be the same word.
            if case .empty = MessageBody.validate(draft) { nextIsAnotherMessage() }
        }
    }
    private(set) var sending = false
    private(set) var sendFailure: String?

    /// The message the next send answers. Goes out with it, and is cleared
    /// by it.
    private(set) var replyTo: Message?

    /// The outcome of the person's own send, for the screen to play. Only
    /// `send()` changes it: a poll, the refetch after a write, mark-read and
    /// the other writes never do. See `WriteFeedback`.
    private(set) var sendFeedback = WriteFeedback()

    /// Retract, and the surface's own writes through `act` — one at a time,
    /// behind one failure line.
    private(set) var acting = false
    private(set) var actionFailure: String?

    private(set) var loadingOlder = false
    private(set) var olderFailure: String?

    @ObservationIgnored private var sendKeys = MessageSendKeys()
    /// The key of a send whose answer was lost, until it is known.
    @ObservationIgnored private var unanswered: MessageSendKey?
    /// My messages a poll brought while a send was on its way: it may be one
    /// of them, if its answer is then lost.
    @ObservationIgnored private var cameWhileSending: [Message] = []
    /// Texts the server answered for and no page has shown yet. One that
    /// shows up is that send, not another whose answer was lost.
    @ObservationIgnored private var toAppear: [String] = []
    @ObservationIgnored private var readMarking = ReadMarking()

    /// On screen and the app active: a `run()` is going. A refetch that
    /// lands after the screen has gone marks nothing — nobody read it.
    ///
    /// A COUNT, not a flag. The screen's task restarts when the app goes
    /// inactive and back, and a cancelled loop can still be unwinding — its
    /// request finishing its cancellation — when the new one has started. A
    /// flag cleared by the old loop's `defer` would say "not visible" under
    /// a loop that is.
    @ObservationIgnored private var runningLoops = 0
    private var isVisible: Bool { runningLoops > 0 && !covered }

    /// Something of the screen's own is over the conversation: a photo, a
    /// page, a sheet, the camera. It is still polled, so it is current when
    /// it is seen again, but nothing under a sheet has been read — and the
    /// other person is told «Видяно» by a mark (agri-saas #3859).
    @ObservationIgnored var covered = false
    /// Something arrived from someone else while nobody could see it: under
    /// a sheet, or from a read that landed as the app went away.
    @ObservationIgnored private var missed = false

    /// The conversation is on screen again: one mark for what came under it,
    /// or the first one if it was never made. `covered` is the screen's to
    /// clear, at once: this may run after its next sheet is already up.
    func uncovered() async {
        guard conversation != nil, readMarking.shouldMark(fromSomeoneElse: missed, visible: isVisible) else { return }
        missed = false
        await markRead()
    }

    init(threadID: String, transport: Transport) {
        self.threadID = threadID
        self.transport = transport
    }

    var messages: [Message] { conversation?.messages ?? [] }

    // MARK: Reading

    /// Load, then poll every `conversationInterval`, until cancelled.
    func run() async {
        runningLoops += 1
        defer { runningLoops -= 1 }
        while !Task.isCancelled, !unavailable {
            let error = await refresh()
            // Nothing to poll for: an unavailable conversation is not one a
            // retry changes.
            if unavailable { return }
            let wait = ChatPolicy.nextPoll(after: error, interval: ChatPolicy.conversationInterval)
            do { try await Task.sleep(for: wait) } catch { return }
        }
    }

    /// The newest page, merged into what is loaded — the first load, a poll,
    /// or the refetch after a write. Returns the failure for the poller.
    @discardableResult
    func refresh() async -> Error? {
        let page: Transport.Page
        do {
            page = try await transport.newest()
        } catch {
            if Task.isCancelled { return nil }
            if transport.isUnavailable(error) {
                becomeUnavailable()
            } else if conversation == nil {
                loadFailure = UserMessage.text(for: error)
                loadUnanswered = error is URLError
            }
            return error
        }

        latestPage = page
        hooks.newestPage(page)
        loadFailure = nil
        loadUnanswered = false

        let shouldMark: Bool
        if var current = conversation {
            let arrival = current.mergeNewest(page)
            conversation = current
            let mine = arrival.new.filter { $0.mine && !isExpected($0) }
            if sending { cameWhileSending += mine } else { settle(mine) }
            if !isVisible, arrival.fromSomeoneElse { missed = true }
            shouldMark = readMarking.shouldMark(fromSomeoneElse: arrival.fromSomeoneElse || missed, visible: isVisible)
            if shouldMark { missed = false }
        } else {
            conversation = ChatConversation(page)
            shouldMark = readMarking.shouldMarkAfterFirstLoad(visible: isVisible)
        }
        if shouldMark { await markRead() }
        return nil
    }

    /// See `unavailable`.
    private func becomeUnavailable() {
        unavailable = true
        conversation = nil
        latestPage = nil
        loadFailure = nil
        sendFailure = nil
        actionFailure = nil
        olderFailure = nil
        replyTo = nil
        hooks.unavailable()
    }

    /// A WRITE answered "not available". The newest page is the authority on
    /// whether the conversation is still there, so it is asked; true when it
    /// is not, and the screen has already changed to say so.
    private func confirmedUnavailable(after error: Error) async -> Bool {
        guard transport.isUnavailable(error) else { return false }
        await refresh()
        return unavailable
    }

    /// A mark the surface owes for what is already read: once a request is
    /// accepted (agri-saas #3859). Later, when the messages are not in sight.
    func markReadAgain() async {
        guard isVisible else { missed = true; return }
        await markRead()
    }

    /// Mark read, and the interim race rule after it.
    ///
    /// FAILURES ARE SWALLOWED. The seam answers 501, and a mark that did not
    /// land is nothing a farmer can act on; the next message from someone
    /// else marks again. A success is told to the surface at once — Борса
    /// lowers its badge.
    ///
    /// The refetch the rule asks for can itself bring a message from someone
    /// else and so mark again — bounded, because each round needs a message
    /// that was not there before.
    private func markRead() async {
        let readAt: Date
        do {
            readAt = try await transport.markRead(newestShown: conversation?.newest?.createdAt)
        } catch {
            return
        }
        hooks.markedRead()
        if ReadMarking.needsRefetch(readAt: readAt, newestShown: conversation?.newest?.createdAt) {
            await refresh()
        }
    }

    /// «Зареди по-стари съобщения». Not retried, not cached; a failure sits
    /// beside the messages already shown, never in place of them.
    func loadOlder() async {
        guard let cursor = conversation?.olderCursor, conversation?.canLoadOlder == true,
              !loadingOlder
        else { return }
        loadingOlder = true
        olderFailure = nil
        defer { loadingOlder = false }
        do {
            let page = try await transport.older(before: cursor)
            conversation?.mergeOlder(page)
        } catch {
            if Task.isCancelled { return }
            if transport.isUnavailable(error) {
                becomeUnavailable()
                return
            }
            olderFailure = ChatPolicy.failure("По-старите съобщения не могат да бъдат заредени.", error)
        }
    }

    // MARK: Writing — every one NOT FIRED against production

    /// Send the draft.
    ///
    /// The key comes from `MessageSendKeys`: the same one for every retry of
    /// the same text, a new one when the text changes, dropped on any 201 —
    /// a replay included. The draft stays until the 201; there is no
    /// optimistic bubble, because the server sanitises and the 201 carries no
    /// body, so the message appears when the refetch brings the stored text.
    ///
    /// A 429 goes to `RateLimitPause.messages` — the FARM's budget, shared by
    /// every colleague and thread — and the composer says when from the pause
    /// itself. Nothing sends automatically when it reopens: a message is a
    /// person's act, not the app's. It is different only where the surface
    /// takes the text (`Hooks.keep`): the person has sent it, and sees that
    /// it waits.
    ///
    /// The key lives as long as this screen. A send whose response was lost,
    /// followed by leaving the conversation and coming back, mints a new key
    /// on the next tap — the one case this cannot replay. A surface that takes
    /// the text keeps its key too, and can.
    func send() async {
        guard case .sendable(let text) = MessageBody.validate(draft), !sending,
              !RateLimitPause.messages.isPaused
        else { return }
        let key = sendKeys.key(threadID: threadID, text: text)
        if kept(text, under: key) { return }
        sending = true
        sendFailure = nil
        cameWhileSending = []
        defer { sending = false }
        do {
            let sent = try await transport.send(text: text, replyTo: replyTo?.id, idempotencyKey: key)
            sendKeys.delivered()
            replyTo = nil
            draft = ChatPolicy.draftAfterDelivery(draft, sent: text)
            hooks.sent(sent)
            sendFeedback.saved()
            if !cameWhileSending.contains(where: { $0.body == text }) { toAppear.append(text) }
            await refresh()
        } catch {
            if ChatPolicy.mayHaveArrived(error) {
                unanswered = key
                // A poll had it before the wait ran out: it went.
                if settle(cameWhileSending) { return sendFeedback.saved() }
            }
            // A 429 is a refusal too: the message did not go, and the
            // composer now says when it can.
            sendFeedback.refused()
            if RateLimitPause.messages.absorb(error) { return }
            if await confirmedUnavailable(after: error) { return }
            sendFailure = ChatPolicy.sendFailure(for: error)
            // The field was emptied meanwhile, and the key with it.
            if sendKeys.text(for: key) == nil { nextIsAnotherMessage() }
        }
    }

    /// The surface has taken the text, key and all (`Hooks.keep`), so the
    /// field is free. Felt as a success, as a «Готово» kept on the phone is:
    /// what the person did is done, and the message says where it is.
    private func kept(_ text: String, under key: MessageSendKey) -> Bool {
        guard hooks.keep(text, replyTo, key) else { return false }
        sendKeys.delivered()
        replyTo = nil
        sendFailure = nil
        draft = ChatPolicy.draftAfterDelivery(draft, sent: text)
        sendFeedback.saved()
        return true
    }

    /// The message whose answer was lost is in the conversation after all, so
    /// it is finished as its 201 would have: the field too, because its text
    /// left there would go out again, now under a new key.
    ///
    /// Only by a message that has just arrived: the same word said last week
    /// proves nothing. One whose text the server changed is not recognised, and keeps
    /// its key, which is the safe side.
    @discardableResult
    private func settle(_ new: [Message]) -> Bool {
        guard let lost = unanswered, let text = sendKeys.text(for: lost),
              new.contains(where: { $0.body == text }) else { return false }
        unanswered = nil
        sendKeys.delivered()
        replyTo = nil
        sendFailure = nil
        draft = ChatPolicy.draftAfterDelivery(draft, sent: text)
        return true
    }

    /// A send already answered for, showing up now.
    private func isExpected(_ message: Message) -> Bool {
        guard let index = toAppear.firstIndex(where: { $0 == message.body }) else { return false }
        toAppear.remove(at: index)
        return true
    }

    /// Answer this message with the next send, or none. Not while one is on
    /// its way: what it answers has already gone with it.
    func reply(to message: Message?) {
        guard !sending, message?.id != replyTo?.id else { return }
        replyTo = message
        nextIsAnotherMessage()
    }

    /// What goes next is not the message whose answer was lost, by its quote
    /// or its photo, or because the field was emptied. So it gets a key of its
    /// own — under the old one the server would answer it as a repeat and
    /// store nothing — and the line under the field may no longer say that
    /// sending again is safe: that held for the same message only.
    func nextIsAnotherMessage() {
        sendKeys.changed()
        if sendFailure == ChatPolicy.sendUnknown { sendFailure = ChatPolicy.earlierUnknown }
    }

    /// Send a photo, with what is in the field as its caption.
    ///
    /// The write is the surface's, as only one server takes photos; what is
    /// here is everything a send shares: one at a time, the haptic, the field
    /// emptied, the refetch. `write` gets the caption, or nil for none.
    ///
    /// NO KEY, because the photo route takes none: a photo whose answer was
    /// lost may be there already, and sending it again would show it twice.
    /// So the conversation is read again and the line asks the person to look
    /// first (`ChatPolicy.photoFailure`).
    ///
    /// Not held by `RateLimitPause.messages`, and its 429 does not close it:
    /// photos have a budget of their own on the server.
    func sendPhoto(_ write: (String?) async throws -> Void) async {
        guard !sending else { return }
        let caption: String
        switch MessageBody.validate(draft) {
        case .empty: caption = ""
        case .sendable(let text): caption = text
        case .tooLong: return
        }
        nextIsAnotherMessage()
        sending = true
        sendFailure = nil
        defer { sending = false }
        do {
            try await write(caption.isEmpty ? nil : caption)
            draft = ChatPolicy.draftAfterDelivery(draft, sent: caption)
            sendFeedback.saved()
            await refresh()
        } catch {
            sendFeedback.refused()
            if await confirmedUnavailable(after: error) { return }
            if ChatPolicy.mayHaveArrived(error) { await refresh() }
            if unavailable { return }
            sendFailure = ChatPolicy.photoFailure(for: error)
        }
    }

    /// Irreversible from here; confirmed on screen first. The web shows its
    /// SEND failure when a retract fails; this says what failed.
    func retract(_ message: Message) async {
        guard message.mayRetract else { return }
        await act("Съобщението не може да бъде премахнато.") {
            try await self.transport.retract(messageID: message.id)
            self.conversation?.tombstone(message.id)
        }
    }

    /// A change the server has accepted, shown where the message sits. For a
    /// surface's own writes, inside `act`.
    func update(_ messageID: String, _ change: (Message) -> Message) {
        conversation?.update(messageID, change)
    }

    /// A write that is not a send — a retract, or one of the surface's own
    /// (Борса's close and block) — one at a time, its failure said as what
    /// failed and why, and the newest page read after it.
    ///
    /// `rereads` false leaves the reading to the caller, for a write the
    /// person may follow with another at once.
    func act(_ what: String, rereads: Bool = true, _ write: () async throws -> Void) async {
        guard !acting else { return }
        acting = true
        actionFailure = nil
        defer { acting = false }
        do {
            try await write()
        } catch {
            if await confirmedUnavailable(after: error) { return }
            actionFailure = ChatPolicy.failure(what, error)
            return
        }
        if rereads { await refresh() }
    }
}
