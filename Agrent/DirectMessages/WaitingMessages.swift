import Foundation
import Network
import Observation

/// Personal messages written with no signal, «Чака сигнал» (agri-saas #3859):
/// each goes by itself once there is one.
///
/// ── In memory only (owner, agri-saas OD7) ──
///
/// Nothing of a conversation is written to disk, so a message still waiting
/// when the app is closed is gone. That is why it stays in plain sight in its
/// conversation, never behind a badge that could be taken for a promise.
///
/// ── One for the app, not one a screen ──
///
/// A farmer writes, sees «Чака сигнал» and leaves the conversation. Held by
/// the screen, the message would vanish with it. So it is held here, and
/// `SessionReset` empties it: it is the departing person's to send, never
/// the next one's.
///
/// ── Only what certainly never left ──
///
/// `ChatEngine.send` hands over a text only when the request never left the
/// phone (`WriteOutcome.neverSent`). It keeps the key it was first tried
/// under for as long as it waits, so an attempt from here whose answer is
/// lost can be made again without a second copy.
///
/// NOT FIRED against production, like every send.
@Observable
@MainActor
final class WaitingMessages {
    static let shared = WaitingMessages()

    struct Entry: Identifiable, Equatable, Sendable {
        enum State: Equatable, Sendable {
            case waiting
            case sending
            /// Refused, or tried `maxUnknown` times with no clear answer: it
            /// waits for the person now, and this says why.
            case failed(String)
        }

        let conversationID: String
        let text: String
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

        var id: String { key.value }

        /// What it waits for, in words.
        var waitingFor: String { mayHaveArrived ? "Проверява се дали е изпратено…" : ChatWords.waiting }

        /// As a message, for the bubble that shows it.
        var message: DirectMessage {
            DirectMessage(id: id, mine: true, body: text, createdAt: writtenAt,
                          extras: ChatExtras(quote: replyTo?.asQuote))
        }
    }

    /// In the order they were written.
    private(set) var entries: [Entry] = []

    /// Attempts that may have landed before the person is asked. No limit on
    /// those that never left: a field may have no signal all day.
    nonisolated static let maxUnknown = 5

    typealias Send = @Sendable (Entry) async throws -> Void
    /// Returns once another attempt is worth making; `tries` have failed.
    typealias Signal = @Sendable (_ tries: Int) async -> Void

    @ObservationIgnored private let send: Send
    @ObservationIgnored private let signal: Signal
    @ObservationIgnored private(set) var sending: Task<Void, Never>?

    init(send: @escaping Send = WaitingMessages.post, signal: @escaping Signal = WaitingMessages.untilSignal) {
        self.send = send
        self.signal = signal
    }

    func entries(in conversationID: String) -> [Entry] {
        entries.filter { $0.conversationID == conversationID }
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

    func add(_ entry: Entry) {
        entries.append(entry)
        start()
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
    }

    /// The conversation is no longer this person's to write in.
    func forget(conversationID: String) {
        entries.removeAll { $0.conversationID == conversationID }
    }

    /// Part of `SessionReset`.
    func reset() {
        sending?.cancel()
        sending = nil
        entries = []
    }

    // MARK: - Sending

    private func start() {
        guard sending == nil, entries.contains(where: { $0.state == .waiting }) else { return }
        sending = Task { [weak self] in await self?.drain() }
    }

    /// One at a time, oldest first, and none into a closed budget: the farm's
    /// messages may be paused by a 429, and posting the rest of the list into
    /// it would have every one refused.
    ///
    /// A cancelled one touches nothing after its `await`: `reset` has emptied
    /// the list, and `sending` may already be the next person's.
    private func drain() async {
        while let next = entries.first(where: { $0.state == .waiting }) {
            await signal(next.tries)
            while let left = RateLimitPause.messages.remaining, !Task.isCancelled {
                try? await Task.sleep(for: left)
            }
            if Task.isCancelled { return }
            // Deleted while it waited.
            guard entries.contains(where: { $0.id == next.id }) else { continue }
            update(next.id) { $0.state = .sending }
            do {
                try await send(next)
                if Task.isCancelled { return }
                entries.removeAll { $0.id == next.id }
            } catch {
                if Task.isCancelled { return }
                if RateLimitPause.messages.absorb(error) {
                    // Not stored, and not refused: it goes when the budget
                    // reopens, which the composer says.
                    update(next.id) { $0.state = .waiting }
                } else {
                    update(next.id) { $0.failed(with: error) }
                }
            }
        }
        if !Task.isCancelled { sending = nil }
    }

    private func update(_ id: String, _ change: (inout Entry) -> Void) {
        guard let index = entries.firstIndex(where: { $0.id == id }) else { return }
        change(&entries[index])
    }

    // MARK: - The real ones

    nonisolated static func post(_ entry: Entry) async throws {
        _ = try await DirectMessagesAPI.send(entry.conversationID, text: entry.text, replyTo: entry.replyTo?.id,
                                             key: entry.key, farmSlug: entry.farmSlug)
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
    /// arrived. Once handed back, yes: its line says that it is not known.
    var mayDelete: Bool {
        switch state {
        case .waiting: !mayHaveArrived
        case .sending: false
        case .failed: true
        }
    }

    /// What a failed attempt makes of it: waiting again when there was no
    /// signal or no clear answer, the person's to decide otherwise.
    mutating func failed(with error: Error) {
        tries += 1
        if let url = error as? URLError, WriteOutcome.neverSent(url) {
            state = .waiting
        } else if error is URLError || ChatPolicy.outcomeUnknown(error) {
            unknown += 1
            mayHaveArrived = true
            state = unknown < WaitingMessages.maxUnknown ? .waiting : .failed(ChatPolicy.waitingUnknown)
        } else {
            state = .failed(ChatPolicy.sendFailure(for: error))
        }
    }
}
