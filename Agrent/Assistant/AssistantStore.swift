import Foundation
import Observation

/// The assistant's conversation on this screen (#483): each question is its
/// own turn (nothing earlier is sent back), and the turns stay on screen for
/// as long as the stack they were asked on.
@MainActor
@Observable
final class AssistantStore {
    struct Turn: Identifiable, Equatable {
        let id = UUID()
        let question: String
        var phase: Phase
        /// The page this answer opens (#909), and the few it asks about.
        /// Beside the phase, not in it: a halt after the answer rewrites the
        /// phase, and the page was still asked for.
        var open: AssistantScreenTarget?
        var choices: [AssistantScreenTarget] = []
        /// What this question may be answered with, to tap.
        var replies: [String] = []
        /// The forms this answer filled that this phone can open (#907), in
        /// the order they were asked for. Beside the phase for the same
        /// reason, and each with its own id: one can be saved while the next
        /// still waits.
        var prepared: [PreparedForm] = []

        enum Phase: Equatable {
            /// Running: what it is doing, said.
            case working(String)
            /// The answer so far, as it is written (#587): provisional
            /// until the whole `answer` replaces it.
            case streaming(String)
            /// The answer, the screens it points at, and what stopped it
            /// short, if anything did.
            case answered(String, links: [AssistantLink] = [], note: String?, proposal: AssistantProposal? = nil,
                          promotions: [AssistantPromotion] = [], documents: [AssistantDocument] = [])
            /// Refused or failed: the sentence that says why.
            case unanswered(String)
        }

        var isWorking: Bool {
            switch phase {
            case .working, .streaming: true
            default: false
            }
        }
    }

    typealias DeliveryMaker = @MainActor (AssistantProposal.StockReceiptFields, _ nonce: String) -> StockReceiptForm
    typealias Asker = @MainActor (AssistantRequest) async throws -> AsyncThrowingStream<AssistantEvent, Error>

    private(set) var turns: [Turn] = []
    var draft = ""
    /// A turn's stream is open: from the question until `refusal`, `halt`
    /// or `done` — past the answer, which can come before a `halt`.
    private(set) var asking = false
    /// The server's conversation, once it has named one: sent back with
    /// every next question until «Нов разговор».
    private(set) var conversationId: String?
    /// A past conversation opened with its oldest turns left out (#525):
    /// the sheet says so above the first one shown.
    private(set) var earlierLeftOut = false
    /// The farm a past conversation belongs to, when it is not the one that is
    /// open: read here, continued there.
    private(set) var otherFarm: String?
    /// The prepared forms the person has SAVED: «Записано» stands where the
    /// button was, so closing and opening the conversation does not offer
    /// the same delivery twice (#905). The form's id (`PreparedForm`) and
    /// nothing of what was saved. Not in `Turn`: a change to `turns` scrolls
    /// the sheet to its end.
    private(set) var saved: Set<UUID> = []
    /// The forms whose entry is kept on the phone and waits to be sent
    /// (#324). The button does not come back, for a second one would be a
    /// second treatment, but it is not «Записано» either.
    private(set) var waiting: Set<UUID> = []
    /// Deliveries opened from the conversation, by form (#905): see
    /// `deliveryForm`.
    private(set) var deliveries: [UUID: StockReceiptForm] = [:]
    /// The chat was closed to show a page, and the person has not come back
    /// (#909): the assistant's button says «Назад към разговора» until they
    /// do, or until they press the bar and go on their own way.
    private(set) var isAway = false
    /// The turns whose page has opened by itself. Once each: a chat opened
    /// again must not send the person off again.
    private var openedPages: Set<UUID> = []
    private var running: Task<Void, Never>?
    private let asker: Asker
    private let makeDelivery: DeliveryMaker
    /// The connection kept up while the person steps out of the app.
    let keepAlive: AssistantKeepAlive

    init(ask: @escaping Asker = { try await AssistantAPI.ask($0) },
         keepAlive: AssistantKeepAlive = AssistantKeepAlive(),
         makeDelivery: @escaping DeliveryMaker = { StockReceiptForm(proposed: $0, nonce: $1) }) {
        self.asker = ask
        self.keepAlive = keepAlive
        self.makeDelivery = makeDelivery
    }

    var canSend: Bool {
        !asking && !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// The draft as a question, asked from where the person is.
    func send(context: AssistantPageContext?) {
        let question = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !question.isEmpty, !asking else { return }
        draft = ""
        asking = true
        turns.append(Turn(question: question, phase: .working(AssistantText.thinking)))
        UsageEvents.shared.record(.assistantAsked)
        let index = turns.count - 1
        let request = AssistantRequest(question: question, pageContext: context, conversationId: conversationId)
        running = Task { await run(request, at: index) }
    }

    /// What was said in a conversation (#913), asked as it was said. Words begun
    /// by hand stay in the field.
    func send(spoken words: String, context: AssistantPageContext?) {
        let begun = draft
        draft = words
        send(context: context)
        draft = begun
    }

    /// Said, and not asked: it stands in the field.
    func keep(spoken words: String) { draft = VoiceDictation.joined(draft, words) }

    func markSaved(_ form: UUID) {
        saved.insert(form)
        waiting.remove(form)
        deliveries[form] = nil
    }

    func markWaiting(_ form: UUID) { waiting.insert(form) }

    /// The form behind an «Отвори доставката»: the SAME one while a
    /// save of it is on its way or has lost its answer. A form filled in
    /// anew is another request to the server, and booked the delivery twice
    /// once the first had landed after all: it matches the product, the unit
    /// or a corrected figure differently, so its key differs too.
    func deliveryForm(for form: UUID, fields: AssistantProposal.StockReceiptFields) -> StockReceiptForm {
        if let kept = deliveries[form] { return kept }
        let made = makeDelivery(fields, form.uuidString)
        deliveries[form] = made
        return made
    }

    /// The form was put away. One that may be in the books already is kept.
    func closeDelivery(for form: UUID) {
        if deliveries[form]?.pending == false { deliveries[form] = nil }
    }

    /// That delivery was sent and nobody knows whether it was saved.
    func deliveryIsUnknown(_ form: UUID) -> Bool { deliveries[form]?.failure?.isUnknown == true }

    /// The router closed the chat to show something else.
    func leftForPage() { isAway = !turns.isEmpty }

    /// Back in the chat, or somewhere of their own choosing.
    func cameBack() { isAway = false }

    /// The newest answer's page, when the server said to open it and it has
    /// not opened yet.
    var pageToOpen: AssistantScreenTarget? {
        guard let turn = turns.last, let open = turn.open, open.mode == .now,
              !openedPages.contains(turn.id) else { return nil }
        return open
    }

    /// The newest answer came with something to save.
    var hasPrepared: Bool { turns.last?.prepared.isEmpty == false }

    /// That page is opened, or cannot be: not tried a second time.
    func pageTaken() {
        if let last = turns.last { openedPages.insert(last.id) }
    }

    private func forgetPrepared() {
        isAway = false
        openedPages = []
        saved = []
        waiting = []
        deliveries = [:]
    }

    /// «Нов разговор»: the next question starts a fresh conversation, and the
    /// screen clears. Nothing is deleted: the server keeps every exchange.
    func newConversation() {
        stop()
        turns = []
        forgetPrepared()
        conversationId = nil
        earlierLeftOut = false
        otherFarm = nil
    }

    /// The person became a mechanisator in this farm, or stopped being one,
    /// while the app was open (#915). The server goes on with no conversation
    /// across that, so neither does the screen.
    func roleChanged(wasOperator: Bool, isOperator: Bool) {
        if wasOperator != isOperator { newConversation() }
    }

    /// A past conversation, opened from «Минали разговори» (#525): its turns
    /// on screen, and the next question continues it (`conversationId`,
    /// agri-saas #2694), as a follow-up in the same sheet would.
    func resume(_ past: AssistantMemoryAPI.PastConversation) {
        stop()
        // Words only: a past conversation carries no prepared record, so it
        // has no button to offer and nothing to mark as saved.
        turns = Self.turns(from: past.items)
        forgetPrepared()
        conversationId = past.id
        earlierLeftOut = past.truncated
        otherFarm = AssistantMemoryAPI.Farm.elsewhere(past.farm)
    }

    /// A transcript as the sheet's turns: each question with the answer
    /// after it. A question with none says the answer was not kept; an
    /// answer whose question was left out (the oldest go first) stands under
    /// «(по-ранен въпрос)»; a turn the server could not read says so.
    nonisolated static func turns(from items: [AssistantMemoryAPI.PastConversation.Item]) -> [Turn] {
        var turns: [Turn] = []
        for item in items {
            let text = item.text ?? AssistantText.unreadableTurn
            switch item.role {
            case .user:
                turns.append(Turn(question: text, phase: .unanswered(AssistantText.answerNotKept)))
            case .assistant:
                if let last = turns.indices.last, case .unanswered(AssistantText.answerNotKept) = turns[last].phase {
                    turns[last].phase = .answered(text, note: nil)
                } else {
                    turns.append(Turn(question: AssistantText.earlierQuestion, phase: .answered(text, note: nil)))
                }
            }
        }
        return turns
    }

    /// The running turn, to its end. For the tests, which must not race it.
    func settled() async {
        await running?.value
    }

    /// The person closed the sheet, or stopped it: nothing more arrives, and
    /// a turn cut short says so. A page the assistant opens closes the sheet
    /// too, and does not stop it (`AssistantSheet`).
    func stop() {
        running?.cancel()
        running = nil
        asking = false
        keepAlive.end()
        if let last = turns.indices.last, turns[last].isWorking {
            turns[last].phase = .unanswered(AssistantText.interrupted)
        }
    }

    /// «Спри отговора»: what is written stays, as an answer that says it was
    /// stopped. It is not a lost connection.
    func stopByPerson() {
        guard asking, let last = turns.indices.last else { return }
        let written: String? = if case .streaming(let text) = turns[last].phase { text } else { nil }
        stop()
        guard case .unanswered = turns[last].phase else { return }
        turns[last].phase = written.map { .answered($0, note: AssistantText.stopped) } ?? .unanswered(AssistantText.stopped)
    }

    func run(_ request: AssistantRequest, at index: Int) async {
        keepAlive.begin()
        defer {
            keepAlive.end()
            if !Task.isCancelled { asking = false }
        }
        // The stream opened: a connection lost from here on was lost
        // mid-answer, and says so.
        var opened = false
        var answer: String?
        var answerLinks: [AssistantLink] = []
        var answerProposal: AssistantProposal?
        var answerPromotions: [AssistantPromotion] = []
        var answerDocuments: [AssistantDocument] = []
        // The halt that was said, if any: `done` follows it (agri-saas: answer,
        // then halt, then done) and may add what the halt did not say.
        var halted: (code: String, note: String)?
        // The answer as it arrives, before `answer` (#587).
        var stream = AssistantStream()
        do {
            let events = try await asker(request)
            opened = true
            for try await event in events {
                // Stopped: an event already on its way is not for these turns,
                // which «Нов разговор» or a new role may have emptied.
                guard !Task.isCancelled else { return }
                switch event {
                case .conversation(let id):
                    conversationId = id
                case .thinking:
                    if answer == nil { turns[index].phase = .working(AssistantText.thinking) }
                case .toolCall(let name):
                    if answer == nil { turns[index].phase = .working(AssistantText.reading(name)) }
                case .toolResult:
                    // Read; the model writes next, unless it asks for more.
                    if answer == nil { turns[index].phase = .working(AssistantText.writing) }
                case .answerDelta(let text, let seq, let restarted):
                    guard answer == nil else { continue }
                    stream.apply(text, seq: seq, restarted: restarted)
                    let shown = stream.visible
                    if !shown.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        turns[index].phase = .streaming(shown)
                    }
                case .answer(let text, let links, let proposal, let promotions, let documents, let open, let choices,
                             let proposals, let replies):
                    answer = text
                    answerLinks = links
                    answerProposal = proposal
                    answerPromotions = promotions
                    answerDocuments = documents
                    turns[index].phase = .answered(text, links: links, note: nil, proposal: proposal,
                                                   promotions: promotions, documents: documents)
                    turns[index].choices = choices
                    turns[index].replies = replies
                    turns[index].prepared = Self.prepared(proposals, or: proposal, turn: turns[index].id)
                    turns[index].open = open
                case .refusal(let reason, let message):
                    // Any answer already shown goes: a refusal is "no answer",
                    // and an egress block discards it outright.
                    turns[index].phase = .unanswered(AssistantText.said(message, else: AssistantText.refusal(reason)))
                    turns[index].open = nil
                    turns[index].choices = []
                    turns[index].replies = []
                    turns[index].prepared = []
                    return
                case .halt(let outcome, let message):
                    let note = AssistantText.said(message, else: AssistantText.halt(outcome))
                    halted = (outcome, note)
                    // A halt keeps what was released (backend 1): with no
                    // whole answer, the part that streamed is the answer.
                    if answer == nil, !stream.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        answer = stream.text
                    }
                    turns[index].phase = answer.map {
                        .answered($0, links: answerLinks, note: note, proposal: answerProposal,
                                  promotions: answerPromotions, documents: answerDocuments)
                    } ?? .unanswered(note)
                case .done(let truncatedAny, let partialAny):
                    // A turn that was partial AND ran out of time is halted
                    // for the time; the partial fact rides on `done` and is
                    // said too, so an answer from 24 of 30 parcels never
                    // reads as complete (agri-saas #2648).
                    var notes = halted.map { [$0.note] } ?? []
                    if partialAny, halted?.code != "ASSISTANT_PARTIAL_DATA" {
                        notes.append(AssistantText.halt("ASSISTANT_PARTIAL_DATA"))
                    }
                    if truncatedAny, halted?.code != "ASSISTANT_TRUNCATED_RESULT" {
                        notes.append(AssistantText.halt("ASSISTANT_TRUNCATED_RESULT"))
                    }
                    if let answer {
                        let note = notes.isEmpty ? nil : notes.joined(separator: " ")
                        turns[index].phase = .answered(answer, links: answerLinks, note: note, proposal: answerProposal,
                                                       promotions: answerPromotions, documents: answerDocuments)
                    } else if halted == nil {
                        turns[index].phase = .unanswered(AssistantText.noAnswer)
                    }
                    return
                case .unknown:
                    continue
                }
            }
            // Closed with no `refusal`, `halt` or `done`. After a halt that
            // is the halt's ending, already shown.
            if !Task.isCancelled, halted == nil { turns[index].phase = .unanswered(AssistantText.interrupted) }
        } catch {
            guard !Task.isCancelled else { return }
            turns[index].phase = .unanswered(
                opened && Self.isLostConnection(error) ? AssistantText.lostMidAnswer : Self.sentence(for: error))
        }
    }

    /// The forms of an answer this phone can open. The server names them all
    /// under `proposals`; one from before that names its one form alone, and
    /// it goes under the turn's id. Never both: the single one is the last of
    /// the many, and the person would save it twice.
    nonisolated static func prepared(_ forms: [PreparedForm], or proposal: AssistantProposal?,
                                     turn: UUID) -> [PreparedForm] {
        let all = forms.isEmpty ? proposal.map { [PreparedForm(id: turn, proposal: $0)] } ?? [] : forms
        return all.filter(\.proposal.opensForm)
    }

    /// A refusal before the stream opened: 404 (agri-saas #2599: the flag
    /// off makes the surface not exist) or 204 (the contract's first draft)
    /// is "off"; the coded ones have their sentences in `UserMessage`; a
    /// dropped connection is the transport's own sentence.
    /// The network went while the answer was coming: the person left the
    /// app past iOS's grace, or the signal did.
    nonisolated static func isLostConnection(_ error: Error) -> Bool {
        guard let error = error as? URLError else { return false }
        return [.networkConnectionLost, .notConnectedToInternet, .cannotConnectToHost, .timedOut]
            .contains(error.code)
    }

    nonisolated static func sentence(for error: Error) -> String {
        switch error {
        case APIClient.APIError.http(204, _, _, _, _), APIClient.APIError.http(404, _, _, _, _):
            return AssistantText.switchedOff
        default:
            return UserMessage.text(for: error)
        }
    }
}
