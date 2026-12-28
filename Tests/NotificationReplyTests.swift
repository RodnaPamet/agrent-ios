import UserNotifications
import XCTest
@testable import Agrent

/// A personal message answered from its notification (agri-saas #3859): which
/// action it was, whose conversation, and what the person is told of each
/// answer. The server, the signal and the farms are the test's; nothing is
/// sent. Synthetic ids and words.
@MainActor
final class NotificationReplyTests: XCTestCase {

    private actor Server {
        private var answers: [Error?]
        private(set) var got: [WaitingMessages.Entry] = []
        init(_ answers: [Error?] = []) { self.answers = answers }
        func take(_ entry: WaitingMessages.Entry) throws -> String? {
            got.append(entry)
            if !answers.isEmpty, let error = answers.removeFirst() { throw error }
            return nil
        }
    }

    /// The person and the session, changeable in the middle of an answer.
    @MainActor
    private final class Session {
        var userID: String? = "user-me-0001"
        var isIn = true
        /// What `/me` would say, and how often it was asked.
        var answered: String?
        var asked = 0
        /// The farms as the list has them; nil when it cannot be read.
        var farms: [String]? = ["ferma-1"]
        var farmsAsked = 0
    }

    private final class Keys: @unchecked Sendable {
        private let lock = NSLock()
        private var stored: Data?
        var store: MessageVault.KeyStore {
            .init(
                load: { self.lock.withLock { self.stored.map { .key($0) } ?? .missing } },
                save: { key in self.lock.withLock { self.stored = key }; return true },
                delete: { self.lock.withLock { self.stored = nil } })
        }
    }

    private let link = "/t/ferma-1/exchange/threads/dm/conv-3"
    private let words = "  Идвам утре сутринта  "
    private var session: Session!
    private var vault: MessageVault!

    override func setUp() async throws {
        RateLimitPause.messages.reset()
        session = Session()
        vault = MessageVault(directoryName: "NotificationReplyTests-\(UUID().uuidString)", keys: Keys().store)
    }

    override func tearDown() async throws {
        RateLimitPause.messages.reset()
        vault.erase()
    }

    /// As a launch finds it: nothing read back, no screen.
    private func makeQueue(_ server: Server, reached: Bool = false) -> WaitingMessages {
        let session = self.session!
        return WaitingMessages(
            send: { try await server.take($0) },
            signal: { _ in if !reached { try? await Task.sleep(for: .seconds(3600)) } },
            vault: vault, currentOwner: { session.userID })
    }

    private func makeReply(_ queue: WaitingMessages, limit: Duration = .seconds(5)) -> NotificationReply {
        let session = self.session!
        return NotificationReply(
            queue: queue, isSignedIn: { session.isIn }, person: { session.userID },
            identify: {
                session.asked += 1
                session.userID = session.answered
            },
            isTheirs: { link in
                session.farmsAsked += 1
                return session.farms.map { $0.contains(link.farm) }
            },
            limit: limit, step: .milliseconds(5))
    }

    private func refusal(_ status: Int, _ code: String? = nil) -> APIClient.APIError {
        .http(status: status, code: code, message: nil)
    }

    private func kept() -> KeptMessages {
        if case .kept(let kept) = vault.read(for: "user-me-0001") { return kept }
        return KeptMessages()
    }

    // MARK: - Which action

    func testOnlyTheReplyActionOfAPersonalMessageIsAnAnswer() {
        func choice(_ action: String, _ category: String, _ text: String? = "Да") -> NotificationChoice {
            NotificationChoice(action: action, category: category, link: link, text: text)
        }
        XCTAssertEqual(choice("DM_REPLY", "DM_MESSAGE"), .reply(link: link, text: "Да"))
        XCTAssertEqual(choice("DM_REPLY", "DM_MESSAGE", nil), .reply(link: link, text: ""))
        XCTAssertEqual(choice("DM_REPLY", ""), .nothing, "not an alert the server offered it on")
        XCTAssertEqual(choice(UNNotificationDefaultActionIdentifier, "DM_MESSAGE", nil), .open(link: link))
        XCTAssertEqual(choice(UNNotificationDefaultActionIdentifier, "", nil), .open(link: link), "as before")
        XCTAssertEqual(choice(UNNotificationDismissActionIdentifier, "DM_MESSAGE", nil), .nothing)
    }

    /// The name is the server's, and an unlocked phone is asked for.
    func testTheCategoryAsksForAnUnlockedPhone() throws {
        let categories = NotificationChoice.categories
        XCTAssertEqual(categories.map(\.identifier), ["DM_MESSAGE"])
        let actions = try XCTUnwrap(categories.first).actions
        XCTAssertEqual(actions.count, 1)
        let action = try XCTUnwrap(actions.first as? UNTextInputNotificationAction)
        XCTAssertEqual(action.identifier, NotificationChoice.replyAction)
        XCTAssertEqual(action.title, "Отговори")
        XCTAssertEqual(action.textInputButtonTitle, "Изпрати")
        XCTAssertEqual(action.textInputPlaceholder, "Напишете съобщение…")
        XCTAssertTrue(action.options.contains(.authenticationRequired))
        XCTAssertFalse(action.options.contains(.foreground), "it is answered where it stands")
    }

    // MARK: - The same path

    func testItGoesTrimmedOnceUnderTheLinksFarm() async {
        let server = Server()
        let queue = makeQueue(server)
        let outcome = await makeReply(queue).answer(words, link: link)
        XCTAssertEqual(outcome, .sent)
        let got = await server.got
        XCTAssertEqual(got.map(\.text), ["Идвам утре сутринта"])
        XCTAssertEqual(got.first?.conversationID, "conv-3")
        XCTAssertEqual(got.first?.farmSlug, "ferma-1")
        XCTAssertNil(got.first?.replyToID)
        XCTAssertEqual(queue.entries, [])
        XCTAssertNil(NotificationReply.notice(for: outcome, kept: true))
    }

    /// The app was started for this alone: nothing has been read back yet.
    /// What waited from before is not lost, and the answer is on the disk
    /// before anything is tried.
    func testOnAColdStartItIsWrittenDownBeforeItIsTried() async {
        let before = makeQueue(Server())
        before.resume()
        before.add(.init(conversationID: "conv-9", name: "Тестова ферма", text: "отпреди", replyTo: nil,
                         farmSlug: "ferma-1", key: MessageSendKey(), writtenAt: Date(timeIntervalSince1970: 1)))
        before.sending?.cancel()

        let vault = self.vault!
        let session = self.session!
        final class OnDisk: @unchecked Sendable { let lock = NSLock(); var texts: [String] = [] }
        let onDisk = OnDisk()
        let queue = WaitingMessages(
            send: { _ in
                if case .kept(let kept) = vault.read(for: "user-me-0001") {
                    onDisk.lock.withLock { onDisk.texts = kept.messages.map(\.text) }
                }
                return nil
            },
            signal: { _ in try? await Task.sleep(for: .seconds(3600)) },
            vault: vault, currentOwner: { session.userID })
        let outcome = await makeReply(queue).answer(words, link: link)
        XCTAssertEqual(outcome, .sent)
        XCTAssertEqual(onDisk.lock.withLock { onDisk.texts }, ["отпреди", "Идвам утре сутринта"])
        XCTAssertEqual(kept().messages.map(\.text), ["отпреди"], "the older one still waits")
    }

    /// Behind what the same conversation already holds, and one key.
    func testItGoesBehindWhatWaitsInItsConversation() async {
        let server = Server()
        let queue = makeQueue(server, reached: true)
        queue.resume()
        queue.add(.init(conversationID: "conv-3", text: "първо", replyTo: nil, farmSlug: "ferma-1",
                        key: MessageSendKey(), writtenAt: Date(timeIntervalSince1970: 1)))
        let outcome = await makeReply(queue).answer(words, link: link)
        XCTAssertEqual(outcome, .sent)
        let got = await server.got.map(\.text)
        XCTAssertEqual(got, ["първо", "Идвам утре сутринта"])
    }

    func testAnEmptyAnswerDoesNothing() async {
        let server = Server()
        let queue = makeQueue(server)
        session.isIn = false
        let outcome = await makeReply(queue).answer(" \n ", link: link)
        XCTAssertEqual(outcome, .nothing)
        XCTAssertNil(NotificationReply.notice(for: outcome, kept: true))
        XCTAssertEqual(queue.entries, [])
    }

    // MARK: - Whose

    func testNothingGoesForSomebodyElse() async {
        let server = Server()
        let queue = makeQueue(server)
        session.farms = ["ferma-7"]
        var outcome = await makeReply(queue).answer(words, link: link)
        XCTAssertEqual(outcome, .notYours)
        for other in [nil, "/t/ferma-1/exchange/threads/thr-7", "/t/ferma-1/farm-tasks/task-42"] {
            outcome = await makeReply(queue).answer(words, link: other)
            XCTAssertEqual(outcome, .notYours, other ?? "no link")
        }
        session.isIn = false
        session.farms = ["ferma-1"]
        outcome = await makeReply(queue).answer(words, link: link)
        XCTAssertEqual(outcome, .signedOut, "suspended, or held at the door")
        XCTAssertEqual(queue.entries, [], "nor is it kept under another person")
        let got = await server.got
        XCTAssertEqual(got, [])
    }

    /// One of this person's kept conversations needs no farm list, which a
    /// start with no signal does not have.
    func testAKeptConversationIsTheirs() async {
        let queue = makeQueue(Server([URLError(.notConnectedToInternet)]))
        queue.resume()
        queue.remember([DirectInboxItem(
            id: "conv-3", lastMessageAt: Date(timeIntervalSince1970: 5), unread: true, awaitingMyAnswer: false,
            title: nil, counterparty: DmCounterparty(
                userId: nil, identity: .init(displayName: "Тестов човек", farmName: nil)))])
        session.farms = nil
        let outcome = await makeReply(queue, limit: .seconds(1)).answer(words, link: link)
        XCTAssertEqual(outcome, .waiting)
        XCTAssertEqual(session.farmsAsked, 0)
        XCTAssertEqual(queue.entries.first?.name, "Тестов човек")
        XCTAssertEqual(kept().messages.map(\.text), ["Идвам утре сутринта"])
    }

    /// It does not go, and it is not lost.
    func testWhenItCannotBeToldTheWordsAreKeptAndNotSent() async {
        let server = Server()
        let queue = makeQueue(server, reached: true)
        session.farms = nil
        let outcome = await makeReply(queue).answer(words, link: link)
        XCTAssertEqual(outcome, .refused(NotificationReply.unknownFarm))
        let got = await server.got
        XCTAssertEqual(got, [])
        XCTAssertEqual(kept().messages.map(\.text), ["Идвам утре сутринта"])
    }

    func testASessionThatHasNotLearnedWhoItIsAsksOnce() async {
        session.userID = nil
        session.answered = "user-me-0001"
        var outcome = await makeReply(makeQueue(Server())).answer(words, link: link)
        XCTAssertEqual(outcome, .sent)
        XCTAssertEqual(session.asked, 1)

        session.userID = nil
        session.answered = nil
        let server = Server()
        outcome = await makeReply(makeQueue(server)).answer(words, link: link)
        XCTAssertEqual(outcome, .signedOut)
        let got = await server.got
        XCTAssertEqual(got, [])
    }

    /// Signed out and in again while the farms were being asked for.
    func testASessionThatChangedMeanwhileSendsNothing() async {
        let server = Server()
        let queue = makeQueue(server, reached: true)
        var reply = makeReply(queue)
        reply.isTheirs = { @MainActor @Sendable _ in
            SessionEpoch.advance()
            return true
        }
        let outcome = await reply.answer(words, link: link)
        XCTAssertEqual(outcome, .signedOut)
        XCTAssertEqual(queue.entries, [])
        let got = await server.got
        XCTAssertEqual(got, [])
    }

    func testASessionThatEndsOnTheWayIsSaid() async {
        let session = self.session!
        @MainActor final class Held { weak var queue: WaitingMessages? }
        let held = Held()
        let queue = WaitingMessages(
            send: { _ in
                await MainActor.run { held.queue?.reset() }
                return nil
            },
            signal: { _ in }, vault: vault, currentOwner: { session.userID })
        held.queue = queue
        let outcome = await makeReply(queue).answer(words, link: link)
        XCTAssertEqual(outcome, .sessionEnded)
    }

    /// The door's own screens: no session that is held or suspended sends.
    func testOnlyASessionThatIsLetInSends() {
        var tokens = Tokens(accessToken: "a", refreshToken: "r", expiresAt: .distantFuture)
        XCTAssertTrue(NotificationReply.isLetIn(tokens))
        XCTAssertFalse(NotificationReply.isLetIn(nil))
        tokens.suspended = true
        XCTAssertFalse(NotificationReply.isLetIn(tokens))
        tokens.suspended = nil
        tokens.termsPending = true
        XCTAssertFalse(NotificationReply.isLetIn(tokens))
    }

    func testTheLinksFarmIsAskedAsATapAsksIt() throws {
        let link = try XCTUnwrap(PushLink.parse(self.link))
        let mine = Farm(slug: "ferma-1", name: nil)
        let other = Farm(slug: "ferma-7", name: nil)
        XCTAssertEqual(NotificationReply.known(link, active: mine, list: nil), true)
        XCTAssertEqual(NotificationReply.known(link, active: other, list: [other, mine]), true)
        XCTAssertEqual(NotificationReply.known(link, active: other, list: [other]), false)
        XCTAssertNil(NotificationReply.known(link, active: other, list: nil))
    }

    // MARK: - What the server answers

    func testARefusalIsSaidAndTheWordsStay() async {
        for (error, reason) in [
            (refusal(404), WaitingMessages.unavailableNote),
            (refusal(400, "DM_BODY_TOO_LONG"), "Съобщението не е изпратено. Съобщението е твърде дълго."),
        ] {
            let queue = makeQueue(Server([error]))
            let outcome = await makeReply(queue).answer(words, link: link)
            XCTAssertEqual(outcome, .refused(reason))
            XCTAssertEqual(queue.entries.first?.state, .failed(reason))
            XCTAssertEqual(kept().messages.map(\.text), ["Идвам утре сутринта"])
            vault.erase()
        }
    }

    func testWithNoSignalItWaitsAndThatIsSaid() async {
        let queue = makeQueue(Server([URLError(.notConnectedToInternet)]))
        let outcome = await makeReply(queue, limit: .seconds(1)).answer(words, link: link)
        XCTAssertEqual(outcome, .waiting)
        XCTAssertEqual(queue.entries.first?.status, ChatWords.waiting)
        XCTAssertEqual(kept().messages.map(\.text), ["Идвам утре сутринта"])
    }

    func testAnAnswerThatNeverCameIsNotCalledUnsent() async {
        let queue = makeQueue(Server([URLError(.timedOut)]))
        let outcome = await makeReply(queue, limit: .milliseconds(200)).answer(words, link: link)
        XCTAssertEqual(outcome, .unclear)
        queue.reset()

        // Nor when a later attempt is refused: the first may have arrived.
        let refused = makeQueue(Server([URLError(.timedOut), refusal(404)]), reached: true)
        let second = await makeReply(refused).answer("още едно", link: link)
        XCTAssertEqual(second, .unclear)
    }

    /// A request may take a minute to give up; iOS does not wait for it.
    func testItReturnsInTime() async {
        let session = self.session!
        let slow = WaitingMessages(
            send: { _ in
                try await Task.sleep(for: .seconds(3600))
                return nil
            },
            signal: { _ in }, vault: vault, currentOwner: { session.userID })
        var outcome = await makeReply(slow, limit: .milliseconds(100)).answer(words, link: link)
        XCTAssertEqual(outcome, .unclear)
        slow.reset()

        var early = makeReply(slow, limit: .seconds(3600))
        early.isOutOfTime = { true }
        outcome = await early.answer("още едно", link: link)
        XCTAssertNotEqual(outcome, .sent, "iOS wants its time back")
        slow.reset()

        let server = Server()
        let queue = makeQueue(server, reached: true)
        var asking = makeReply(queue, limit: .milliseconds(100))
        asking.isTheirs = { @MainActor @Sendable _ in
            try? await Task.sleep(for: .seconds(3600))
            return true
        }
        outcome = await asking.answer(words, link: link)
        XCTAssertEqual(outcome, .refused(NotificationReply.unknownFarm))
        let got = await server.got
        XCTAssertEqual(got, [], "said to be unsent, so it does not go later")
    }

    /// The farm's messages are paused: one more would only be refused.
    func testAPausedBudgetIsWaitedFor() async {
        XCTAssertTrue(RateLimitPause.messages.absorb(
            APIClient.APIError.http(status: 429, code: nil, message: nil, retryAfterSeconds: 60)))
        let server = Server()
        let queue = makeQueue(server, reached: true)
        let outcome = await makeReply(queue, limit: .milliseconds(200)).answer(words, link: link)
        XCTAssertEqual(outcome, .waiting)
        let got = await server.got
        XCTAssertEqual(got, [])
        queue.reset()
    }

    /// The composer keeps the words and does not send them; so does this.
    func testATooLongAnswerIsKeptWholeAndNotSent() async {
        let server = Server()
        let queue = makeQueue(server, reached: true)
        let long = String(repeating: "ж", count: MessageBody.maxLength + 1)
        let outcome = await makeReply(queue).answer(long, link: link)
        XCTAssertEqual(outcome, .refused("Съобщението не е изпратено. Съобщението е твърде дълго."))
        XCTAssertEqual(kept().messages.map(\.text), [long])
        let got = await server.got
        XCTAssertEqual(got, [])
    }

    // MARK: - What is said

    func testEveryNoticeIsASentenceInBulgarian() {
        let said: [NotificationReply.Outcome] = [
            .refused(WaitingMessages.unavailableNote), .refused(NotificationReply.unknownFarm), .waiting, .unclear,
            .signedOut, .notYours, .sessionEnded,
        ]
        for outcome in said {
            for kept in [true, false] {
                guard let notice = NotificationReply.notice(for: outcome, kept: kept) else {
                    XCTFail("\(outcome) is not said")
                    continue
                }
                XCTAssertTrue(UserMessage.isBulgarianSentence(notice), notice)
            }
        }
        XCTAssertNotEqual(NotificationReply.notice(for: .waiting, kept: true),
                          NotificationReply.notice(for: .waiting, kept: false), "kept nowhere is said")
        // Each of these leaves nothing in «Съобщения», and says so.
        for lost in [NotificationReply.Outcome.signedOut, .notYours, .sessionEnded] {
            let notice = NotificationReply.notice(for: lost, kept: true) ?? ""
            XCTAssertTrue(notice.contains("не е запазен"), notice)
            XCTAssertFalse(notice.contains("Излязохте"), "the server may have ended it")
        }
        XCTAssertEqual(NotificationReply.noticeLink(for: .waiting, link: link), link)
        XCTAssertNil(NotificationReply.noticeLink(for: .notYours, link: link))
    }

    // MARK: - The app's own wiring

    /// UIKit stops the app when it is called back off the main thread, and
    /// does nothing for it any more when it is called back too early.
    func testIOSIsToldOnceOnTheMainThreadAfterTheWork() async {
        @MainActor final class Seen { var worked = false }
        let seen = Seen()
        // Resumed twice, a checked continuation stops the test.
        await withCheckedContinuation { told in
            PushAppDelegate.finish({
                XCTAssertTrue(Thread.isMainThread)
                XCTAssertTrue(MainActor.assumeIsolated { seen.worked }, "told before it was over")
                told.resume()
            }, after: {
                // Leaves the main thread, as a send does.
                await Task.detached { try? await Task.sleep(for: .milliseconds(20)) }.value
                seen.worked = true
            })
        }
    }

    /// iOS's response cannot be made in a test, so these read the source.
    func testTheDelegateRegistersTheCategoryAndSendsNothingItself() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        func source(_ path: String) throws -> String {
            SignOutHygieneTests.code(try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8))
        }
        let delegate = try source("Agrent/Core/PushAppDelegate.swift")
        let launch = try XCTUnwrap(delegate.range(of: "didFinishLaunchingWithOptions"), "positive control")
        let registered = try XCTUnwrap(delegate.range(of: "setNotificationCategories(NotificationChoice.categories)"))
        let next = try XCTUnwrap(delegate.range(of: "didRegisterForRemoteNotificationsWithDeviceToken"))
        XCTAssertTrue(launch.lowerBound < registered.lowerBound && registered.lowerBound < next.lowerBound,
                      "a launch in the background registers it too")
        XCTAssertTrue(delegate.contains("PushInbox.shared.receive(link: link)"), "a tap opens as before")
        XCTAssertTrue(delegate.contains("await NotificationReply.handle("), "awaited, so iOS is told when it is over")
        let received = try XCTUnwrap(delegate.range(of: "didReceive response: UNNotificationResponse"))
        XCTAssertTrue(delegate[received.upperBound...].hasPrefix(",\n        withCompletionHandler completionHandler:"),
                      "the async form calls iOS back off the main thread, which stops the app")
        XCTAssertTrue(delegate.contains("Self.finish(completionHandler)"))
        XCTAssertEqual(delegate.components(separatedBy: "Task {").count, 2, "only the one that calls iOS back")

        let reply = try source("Agrent/DirectMessages/NotificationReply.swift")
        XCTAssertTrue(reply.contains("queue.send(entry)"), "positive control")
        for sender in ["DirectMessagesAPI", "APIClient.shared", "URLSession", "markRead"] {
            XCTAssertFalse(reply.contains(sender), "a second way out: \(sender)")
        }
    }
}
