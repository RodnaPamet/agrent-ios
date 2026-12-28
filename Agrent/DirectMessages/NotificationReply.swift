import UIKit
import UserNotifications

/// What a person did with a notification: opened it, answered it where it
/// stands, or something this app has nothing to do for.
///
/// Read off iOS's response as plain strings, so that it can cross to the main
/// actor and be decided without a notification.
enum NotificationChoice: Equatable, Sendable {
    case open(link: String?)
    case reply(link: String?, text: String)
    case nothing

    /// The server's word on an alert about a personal message the person may
    /// answer (`aps.category`). iOS shows the action on no other.
    static let category = "DM_MESSAGE"
    /// This app's own; it never leaves the phone.
    static let replyAction = "DM_REPLY"

    init(action: String, category: String, link: String?, text: String?) {
        switch action {
        case UNNotificationDefaultActionIdentifier:
            self = .open(link: link)
        case Self.replyAction where category == Self.category:
            self = .reply(link: link, text: text ?? "")
        default:
            self = .nothing
        }
    }

    /// «Отговори» on the alert, with a field for the answer.
    ///
    /// `.authenticationRequired`: whoever picks up a locked phone must not
    /// write in its owner's name. It also means that the Keychain and the
    /// vault can be read by the time the answer is here.
    static var categories: Set<UNNotificationCategory> {
        let reply = UNTextInputNotificationAction(
            identifier: replyAction, title: ChatWords.reply, options: [.authenticationRequired],
            textInputButtonTitle: "Изпрати", textInputPlaceholder: "Напишете съобщение…")
        return [UNNotificationCategory(identifier: category, actions: [reply], intentIdentifiers: [], options: [])]
    }
}

/// A personal message answered from its notification.
///
/// ── Not a second sender ──
///
/// The answer goes to `WaitingMessages`, as the conversation's own do
/// (`DirectConversationStore.keep`): written down encrypted before its first
/// attempt, under one key, waiting when there is no signal, handed back when
/// it is refused. This only decides whether it may go at all, and tells the
/// person when it did not, because no screen is there to.
///
/// It does not mark the conversation read: sending never does, only looking.
///
/// ── The app may have been started for this alone ──
///
/// In the background, with no screen, so nothing has read back what waits
/// (`MainTabView` does that). `resume` therefore comes first here: until the
/// file has been read nothing is written over it, and the answer would be in
/// memory only.
///
/// ── Whose alert it is ──
///
/// The payload names no recipient. An alert is this person's when the
/// conversation is one of those kept for them, or when its link's farm is one
/// of theirs, which is what a tap on it asks too (`FarmGate.linkStep`).
/// Otherwise nothing goes. The server has the last word: somebody who is not
/// in the conversation is told that there is none.
///
/// NOT FIRED against production, like every send.
@MainActor
struct NotificationReply {
    enum Outcome: Equatable, Sendable {
        /// Nothing was written.
        case nothing
        case sent
        /// Handed back, for this reason; the words are in «Съобщения».
        case refused(String)
        /// Not sent yet, and it goes by itself once the app can.
        case waiting
        case unclear
        /// Nobody is signed in, so there is no one to keep the words for.
        case signedOut
        /// Somebody else's alert, or one that names no conversation.
        case notYours
        /// The session ended while it was on its way.
        case sessionEnded
    }

    let queue: WaitingMessages
    /// Whether a session is in: not ended, suspended, or held at the door.
    var isSignedIn: @MainActor () -> Bool
    var person: @MainActor () -> String?
    /// Ask the server who this is, for a session that has not learned it.
    var identify: @MainActor @Sendable () async -> Void
    /// Whether the link's farm is one of this person's; nil when not known.
    var isTheirs: @MainActor @Sendable (PushLink) async -> Bool?
    /// iOS gives an app started for an action about thirty seconds. Less than
    /// that, so there is time left to say what happened.
    var limit: Duration = .seconds(20)
    var step: Duration = .milliseconds(200)
    /// iOS has asked for the time back before the limit.
    var isOutOfTime: @MainActor () -> Bool = { false }

    func answer(_ text: String, link: String?) async -> Outcome {
        let verdict = MessageBody.validate(text)
        if verdict == .empty { return .nothing }
        let deadline = ContinuousClock.now.advanced(by: limit)
        guard let named = PushLink.parse(link), case .directMessage(let farm, let conversation) = named else {
            return .notYours
        }

        let epoch = SessionEpoch.current
        if isSignedIn(), person() == nil { _ = await inTime(deadline) { await identify() } }
        guard SessionEpoch.isCurrent(epoch), isSignedIn(), person() != nil else { return .signedOut }

        queue.resume()

        var theirs: Bool? = true
        if !queue.conversations.contains(where: { $0.id == conversation }) {
            // Not known in time is not known.
            theirs = await inTime(deadline) { await isTheirs(named) } ?? nil
            guard SessionEpoch.isCurrent(epoch) else { return .signedOut }
        }
        if theirs == false { return .notYours }

        // Trimmed as the composer's is; one too long is kept as it was typed.
        let words = if case .sendable(let trimmed) = verdict { trimmed } else { text }
        let entry = WaitingMessages.Entry(
            conversationID: conversation, name: queue.name(of: conversation), text: words, replyTo: nil,
            farmSlug: farm, key: MessageSendKey(), writtenAt: Date())
        if case .tooLong = verdict {
            queue.handBack(entry, because: ChatPolicy.sendFailure(
                for: APIClient.APIError.http(status: 400, code: "DM_BODY_TOO_LONG", message: nil)))
        } else if theirs == nil {
            // It cannot be told whose it is, so it does not go. The person
            // did write it, signed in and on their own phone: it is kept for
            // them to send from the conversation, once they see which it is.
            queue.handBack(entry, because: Self.unknownFarm)
        } else if RateLimitPause.messages.isPaused {
            // The composer's Send is off meanwhile. This has no composer.
            queue.add(entry)
        } else {
            queue.send(entry)
        }
        return await settled(entry.id, by: deadline)
    }

    /// What the queue makes of it, or how it stands when the time is over.
    private func settled(_ id: String, by deadline: ContinuousClock.Instant) async -> Outcome {
        let generation = queue.generation
        while true {
            guard queue.generation == generation else { return .sessionEnded }
            guard let entry = queue.entries.first(where: { $0.id == id }) else { return .sent }
            if case .failed(let why) = entry.state { return entry.mayHaveArrived ? .unclear : .refused(why) }
            if isOver(deadline) {
                return entry.state == .sending || entry.mayHaveArrived ? .unclear : .waiting
            }
            try? await Task.sleep(for: step)
        }
    }

    private func isOver(_ deadline: ContinuousClock.Instant) -> Bool {
        isOutOfTime() || ContinuousClock.now >= deadline
    }

    @MainActor
    private final class Answer<Value: Sendable> { var value: Value? }

    /// `work`'s answer, or nil once the time is over: a request may take a
    /// minute to give up, and iOS does not wait that long.
    private func inTime<Value: Sendable>(
        _ deadline: ContinuousClock.Instant, _ work: @escaping @MainActor @Sendable () async -> Value
    ) async -> Value? {
        let answer = Answer<Value>()
        let task = Task { answer.value = await work() }
        while answer.value == nil, !isOver(deadline) { try? await Task.sleep(for: step) }
        task.cancel()
        return answer.value
    }

    // MARK: - What the person is told

    static let unknownFarm = "Съобщението не е изпратено. Отворете разговора и го изпратете оттам."
    static let noticeTitle = "Вашият отговор"

    /// Nil when there is nothing to say. Never what was written, nor to whom:
    /// this is read on a locked screen.
    static func notice(for outcome: Outcome, kept: Bool) -> String? {
        let words = kept ? "Текстът е запазен в «Съобщения»." : "Отворете Agrent, за да не се загуби текстът."
        switch outcome {
        case .nothing, .sent:
            return nil
        case .refused(let why):
            return "\(why) \(words)"
        case .waiting:
            return "Съобщението още не е изпратено. Ще тръгне само, когато има сигнал и Agrent е отворен."
                + (kept ? "" : " \(words)")
        case .unclear:
            return "Не е ясно дали съобщението е изпратено. Отворете разговора, за да проверите."
        case .signedOut:
            return "Отговорът не е изпратен и не е запазен. Влезте в Agrent и го напишете отново."
        case .notYours:
            return "Отговорът не е изпратен и не е запазен. "
                + "Известието не е за разговор на профила, с който сте влезли."
        case .sessionEnded:
            // Not «Излязохте»: the server may have ended it. What waited went
            // with it (`SessionReset`), so there is nothing to promise.
            return "Сесията Ви приключи и текстът на отговора не е запазен. "
                + "Влезте отново и проверете в разговора дали е изпратен."
        }
    }

    /// A tap on the notice opens the conversation, as one on the alert does.
    /// Not when the alert was not theirs.
    static func noticeLink(for outcome: Outcome, link: String?) -> String? {
        outcome == .notYours ? nil : link
    }

    // MARK: - The app's

    /// Returns once the person can be told, which is when iOS is told too.
    static func handle(_ text: String, link: String?) async {
        #if DEBUG
        if UITestSeam.isActive { return }
        #endif
        let keepAlive = AssistantKeepAlive()
        keepAlive.begin()
        defer { keepAlive.end() }
        let held = keepAlive.isHolding
        let queue = WaitingMessages.shared
        let reply = NotificationReply(
            queue: queue, isSignedIn: { isLetIn(TokenStore.load()) },
            person: { SessionIdentity.shared.userID },
            identify: { _ = await CurrentUserStore.shared.load() },
            isTheirs: { await isTheirs($0, in: FarmStore.shared) },
            isOutOfTime: { held && !keepAlive.isHolding })
        let outcome = await reply.answer(text, link: link)
        guard let body = notice(for: outcome, kept: !queue.isUnkept) else { return }
        // Somebody else has signed in meanwhile: it is not theirs to read.
        if outcome == .sessionEnded, SessionIdentity.shared.userID != nil { return }

        let content = UNMutableNotificationContent()
        content.title = noticeTitle
        content.body = body
        content.sound = .default
        if let link = noticeLink(for: outcome, link: link) { content.userInfo = ["link": link] }
        try? await UNUserNotificationCenter.current().add(
            UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil))
    }

    static func isLetIn(_ tokens: Tokens?) -> Bool {
        guard let tokens, tokens.suspended != true else { return false }
        return AuthClient.held(tokens) == nil
    }

    /// The open farm or one on the list, which is asked for when this start
    /// of the app has not read it.
    static func isTheirs(_ link: PushLink, in farms: FarmStore) async -> Bool? {
        if let answer = known(link, active: farms.activeFarm, list: farms.farms) { return answer }
        await farms.refreshFarms()
        return known(link, active: farms.activeFarm, list: farms.farms)
    }

    static func known(_ link: PushLink, active: Farm?, list: [Farm]?) -> Bool? {
        switch FarmGate.linkStep(link, active: active, list: list) {
        case .here, .open: true
        case .wait: nil
        case .notYours: false
        }
    }
}
