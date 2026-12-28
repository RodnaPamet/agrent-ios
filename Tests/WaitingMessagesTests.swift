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
        func take(_ entry: WaitingMessages.Entry) throws {
            got.append(entry)
            if !answers.isEmpty, let error = answers.removeFirst() { throw error }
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

    /// The farm's budget: the person sends it again, not the app.
    func testTooManyMessagesPausesTheComposerAndIsHandedBack() async {
        let server = Server([APIClient.APIError.http(status: 429, code: nil, message: nil, params: nil, retryAfterSeconds: 60)])
        let queue = WaitingMessages(send: { try await server.take($0) }, signal: { _ in })
        queue.add(entry("здравейте"))
        await queue.sending?.value
        XCTAssertTrue(RateLimitPause.messages.isPaused)
        guard case .failed? = queue.entries.first?.state else { return XCTFail("a 429 was retried by the app") }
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

    func testOnlyATextThatNeverLeftIsKept() async {
        let transport = FakeChatTransport()
        let engine = ChatEngine(threadID: "c1", transport: transport)
        let kept = Kept()
        engine.hooks.keep = { text, _, key in kept.texts.append(text); kept.keys.append(key); return true }

        engine.draft = "без сигнал"
        transport.sendErrors = [noSignal]
        await engine.send()
        XCTAssertEqual(kept.texts, ["без сигнал"])
        XCTAssertEqual(kept.keys.first, transport.sends.first?.key, "the key it was tried under")
        XCTAssertEqual(engine.draft, "")
        XCTAssertNil(engine.sendFailure)

        engine.draft = "изгубен отговор"
        transport.sendErrors = [URLError(.timedOut)]
        await engine.send()
        XCTAssertEqual(kept.texts.count, 1, "it may have arrived: not one that waits for signal")
        XCTAssertEqual(engine.draft, "изгубен отговор")
        XCTAssertNotNil(engine.sendFailure)
    }

    func testANewMessageGoesBehindTheWaitingOnes() async {
        let transport = FakeChatTransport()
        let engine = ChatEngine(threadID: "c1", transport: transport)
        let kept = Kept()
        engine.hooks.holding = { true }
        engine.hooks.keep = { text, _, _ in kept.texts.append(text); return true }
        engine.draft = "второ"
        await engine.send()
        XCTAssertEqual(kept.texts, ["второ"])
        XCTAssertEqual(transport.sends, [])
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
