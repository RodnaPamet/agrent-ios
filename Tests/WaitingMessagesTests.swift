import XCTest
@testable import Agrent

/// «Чака сигнал» (agri-saas #3859, OD7): what waits, what goes by itself, and
/// what is handed back to the person. The network and the signal are the
/// test's; nothing is sent.
@MainActor
final class WaitingMessagesTests: XCTestCase {

    /// What each attempt answers, in turn; success when none is left.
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

    @MainActor
    private final class Kept {
        var texts: [String] = []
        var keys: [MessageSendKey] = []
    }

    private func entry(_ text: String, in conversation: String = "c1") -> WaitingMessages.Entry {
        .init(conversationID: conversation, text: text, replyTo: nil, farmSlug: "my-farm",
              key: MessageSendKey(), writtenAt: Date(timeIntervalSince1970: 1))
    }

    private func refusal(_ status: Int) -> APIClient.APIError { .http(status: status, code: nil, message: nil) }

    private var noSignal: URLError { URLError(.notConnectedToInternet) }

    override func setUp() async throws { RateLimitPause.messages.reset() }
    override func tearDown() async throws { RateLimitPause.messages.reset() }

    func testTheyGoInTheOrderWritten() async {
        let server = Server()
        let queue = WaitingMessages(send: { try await server.take($0) }, signal: { _ in })
        queue.add(entry("първо"))
        queue.add(entry("второ"))
        XCTAssertTrue(queue.isHolding("c1"))
        XCTAssertFalse(queue.isHolding("c2"))
        await queue.sending?.value
        let got = await server.got.map(\.text)
        XCTAssertEqual(got, ["първо", "второ"])
        XCTAssertEqual(queue.entries, [])
        XCTAssertNil(queue.sending, "the next one starts it again")
    }

    /// No limit on attempts that never left, and one key through all of them.
    func testWithNoSignalItWaitsUnderOneKey() async {
        let server = Server(Array(repeating: noSignal, count: 12))
        let queue = WaitingMessages(send: { try await server.take($0) }, signal: { _ in })
        queue.add(entry("ще вали ли"))
        await queue.sending?.value
        let keys = await server.got.map(\.key.value)
        XCTAssertEqual(keys.count, 13)
        XCTAssertEqual(Set(keys).count, 1)
        XCTAssertEqual(queue.entries, [])
    }

    func testARefusalIsHandedBackAndCanBeSentAgain() async {
        let server = Server([refusal(403)])
        let queue = WaitingMessages(send: { try await server.take($0) }, signal: { _ in })
        queue.add(entry("здравейте"))
        await queue.sending?.value
        guard case .failed(let why)? = queue.entries.first?.state else { return XCTFail("a refusal was retried") }
        XCTAssertTrue(why.hasPrefix("Съобщението не е изпратено."), why)
        XCTAssertFalse(queue.isHolding("c1"), "a failed one does not hold the next")

        queue.retry(queue.entries[0].id)
        await queue.sending?.value
        XCTAssertEqual(queue.entries, [])
        let keys = await server.got.map(\.key.value)
        XCTAssertEqual(Set(keys).count, 1)
    }

    func testAnUnclearAnswerIsTriedAFewTimesThenSaid() async {
        let server = Server(Array(repeating: URLError(.timedOut), count: 20))
        let queue = WaitingMessages(send: { try await server.take($0) }, signal: { _ in })
        queue.add(entry("здравейте"))
        await queue.sending?.value
        let count = await server.got.count
        XCTAssertEqual(count, WaitingMessages.maxUnknown)
        XCTAssertEqual(queue.entries.first?.state, .failed(ChatPolicy.waitingUnknown))
    }

    /// One 429 closes the farm's budget: the rest wait for it rather than be
    /// refused one by one, and the order is kept.
    func testAClosedBudgetHoldsTheWholeList() async {
        let server = Server([APIClient.APIError.http(status: 429, code: nil, message: nil, params: nil, retryAfterSeconds: 1)])
        let queue = WaitingMessages(send: { try await server.take($0) }, signal: { _ in })
        queue.add(entry("първо"))
        queue.add(entry("второ"))
        await queue.sending?.value
        let got = await server.got.map(\.text)
        XCTAssertEqual(got, ["първо", "първо", "второ"])
        XCTAssertEqual(queue.entries, [])
    }

    /// The other person may be reading it already, so it neither says «Чака
    /// сигнал» nor offers to be deleted, until the app gives up finding out.
    func testOneThatMayHaveArrivedIsNotDeletable() {
        var waiting = entry("здравейте")
        XCTAssertTrue(waiting.mayDelete)
        waiting.failed(with: noSignal)
        XCTAssertTrue(waiting.mayDelete, "it never left")
        waiting.failed(with: URLError(.timedOut))
        XCTAssertEqual(waiting.state, .waiting)
        XCTAssertTrue(waiting.mayHaveArrived)
        XCTAssertFalse(waiting.mayDelete)
        for _ in 1..<WaitingMessages.maxUnknown { waiting.failed(with: URLError(.timedOut)) }
        XCTAssertEqual(waiting.state, .failed(ChatPolicy.waitingUnknown))
        XCTAssertTrue(waiting.mayDelete)
    }

    /// The assistant's card says «Изпратено» for what has gone.
    func testAPreparedMessageDoesNotWait() {
        let queue = WaitingMessages(send: { _ in nil }, signal: { _ in try? await Task.sleep(for: .seconds(3600)) })
        let store = DirectConversationStore(conversationID: "c1", me: "me", queue: queue)
        store.keepsWithoutSignal = false
        XCTAssertFalse(store.chat.hooks.keep("здравейте", nil, MessageSendKey()))
        XCTAssertEqual(store.waiting, [])
        store.keepsWithoutSignal = true
        XCTAssertTrue(store.chat.hooks.keep("здравейте", nil, MessageSendKey()), "positive control")
        XCTAssertEqual(store.waiting.map(\.text), ["здравейте"])
        queue.reset()
    }

    /// One person's messages are never sent as the next one.
    func testSigningOutDropsThem() async {
        let server = Server()
        let queue = WaitingMessages(send: { try await server.take($0) },
                                    signal: { _ in try? await Task.sleep(for: .seconds(3600)) })
        queue.add(entry("здравейте"))
        let task = queue.sending
        queue.reset()
        await task?.value
        XCTAssertEqual(queue.entries, [])
        let got = await server.got
        XCTAssertEqual(got, [])
    }

    func testADeletedOneIsNotSent() async {
        let server = Server()
        let (waits, gate) = AsyncStream<Void>.makeStream()
        let queue = WaitingMessages(send: { try await server.take($0) }, signal: { _ in
            for await _ in waits { return }
        })
        queue.add(entry("грешка"))
        queue.remove(queue.entries[0].id)
        gate.finish()
        await queue.sending?.value
        let got = await server.got
        XCTAssertEqual(got, [])
    }

    // MARK: - What the composer hands over

    /// Taken BEFORE the first attempt, and the field is free at once.
    func testASurfaceThatKeepsItSendsIt() async {
        let transport = FakeChatTransport()
        let engine = ChatEngine(threadID: "c1", transport: transport)
        let kept = Kept()
        engine.hooks.keep = { text, _, key in kept.texts.append(text); kept.keys.append(key); return true }
        engine.draft = "здравейте"
        await engine.send()
        XCTAssertEqual(kept.texts, ["здравейте"])
        XCTAssertEqual(transport.sends, [], "not from the screen as well")
        XCTAssertEqual(engine.draft, "")
        XCTAssertNil(engine.sendFailure)
        engine.draft = "здравейте"
        await engine.send()
        XCTAssertNotEqual(kept.keys.first, kept.keys.last, "the same words again are another message")
    }

    /// A later refusal says nothing of the attempt before it.
    func testARefusalAfterALostAnswerDoesNotSayItWasNotSent() async {
        let refusals: [Error] = [refusal(400), refusal(404), refusal(426),
                                 APIClient.APIError.http(status: 401, code: "TOKEN_REFRESH_FAILED", message: nil)]
        for error in refusals {
            let server = Server([URLError(.timedOut), error])
            let queue = WaitingMessages(send: { try await server.take($0) }, signal: { _ in })
            queue.add(entry("здравейте"))
            await queue.sending?.value
            guard case .failed(let why)? = queue.entries.first?.state else { return XCTFail("\(error) was retried") }
            XCTAssertTrue(why.hasPrefix("Не е ясно дали"), why)
            XCTAssertTrue(why.hasSuffix("."), why)
            XCTAssertFalse(why.contains("не е изпратено"), why)
            XCTAssertEqual(queue.note(for: "c1")?.failed, true)
            XCTAssertEqual(queue.note(for: "c1")?.text.contains("неизпратено"), false)
            XCTAssertEqual(queue.entries.first?.mayDelete, true, "or it could never be put away")
        }
        // Positive control: refused at once, it did not go.
        let server = Server([refusal(400)])
        let queue = WaitingMessages(send: { try await server.take($0) }, signal: { _ in })
        queue.add(entry("здравейте"))
        await queue.sending?.value
        XCTAssertEqual(queue.note(for: "c1")?.text, "Има неизпратено съобщение")
    }

    /// The first attempt does not wait for what is stuck elsewhere, and what is
    /// written after it in the same conversation waits for its answer.
    func testTheFirstAttemptGoesAtOnceAndHoldsItsConversation() async throws {
        let server = Server()
        let (answers, answer) = AsyncStream<Void>.makeStream()
        let queue = WaitingMessages(send: { entry in
            _ = try await server.take(entry)
            if entry.text == "първо" { for await _ in answers {} }
            return "m-1"
        }, signal: { _ in try? await Task.sleep(for: .seconds(3600)) })
        queue.add(entry("заседнало", in: "c2"))
        queue.send(entry("първо"))
        let first = try XCTUnwrap(queue.firsts.values.first)
        for _ in 0..<200 {
            if await !server.got.isEmpty { break }
            try await Task.sleep(for: .milliseconds(10))
        }
        queue.send(entry("второ"))
        XCTAssertEqual(queue.entries(in: "c1").map(\.state), [.sending, .waiting])
        let before = await server.got.map(\.text)
        XCTAssertEqual(before, ["първо"])
        answer.finish()
        await first.value
        XCTAssertEqual(queue.sent(in: "c1").map(\.text), ["първо"], "shown until the page has it")
        XCTAssertEqual(queue.sent(in: "c1").first?.mayDelete, false)
        XCTAssertTrue(queue.isHolding("c1"), "the second still has to go")
        func page(_ messages: [DirectMessage]) -> DirectConversation {
            DirectConversation(id: "c1", state: .accepted, openedByMe: true, messages: messages, olderCursor: nil)
        }
        queue.opened(page([]))
        XCTAssertEqual(queue.sent(in: "c1").count, 1, "read before the message was stored")
        queue.opened(page([]))
        XCTAssertEqual(queue.sent(in: "c1"), [], "but it does not stay for ever")
        queue.reset()
    }

    func testAPageWithTheMessageTakesItsPlace() async {
        let queue = WaitingMessages(send: { _ in "m-1" }, signal: { _ in })
        queue.send(entry("здравейте"))
        await queue.firsts.values.first?.value
        XCTAssertEqual(queue.sent(in: "c1").count, 1, "positive control")
        queue.opened(DirectConversation(
            id: "c1", state: .accepted, openedByMe: true,
            messages: [DirectMessage(id: "m-1", mine: true, body: "здравейте", createdAt: Date(timeIntervalSince1970: 1))],
            olderCursor: nil))
        XCTAssertEqual(queue.sent(in: "c1"), [])
    }

    func testOneSentAsThePersonSignsOutDoesNotGo() async {
        let server = Server()
        let queue = WaitingMessages(send: { try await server.take($0) }, signal: { _ in })
        queue.send(entry("здравейте"))
        let first = queue.firsts.values.first
        queue.reset()
        await first?.value
        let got = await server.got
        XCTAssertEqual(got, [])
        XCTAssertEqual(queue.sent(in: "c1"), [])
    }

    /// Said once, when it turns out that there is no signal, and not at every
    /// later attempt.
    func testThatItWaitsIsSaidOnce() async {
        let server = Server([noSignal])
        let queue = WaitingMessages(send: { try await server.take($0) },
                                    signal: { _ in try? await Task.sleep(for: .seconds(3600)) })
        let store = DirectConversationStore(conversationID: "c1", me: "me", queue: queue)
        queue.send(entry("здравейте"))
        XCTAssertNil(store.nowWaiting, "on its way")
        await queue.firsts.values.first?.value
        XCTAssertEqual(store.nowWaiting?.status, ChatWords.waiting)
        queue.reset()
        XCTAssertNil(store.nowWaiting)
    }

    /// «Няма да бъде получено два пъти» holds for the same message under the
    /// same key: not once it answers another message, or carries a photo.
    func testThePromiseGoesWhenTheMessageChanges() async {
        let transport = FakeChatTransport()
        let engine = ChatEngine(threadID: "c1", transport: transport)
        engine.draft = "здравейте"
        transport.sendErrors = [URLError(.timedOut), URLError(.timedOut)]
        await engine.send()
        XCTAssertEqual(engine.sendFailure, ChatPolicy.sendUnknown)
        engine.reply(to: DirectMessage(id: "m1", mine: false, body: "Колко?", createdAt: Date(timeIntervalSince1970: 1)))
        XCTAssertEqual(engine.sendFailure, ChatPolicy.earlierUnknown)
        await engine.send()
        XCTAssertEqual(engine.sendFailure, ChatPolicy.sendUnknown)
        engine.nextIsAnotherMessage()
        XCTAssertEqual(engine.sendFailure, ChatPolicy.earlierUnknown)
        XCTAssertNotEqual(transport.sends.first?.key, transport.sends.last?.key)
    }

    /// Nothing under a sheet has been read, and a mark is what the other
    /// person is told «Видяно» by.
    func testACoveredConversationIsNotMarkedUntilItIsSeen() async throws {
        func theirs(_ id: String, _ second: TimeInterval) -> DirectMessage {
            DirectMessage(id: id, mine: false, body: id, createdAt: Date(timeIntervalSince1970: second))
        }
        let transport = FakeChatTransport()
        transport.page.messages = [theirs("m1", 1)]
        let engine = ChatEngine(threadID: "c1", transport: transport)
        let screen = Task { await engine.run() }
        defer { screen.cancel() }
        for _ in 0..<200 where transport.marks.isEmpty { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertEqual(transport.marks.count, 1, "opened, and seen")

        engine.covered = true
        transport.page.messages.append(theirs("m2", 2))
        await engine.refresh()
        transport.page.messages.append(theirs("m3", 3))
        await engine.refresh()
        XCTAssertEqual(engine.messages.count, 3, "it is still read from the server")
        XCTAssertEqual(transport.marks.count, 1, "marked under a sheet")

        engine.covered = false
        await engine.uncovered()
        XCTAssertEqual(transport.marks.count, 2)
        XCTAssertEqual(transport.marks.last, Date(timeIntervalSince1970: 3))

        engine.covered = true
        engine.covered = false
        await engine.uncovered()
        XCTAssertEqual(transport.marks.count, 2, "nothing came, nothing to mark")

        // The one a request owes once it is accepted.
        engine.covered = true
        await engine.markReadAgain()
        XCTAssertEqual(transport.marks.count, 2, "marked under a sheet")
        engine.covered = false
        await engine.uncovered()
        XCTAssertEqual(transport.marks.count, 3)
    }

    /// «Добре», its answer lost, and later another «Добре»: a second message,
    /// not a repeat the server would answer without storing it.
    func testTheSameWordLaterIsAnotherMessage() async {
        let transport = FakeChatTransport()
        let engine = ChatEngine(threadID: "c1", transport: transport)
        transport.sendErrors = [URLError(.timedOut), URLError(.timedOut), URLError(.timedOut)]
        engine.draft = "Добре"
        await engine.send()
        await engine.send()
        XCTAssertEqual(transport.sends[0].key, transport.sends[1].key, "positive control: a retry keeps it")
        engine.draft = " "
        XCTAssertEqual(engine.sendFailure, ChatPolicy.earlierUnknown)
        engine.draft = "Добре"
        await engine.send()
        XCTAssertNotEqual(transport.sends[2].key, transport.sends[1].key)
        engine.nextIsAnotherMessage()
        await engine.send()
        XCTAssertNotEqual(transport.sends[3].key, transport.sends[2].key, "a photo was attached in between")
    }

    /// The lost one shows up: finished as if answered. Its text left in the
    /// field would be sent a second time.
    func testAMessageThatArrivedAfterAllLeavesTheField() async {
        func mine(_ id: String, _ second: TimeInterval) -> DirectMessage {
            DirectMessage(id: id, mine: true, body: "Добре", createdAt: Date(timeIntervalSince1970: second))
        }
        let transport = FakeChatTransport()
        transport.page.messages = [mine("old", 1)]
        let engine = ChatEngine(threadID: "c1", transport: transport)
        await engine.refresh()
        transport.sendErrors = [URLError(.timedOut)]
        engine.draft = "Добре"
        await engine.send()
        await engine.refresh()
        XCTAssertEqual(engine.draft, "Добре", "the old one proves nothing")
        XCTAssertEqual(engine.sendFailure, ChatPolicy.sendUnknown)

        transport.page.messages.append(mine("new", 2))
        await engine.refresh()
        XCTAssertEqual(engine.draft, "")
        XCTAssertNil(engine.sendFailure)
        engine.draft = "Добре"
        await engine.send()
        XCTAssertNotEqual(transport.sends.first?.key, transport.sends.last?.key)
    }

    /// The poll had it before the wait ran out, which is the usual order.
    func testAMessageAPollBroughtDuringTheSendIsSent() async {
        let transport = FakeChatTransport()
        let engine = ChatEngine(threadID: "c1", transport: transport)
        await engine.refresh()
        transport.sendErrors = [URLError(.timedOut)]
        transport.whileSending = {
            transport.page.messages = [DirectMessage(id: "m1", mine: true, body: "Добре",
                                                     createdAt: Date(timeIntervalSince1970: 1))]
            await engine.refresh()
        }
        engine.draft = "Добре"
        await engine.send()
        XCTAssertEqual(engine.draft, "")
        XCTAssertNil(engine.sendFailure)
        XCTAssertEqual(engine.sendFeedback.outcome, .saved)
    }

    /// Emptied while it was on its way: the key is gone, so no promise that
    /// writing it again is safe.
    func testEmptyingTheFieldDuringASendMakesNoPromise() async {
        let transport = FakeChatTransport()
        let engine = ChatEngine(threadID: "c1", transport: transport)
        transport.sendErrors = [URLError(.timedOut)]
        transport.whileSending = { engine.draft = "" }
        engine.draft = "Добре"
        await engine.send()
        XCTAssertEqual(engine.sendFailure, ChatPolicy.earlierUnknown)
    }

    /// Two alike: the first, answered but not shown yet, is not taken for
    /// the second, whose answer was lost.
    func testAnAnsweredMessageIsNotTakenForALostOne() async {
        let transport = FakeChatTransport()
        let engine = ChatEngine(threadID: "c1", transport: transport)
        await engine.refresh()
        transport.newestError = URLError(.timedOut)
        engine.draft = "Да"
        await engine.send()
        XCTAssertEqual(engine.draft, "", "positive control: the first was answered")
        transport.sendErrors = [URLError(.timedOut)]
        engine.draft = "Да"
        await engine.send()
        transport.newestError = nil
        transport.page.messages = [DirectMessage(id: "m1", mine: true, body: "Да",
                                                 createdAt: Date(timeIntervalSince1970: 1))]
        await engine.refresh()
        XCTAssertEqual(engine.draft, "Да", "the second is not lost without a word")
        XCTAssertEqual(engine.sendFailure, ChatPolicy.sendUnknown)
    }

    /// Борса keeps nothing: the text stays in the field, as before.
    func testASurfaceThatKeepsNothingIsUnchanged() async {
        let transport = FakeChatTransport()
        let engine = ChatEngine(threadID: "c1", transport: transport)
        engine.draft = "без сигнал"
        transport.sendErrors = [noSignal]
        await engine.send()
        XCTAssertEqual(engine.draft, "без сигнал")
        XCTAssertEqual(engine.sendFailure?.hasPrefix("Съобщението не е изпратено."), true)
    }
}
