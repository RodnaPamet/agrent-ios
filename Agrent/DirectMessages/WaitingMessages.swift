import Foundation
import Network
import Observation

/// Personal messages on their way: every one the person sends, until the
/// server has it. With no signal it is «Чака сигнал» (agri-saas #3859) and
/// goes by itself once there is one.
///
/// ── Kept on the phone, and only these (#145, owner, 2026-12-28) ──
///
/// A message still waiting outlives the app, encrypted (`MessageVault`), and
/// so do the names of the person's conversations: without them there is
/// nothing to open on a launch with no signal. Nothing the other person
/// wrote is kept. Every change is written down as it happens, an attempt
/// BEFORE it is made: iOS may end the app at any moment, and a message whose
/// answer was never heard must not come back as one that never left.
///
/// ── One for the app, not one a screen ──
///
/// A farmer writes, sees «Чака сигнал» and leaves the conversation. Held by
/// the screen, the message would vanish with it. So it is held here, and
/// `SessionReset` empties it: it is the departing person's to send, never
/// the next one's.
///
/// ── What never left, and what may have ──
///
/// `ChatEngine.send` hands over every text BEFORE its first attempt. In a
/// field with one bar that attempt can take a minute, and the person locks
/// the phone or leaves the conversation meanwhile: held by the screen, the
/// words would go with it, or be written again under another key and arrive
/// twice.
///
/// One whose request never left the phone (`WriteOutcome.neverSent`) says
/// «Чака сигнал». One whose answer never came says that it is being checked,
/// never that. A message keeps the key it was first tried
/// under for as long as it waits, restarts included, so an attempt from here
/// whose answer is lost can be made again without a second copy: the server
/// looks the key up before it checks the conversation, and answers with the message it has
/// (agri-saas `sendDirectMessage`, unique on sender and key, never expired).
///
/// NOT FIRED against production, like every send.
@Observable
@MainActor
final class WaitingMessages {
    static let shared = WaitingMessages(vault: WaitingMessages.appVault)

    struct Entry: Identifiable, Equatable, Sendable {
        enum State: Equatable, Sendable {
            case waiting
            case sending
            /// Refused, or tried `maxUnknown` times with no clear answer: it
            /// waits for the person now, and this says why.
            case failed(String)
            /// Gone, and shown until its conversation is read again. Never in
            /// `entries`, nor on the disk (`gone`).
            case sent
        }

        let conversationID: String
        /// Who it is to, as the screen it was written on said.
        let name: String?
        let text: String
        let replyToID: String?
        /// The message it answers, while the app that saw it is open. Those
        /// may be the other person's words, so they are never kept.
        let replyTo: DirectMessage?
        /// The farm it was written under, as `DirectChatTransport` keeps it.
        let farmSlug: String?
        let key: MessageSendKey
        let writtenAt: Date
        var state = State.waiting
        /// Attempts since it was written, or since the last «Изпрати отново».
        var tries = 0
        /// Those of them that may have reached the server.
        var unknown = 0
        /// Any attempt ever may have. Then «Чака сигнал» would be untrue, and
        /// «Изтрий» would look like taking back what the other person may
        /// already be reading.
        var mayHaveArrived = false

        init(conversationID: String, name: String? = nil, text: String, replyTo: DirectMessage?,
             farmSlug: String?, key: MessageSendKey, writtenAt: Date) {
            self.conversationID = conversationID
            self.name = name
            self.text = text
            self.replyTo = replyTo
            replyToID = replyTo?.id
            self.farmSlug = farmSlug
            self.key = key
            self.writtenAt = writtenAt
        }

        /// Under it in its conversation, and as it is taken in.
        var status: String {
            switch state {
            case .waiting: waitingFor
            case .sending: "Изпраща се…"
            case .failed(let why): why
            case .sent: "Изпратено"
            }
        }

        var id: String { key.value }

        /// What it waits for, in words.
        var waitingFor: String { mayHaveArrived ? "Проверява се дали е изпратено…" : ChatWords.waiting }

        /// As a message, for the bubble that shows it. `answering` is the
        /// message it answers as the conversation has it, for one read back.
        func message(answering: DirectMessage?) -> DirectMessage {
            DirectMessage(id: id, mine: true, body: text, createdAt: writtenAt,
                          extras: ChatExtras(quote: (replyTo ?? answering)?.asQuote))
        }
    }

    /// In the order they were written.
    private(set) var entries: [Entry] = []

    /// Those that have gone since their conversation was last read, so that a
    /// message does not vanish between the server's answer and the page.
    private var gone: [Entry] = []
    /// The server's ids for them. One page without its message may have been
    /// on its way already when the message was stored; a second was not.
    @ObservationIgnored private var expected: [String: String] = [:]

    /// Kept by another version of the app, and not understood by this one:
    /// carried along as they are, never sent, until the person signs out.
    @ObservationIgnored private var unread: [JSONValue] = []

    /// The person's conversations, as the server last listed them, without
    /// the requests still theirs to answer.
    private(set) var conversations: [KeptMessages.Conversation] = []

    /// My own requests with nobody's answer yet, by id, as their opened page
    /// said. The list does not tell one from an accepted conversation, and it
    /// has already carried its one message: another would only be refused.
    /// One never opened on this phone is not known here, and the server's
    /// refusal then says it. With the time of that message: anything newer in
    /// the list means that it was accepted (`remember`).
    private(set) var requests: [String: Date] = [:]

    /// How many times this was emptied. A send that fails after that is the
    /// departed person's, and is not taken in (`DirectConversationStore`).
    @ObservationIgnored private(set) var generation = 0

    /// Before the person signs out: anything here, or on the disk for a
    /// screen reached before `resume` ever ran.
    var hasUnsent: Bool {
        if !entries.isEmpty || !unread.isEmpty { return true }
        guard owner == nil, let vault, let person = currentOwner() else { return false }
        switch vault.read(for: person) {
        case .kept(let kept): return !kept.messages.isEmpty || !kept.unread.isEmpty
        case .unreadable: return true
        case .nothing, .locked: return false
        }
    }

    /// `entries` could not be written down, so closing the app loses them,
    /// which their line then says.
    private(set) var isUnkept = false

    /// Attempts that may have landed before the person is asked. No limit on
    /// those that never left: a field may have no signal all day.
    nonisolated static let maxUnknown = 5

    /// The one answer for blocked, declined and gone (`ConversationAvailability`).
    /// It must not say more than the open conversation does.
    nonisolated static let unavailableNote = "Съобщението не е изпратено. \(ConversationAvailability.title)."

    /// Returns the id the server gave it.
    typealias Send = @Sendable (Entry) async throws -> String?
    /// Returns once another attempt is worth making; `tries` have failed.
    typealias Signal = @Sendable (_ tries: Int) async -> Void

    @ObservationIgnored private let deliver: Send
    @ObservationIgnored private let signal: Signal
    @ObservationIgnored private(set) var sending: Task<Void, Never>?
    /// The first attempts on their way now, by message.
    @ObservationIgnored private(set) var firsts: [String: Task<Void, Never>] = [:]
    /// Nil keeps nothing: tests of the queue alone, and the UI-test seam,
    /// whose simulator's Keychain is not its to write.
    @ObservationIgnored private let vault: MessageVault?
    @ObservationIgnored private let currentOwner: () -> String?
    /// Whose file has been read. Until then nothing is written over it.
    @ObservationIgnored private var owner: String?

    init(send: @escaping Send = WaitingMessages.post, signal: @escaping Signal = WaitingMessages.untilSignal,
         vault: MessageVault? = nil, currentOwner: @escaping () -> String? = { SessionIdentity.shared.userID }) {
        deliver = send
        self.signal = signal
        self.vault = vault
        self.currentOwner = currentOwner
    }

    private static var appVault: MessageVault? {
        #if DEBUG
        if UITestSeam.isActive { return nil }
        #endif
        return MessageVault()
    }

    /// Read back what this person left waiting, and carry on. At launch, once
    /// `/me` has said who they are, on every return to the app, and before a
    /// notification's answer is added (`NotificationReply`): any of them may
    /// be the first at which the person is known and the phone has been
    /// unlocked. Reads the file once.
    func resume() {
        guard let vault, let person = currentOwner() else { return }
        if let owner, owner != person {
            // The server says this session is somebody else's. Not a
            // sign-out, but no less another person.
            reset()
        }
        if owner == nil {
            let kept: KeptMessages
            switch vault.read(for: person) {
            case .locked, .unreadable: return
            case .nothing: kept = KeptMessages()
            case .kept(let found): kept = found
            }
            owner = person
            // Before any written meanwhile, which are the newer ones.
            let read = kept.messages.compactMap(Entry.init(kept:))
            entries = read.filter { old in !entries.contains { $0.id == old.id } } + entries
            if conversations.isEmpty { conversations = kept.conversations }
            requests.merge(kept.requests) { now, _ in now }
            unread = kept.unread
            save()
        }
        start()
    }

    private func save() {
        guard let vault else { return }
        guard let owner, owner == currentOwner() else {
            isUnkept = true
            return
        }
        isUnkept = !vault.write(KeptMessages(conversations: conversations, requests: requests,
                                             messages: entries.map(\.kept), unread: unread), for: owner)
    }

    // MARK: - The names

    /// The server's own list, just read. One that is gone from it, a block
    /// included, is gone from here as it is online.
    func remember(_ rows: [DirectInboxItem]) {
        let writable = rows.filter { $0.awaitingMyAnswer != true }.map {
            KeptMessages.Conversation(id: $0.id, name: $0.name)
        }
        // The server takes no second message before a request is accepted.
        let accepted = rows.filter { row in requests[row.id].map { row.lastMessageAt > $0 } ?? false }
        guard writable != conversations || !accepted.isEmpty else { return }
        conversations = writable
        for row in accepted { requests[row.id] = nil }
        save()
    }

    /// The server has switched personal messages off for this person.
    func forgetNames() {
        guard !conversations.isEmpty || !requests.isEmpty else { return }
        conversations = []
        requests = [:]
        save()
    }

    /// What a page just read says of its conversation (`requests`). It has what
    /// had gone, or the one read right after it does.
    func opened(_ page: DirectConversation) {
        // Guarded: every poll comes here, and a change redraws who reads it.
        let here = Set(gone.filter { entry in
            guard entry.conversationID == page.id else { return false }
            guard let id = expected.removeValue(forKey: entry.id) else { return true }
            return page.messages.contains { $0.id == id }
        }.map(\.id))
        if !here.isEmpty { gone.removeAll { here.contains($0.id) } }
        let mine = page.waitingForAnswer ? page.messages.last(where: \.mine)?.createdAt : nil
        guard requests[page.id] != mine else { return }
        requests[page.id] = mine
        save()
    }

    /// Whether to offer writing with nothing of the conversation to show.
    func mayWrite(in conversationID: String) -> Bool {
        conversations.contains { $0.id == conversationID } && requests[conversationID] == nil
    }

    func name(of conversationID: String) -> String? {
        conversations.first { $0.id == conversationID }?.name
            ?? entries.last { $0.conversationID == conversationID }?.name
    }

    /// What «Съобщения» lists when it cannot be read: where I may write, and
    /// wherever something of mine still is.
    func listedUnread(switchedOff: Bool) -> [KeptMessages.Conversation] {
        let writable = switchedOff ? [] : conversations.filter { requests[$0.id] == nil }
        return unlisted(besides: writable.map(\.id)) + writable
    }

    /// Under a conversation's name in «Съобщения», when something of mine is
    /// still here. One handed back is said first: it waits for the person.
    func note(for conversationID: String) -> Note? {
        let mine = entries(in: conversationID)
        let failed = mine.filter { if case .failed = $0.state { true } else { false } }
        if !failed.isEmpty {
            // Not «неизпратено» of one the other person may be reading.
            return Note(text: failed.allSatisfy(\.mayHaveArrived)
                ? "Не е ясно дали съобщение е изпратено" : "Има неизпратено съобщение", failed: true)
        }
        guard let first = mine.first else { return nil }
        return Note(text: first.status, failed: false)
    }

    struct Note: Equatable {
        let text: String
        let failed: Bool
    }

    /// Conversations with something of mine here that `listed` has not. They
    /// are shown all the same: a message kept where nobody can see it could
    /// be neither discarded nor missed.
    func unlisted(besides listed: [String]) -> [KeptMessages.Conversation] {
        var seen = Set(listed)
        return entries.compactMap { entry in
            guard seen.insert(entry.conversationID).inserted else { return nil }
            return .init(id: entry.conversationID, name: DirectWords.name(name(of: entry.conversationID)))
        }
    }

    func entries(in conversationID: String) -> [Entry] {
        entries.filter { $0.conversationID == conversationID }
    }

    /// Gone since the conversation was last read.
    func sent(in conversationID: String) -> [Entry] {
        gone.filter { $0.conversationID == conversationID }
    }

    /// Something here has still to go by itself, so a new message goes behind
    /// it: a conversation must not arrive out of order.
    func isHolding(_ conversationID: String) -> Bool {
        entries.contains { entry in
            guard entry.conversationID == conversationID else { return false }
            if case .failed = entry.state { return false }
            return true
        }
    }

    /// What the person has just sent: written down, then tried AT ONCE, past
    /// what waits for other conversations. Behind what waits for its own.
    func send(_ entry: Entry) {
        guard !isHolding(entry.conversationID) else { return add(entry) }
        var entry = entry
        entry.state = .sending
        entries.append(entry)
        save()
        firsts[entry.id] = Task { [weak self, entry] in
            await self?.attempt(entry)
            if Task.isCancelled { return }
            self?.firsts[entry.id] = nil
            self?.start()
        }
    }

    func add(_ entry: Entry) {
        entries.append(entry)
        save()
        start()
    }

    /// Not to be tried as it is, and this is the only copy: kept as a refused
    /// one is, for the person to decide.
    func handBack(_ entry: Entry, because why: String) {
        var entry = entry
        entry.state = .failed(why)
        entries.append(entry)
        save()
    }

    /// The person's «Изпрати отново», under the same key.
    func retry(_ id: String) {
        update(id) {
            guard case .failed = $0.state else { return }
            $0.state = .waiting
            $0.tries = 0
            $0.unknown = 0
        }
        start()
    }

    /// The person's «Изтрий» — see `Entry.mayDelete`.
    func remove(_ id: String) {
        entries.removeAll { $0.id == id && $0.mayDelete }
        save()
        // The file still has it, and the next launch would send it. Better
        // none: what else waits is here in memory, says that it is not kept,
        // and is written again with the next change.
        if isUnkept, let owner { _ = vault?.write(KeptMessages(unread: unread), for: owner) }
    }

    /// The conversation is not available to this person. What waits for it is
    /// handed back and not dropped: they wrote it, and it did not go. In the
    /// words an attempt would have brought, whatever the reason is.
    ///
    /// Not one that may have arrived. Only its own answer can say.
    func unavailable(_ conversationID: String) {
        for index in entries.indices
        where entries[index].conversationID == conversationID && entries[index].state == .waiting
            && !entries[index].mayHaveArrived {
            entries[index].state = .failed(Self.unavailableNote)
        }
        conversations.removeAll { $0.id == conversationID }
        gone.removeAll { $0.conversationID == conversationID }
        save()
    }

    /// Part of `SessionReset`: memory, disk and key.
    func reset() {
        sending?.cancel()
        sending = nil
        firsts.values.forEach { $0.cancel() }
        firsts = [:]
        entries = []
        gone = []
        expected = [:]
        unread = []
        conversations = []
        requests = [:]
        isUnkept = false
        owner = nil
        generation += 1
        vault?.erase()
    }

    // MARK: - Sending

    private func start() {
        guard sending == nil, next != nil else { return }
        sending = Task { [weak self] in await self?.drain() }
    }

    /// The oldest that waits, in a conversation where nothing before it is on
    /// its way.
    private var next: Entry? {
        var busy: Set<String> = []
        for entry in entries {
            if entry.state == .sending { busy.insert(entry.conversationID) }
            if entry.state == .waiting, !busy.contains(entry.conversationID) { return entry }
        }
        return nil
    }

    /// One at a time, oldest first, and none into a closed budget: the farm's
    /// messages may be paused by a 429, and posting the rest of the list into
    /// it would have every one refused.
    ///
    /// A cancelled one touches nothing after its `await`: `reset` has emptied
    /// the list, and `sending` may already be the next person's.
    private func drain() async {
        while let next {
            await signal(next.tries)
            while let left = RateLimitPause.messages.remaining, !Task.isCancelled {
                try? await Task.sleep(for: left)
            }
            if Task.isCancelled { return }
            // Still the next one: it may have been deleted or handed back
            // while it waited, or older ones read back in front of it.
            guard self.next?.id == next.id else { continue }
            update(next.id) { $0.state = .sending }
            await attempt(next)
            if Task.isCancelled { return }
        }
        if !Task.isCancelled { sending = nil }
    }

    /// One attempt of one already written down as on its way.
    private func attempt(_ entry: Entry) async {
        // Signed out before it began.
        if Task.isCancelled { return }
        do {
            let id = try await deliver(entry)
            if Task.isCancelled { return }
            entries.removeAll { $0.id == entry.id }
            var sent = entry
            sent.state = .sent
            gone.append(sent)
            expected[entry.id] = id
            save()
        } catch {
            if Task.isCancelled { return }
            if RateLimitPause.messages.absorb(error) {
                // Not stored, and not refused: it goes when the budget
                // reopens, which the composer says.
                update(entry.id) { $0.state = .waiting }
            } else {
                update(entry.id) { $0.failed(with: error) }
            }
        }
    }

    private func update(_ id: String, _ change: (inout Entry) -> Void) {
        guard let index = entries.firstIndex(where: { $0.id == id }) else { return }
        change(&entries[index])
        save()
    }

    // MARK: - The real ones

    nonisolated static func post(_ entry: Entry) async throws -> String? {
        try await DirectMessagesAPI.send(entry.conversationID, text: entry.text, replyTo: entry.replyToID,
                                         key: entry.key, farmSlug: entry.farmSlug).messageId
    }

    /// Until the phone has a network. After a failure on one it does have —
    /// connected, and nothing answers — a pause first, longer each time.
    nonisolated static func untilSignal(tries: Int) async {
        if tries > 0 { try? await Task.sleep(for: .seconds(min(5 * tries, 30))) }
        for await path in NWPathMonitor() where path.status == .satisfied { return }
    }
}

extension WaitingMessages.Entry {
    /// Not on its way, and not while the app is still finding out whether it
    /// arrived. Once handed back, yes: its line says that it is not known, and
    /// the button that only this copy of it goes.
    var mayDelete: Bool {
        switch state {
        case .waiting: !mayHaveArrived
        case .sending, .sent: false
        case .failed: true
        }
    }

    /// What a failed attempt makes of it: waiting again when there was no
    /// signal or no clear answer, the person's to decide otherwise.
    mutating func failed(with error: Error) {
        tries += 1
        if let url = error as? URLError, WriteOutcome.neverSent(url) {
            state = .waiting
        } else if error is URLError || ChatPolicy.outcomeUnknown(error) || Self.mayBeStored(error) {
            unknown += 1
            mayHaveArrived = true
            state = unknown < WaitingMessages.maxUnknown ? .waiting : .failed(ChatPolicy.waitingUnknown)
        } else if mayHaveArrived {
            // A refusal of THIS attempt says nothing of the one before it.
            state = .failed(ChatPolicy.refusedUnknown(
                ConversationAvailability.isUnavailable(error)
                    ? "\(ConversationAvailability.title)." : UserMessage.text(for: error)))
        } else if ConversationAvailability.isUnavailable(error) {
            state = .failed(WaitingMessages.unavailableNote)
        } else {
            state = .failed(ChatPolicy.sendFailure(for: error))
        }
    }

    /// Two answers that are not a refusal, though they are not a timeout. A
    /// 409: the server was still storing an earlier attempt of this same
    /// message, and its unique key turned the second one away. And a success
    /// this build could not read. The next attempt brings the stored one;
    /// «not sent» would be untrue.
    private static func mayBeStored(_ error: Error) -> Bool {
        if error is DecodingError { return true }
        if case APIClient.APIError.http(409, _, _, _, _) = error { return true }
        return false
    }

    // MARK: On the phone

    var kept: KeptMessages.Message {
        var failure: String?
        if case .failed(let why) = state { failure = why }
        return .init(conversationID: conversationID, name: name, text: text, replyToID: replyToID,
                     farmSlug: farmSlug, key: key.value, writtenAt: writtenAt, sending: state == .sending,
                     failure: failure, unknown: unknown, mayHaveArrived: mayHaveArrived)
    }

    /// Read back. One that was on its way when the app ended may have
    /// arrived, and counts as an attempt with no clear answer.
    init?(kept: KeptMessages.Message) {
        guard let key = MessageSendKey(kept: kept.key) else { return nil }
        conversationID = kept.conversationID
        name = kept.name
        text = kept.text
        replyTo = nil
        replyToID = kept.replyToID
        farmSlug = kept.farmSlug
        self.key = key
        writtenAt = kept.writtenAt
        unknown = kept.unknown + (kept.sending ? 1 : 0)
        mayHaveArrived = kept.mayHaveArrived || kept.sending
        if let failure = kept.failure {
            state = .failed(failure)
        } else if unknown >= WaitingMessages.maxUnknown {
            state = .failed(ChatPolicy.waitingUnknown)
        }
    }
}
