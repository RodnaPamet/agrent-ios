import CryptoKit
import XCTest
@testable import Agrent

/// The one thing of messaging that may be on the disk (#145, owner,
/// 2026-12-28): my own unsent messages and the names of my conversations.
/// The folder and the key are the test's own, never the simulator's.
@MainActor
final class MessageVaultTests: XCTestCase {

    /// A Keychain that is a variable, and can be locked.
    private final class Keys: @unchecked Sendable {
        private let lock = NSLock()
        private var stored: Data?
        private var isLocked = false
        private var refuses = false

        var key: Data? { lock.withLock { stored } }
        func setLocked(_ value: Bool) { lock.withLock { isLocked = value } }
        func refuse() { lock.withLock { refuses = true } }

        var store: MessageVault.KeyStore {
            .init(
                load: { self.found() },
                save: { self.take($0) },
                delete: { self.drop() })
        }

        private func found() -> MessageVault.KeyStore.Found {
            lock.lock()
            defer { lock.unlock() }
            if isLocked { return .locked }
            guard let stored else { return .missing }
            return .key(stored)
        }

        private func take(_ key: Data) -> Bool {
            lock.lock()
            defer { lock.unlock() }
            if refuses { return false }
            stored = key
            return true
        }

        private func drop() { lock.withLock { stored = nil } }
    }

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

    private let me = "user-me-0001"
    private let keys = Keys()
    private var vault: MessageVault!

    override func setUp() async throws {
        RateLimitPause.messages.reset()
        vault = MessageVault(directoryName: "MessageVaultTests-\(UUID().uuidString)", keys: keys.store)
    }

    override func tearDown() async throws {
        RateLimitPause.messages.reset()
        vault.erase()
    }

    private let theirWords = "думи на другия човек"

    private func entry(_ text: String, answering: Bool = false) -> WaitingMessages.Entry {
        let theirs = DirectMessage(id: "m-7", mine: false, body: theirWords, createdAt: Date(timeIntervalSince1970: 0))
        return .init(conversationID: "c1", name: "Тестова ферма", text: text, replyTo: answering ? theirs : nil,
                     farmSlug: "my-farm", key: MessageSendKey(), writtenAt: Date(timeIntervalSince1970: 1))
    }

    /// The app as one launch finds it. `reached` false never gets a signal.
    private func launch(_ server: Server = Server(), reached: Bool = false, as owner: String? = nil) -> WaitingMessages {
        let owner = owner ?? me
        let queue = WaitingMessages(
            send: { try await server.take($0) },
            signal: { _ in if !reached { try? await Task.sleep(for: .seconds(3600)) } },
            vault: vault, currentOwner: { owner })
        queue.resume()
        return queue
    }

    /// The process ends: nothing is reset, the attempt in flight just stops.
    private func kill(_ queue: WaitingMessages) {
        queue.sending?.cancel()
        queue.firsts.values.forEach { $0.cancel() }
    }

    private func row(_ id: String, name: String, awaiting: Bool? = false, at seconds: Double = 5) -> DirectInboxItem {
        DirectInboxItem(id: id, lastMessageAt: Date(timeIntervalSince1970: seconds), unread: false, awaitingMyAnswer: awaiting,
                        title: theirWords,
                        counterparty: DmCounterparty(userId: nil, identity: .init(displayName: name, farmName: nil)))
    }

    // MARK: - Across launches

    func testItOutlivesTheAppAndGoesOnceUnderItsFirstKey() async {
        let first = launch()
        first.add(entry("първо"))
        first.add(entry("второ"))
        let written = first.entries.map(\.id)
        XCTAssertFalse(first.isUnkept)
        kill(first)

        let server = Server()
        let second = launch(server, reached: true)
        XCTAssertEqual(second.entries.map(\.text), ["първо", "второ"])
        await second.sending?.value
        let got = await server.got
        XCTAssertEqual(got.map(\.key.value), written, "in order, each under the key it was written with")
        XCTAssertEqual(got.map(\.farmSlug), ["my-farm", "my-farm"])
        XCTAssertEqual(vault.read(for: me), .nothing, "sent, so nothing of it is left")

        let third = launch(server, reached: true)
        XCTAssertEqual(third.entries, [])
        let again = await server.got.count
        XCTAssertEqual(again, 2)
    }

    func testADiscardedOneIsGoneFromTheDisk() {
        let queue = launch()
        queue.add(entry("грешка"))
        guard case .kept = vault.read(for: me) else { return XCTFail("positive control: it was kept") }
        queue.remove(queue.entries[0].id)
        XCTAssertEqual(vault.read(for: me), .nothing)
        kill(queue)
    }

    /// Written down BEFORE the attempt: the app may end during it.
    func testOneCaughtOnItsWayMayHaveArrived() async {
        let (hangs, gate) = AsyncStream<Void>.makeStream()
        let started = expectation(description: "on its way")
        let first = WaitingMessages(send: { _ in
            started.fulfill()
            for await _ in hangs {}
            throw CancellationError()
        }, signal: { _ in }, vault: vault, currentOwner: { [me] in me })
        first.resume()
        first.add(entry("здравейте"))
        await fulfillment(of: [started], timeout: 5)
        kill(first)

        let second = launch()
        XCTAssertEqual(second.entries.first?.state, .waiting)
        XCTAssertEqual(second.entries.first?.mayHaveArrived, true, "«Чака сигнал» would be untrue")
        XCTAssertEqual(second.entries.first?.unknown, 1)
        kill(second)
        gate.finish()
    }

    func testARefusedOneIsStillShownAndNotTriedAgain() async {
        let server = Server([APIClient.APIError.http(status: 404, code: nil, message: nil)])
        let first = launch(server, reached: true)
        first.add(entry("здравейте"))
        await first.sending?.value
        let state = first.entries.first?.state
        XCTAssertEqual(state, .failed(WaitingMessages.unavailableNote))

        let second = launch(server, reached: true)
        XCTAssertNil(second.sending)
        XCTAssertEqual(second.entries.first?.state, state)
        XCTAssertEqual(second.unlisted(besides: []), [.init(id: "c1", name: "Тестова ферма")],
                       "listed though the server no longer does")
        let count = await server.got.count
        XCTAssertEqual(count, 1)
    }

    /// The server was still storing the first attempt.
    func testAConflictIsNotARefusal() async {
        let server = Server([URLError(.timedOut), APIClient.APIError.http(status: 409, code: "CONFLICT", message: nil)])
        let queue = launch(server, reached: true)
        queue.add(entry("здравейте"))
        await queue.sending?.value
        XCTAssertEqual(queue.entries, [])
        let keys = await server.got.map(\.key.value)
        XCTAssertEqual(keys.count, 3)
        XCTAssertEqual(Set(keys).count, 1)
    }

    // MARK: - What is on the disk

    func testNothingTheOtherPersonWroteIsKept() throws {
        let queue = launch()
        queue.remember([row("c1", name: "Тестова ферма")])
        queue.add(entry("моите думи", answering: true))
        kill(queue)
        guard case .kept(let kept) = vault.read(for: me) else { return XCTFail("nothing was kept") }
        let plain = try XCTUnwrap(String(data: JSONEncoder().encode(kept), encoding: .utf8))
        XCTAssertTrue(plain.contains("моите думи"), "positive control")
        XCTAssertTrue(plain.contains("m-7"), "which message it answers goes with it")
        XCTAssertFalse(plain.contains(theirWords))
    }

    func testTheFileIsEncryptedAndInNoBackup() throws {
        let queue = launch()
        queue.add(entry("plain words"))
        kill(queue)
        let file = vault.url(for: me)
        let raw = try Data(contentsOf: file)
        XCTAssertNil(raw.range(of: Data("plain words".utf8)))
        XCTAssertNil(raw.range(of: Data("my-farm".utf8)))
        XCTAssertFalse(file.lastPathComponent.contains(me))
        XCTAssertEqual(try vault.directory.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup, true)
    }

    func testAnotherPersonCannotOpenIt() throws {
        let queue = launch()
        queue.add(entry("моите думи"))
        kill(queue)
        XCTAssertEqual(launch(as: "user-other-0002").entries, [])
        // Not even handed over as theirs.
        try FileManager.default.copyItem(at: vault.url(for: me), to: vault.url(for: "user-other-0002"))
        XCTAssertEqual(vault.read(for: "user-other-0002"), .nothing)
        guard case .kept = vault.read(for: me) else { return XCTFail("positive control") }
    }

    func testSigningOutErasesTheFileAndTheKey() {
        let queue = launch()
        queue.remember([row("c1", name: "Тестова ферма")])
        queue.add(entry("моите думи"))
        XCTAssertNotNil(keys.key, "positive control")
        queue.reset()
        XCTAssertNil(keys.key)
        XCTAssertFalse(FileManager.default.fileExists(atPath: vault.directory.path))
        XCTAssertEqual(queue.conversations, [])
        XCTAssertEqual(launch().entries, [])
    }

    /// Before the phone's first unlock nothing can be read. That is not an
    /// empty file, and must not become one.
    func testALockedPhoneLosesNothing() {
        let first = launch()
        first.add(entry("преди"))
        kill(first)

        keys.setLocked(true)
        let second = launch()
        XCTAssertEqual(second.entries, [])
        second.add(entry("после"))
        XCTAssertTrue(second.isUnkept)
        keys.setLocked(false)
        second.resume()
        XCTAssertEqual(second.entries.map(\.text), ["преди", "после"])
        XCTAssertFalse(second.isUnkept)
        kill(second)
    }

    /// Then it still waits while the app is open, and its line says so.
    func testOneThatCannotBeKeptSaysSo() {
        keys.refuse()
        let queue = launch()
        queue.add(entry("здравейте"))
        XCTAssertEqual(queue.entries.count, 1)
        XCTAssertTrue(queue.isUnkept)
        XCTAssertFalse(FileManager.default.fileExists(atPath: vault.url(for: me).path))
        kill(queue)
    }

    // MARK: - The names

    func testTheNamesAreTheServersOwnListAsLastRead() {
        let first = launch()
        first.remember([row("c1", name: "Първа"), row("c2", name: "Втора"), row("c3", name: "Чужда заявка", awaiting: true)])
        let second = launch()
        XCTAssertEqual(second.listedUnread(switchedOff: false).map(\.name), ["Първа", "Втора"],
                       "a request still mine to answer is not one to write in")
        XCTAssertTrue(second.mayWrite(in: "c1"))
        XCTAssertFalse(second.mayWrite(in: "c3"))
        XCTAssertEqual(second.listedUnread(switchedOff: true), [])

        second.remember([row("c2", name: "Втора")])
        XCTAssertFalse(launch().mayWrite(in: "c1"), "gone from the server's list, gone from here")
        second.forgetNames()
        XCTAssertEqual(vault.read(for: me), .nothing)
    }

    func testAConversationThatIsGoneHandsItsMessagesBack() {
        let queue = launch()
        queue.remember([row("c1", name: "Първа")])
        queue.add(entry("здравейте"))
        XCTAssertEqual(queue.note(for: "c1"), .init(text: ChatWords.waiting, failed: false))
        queue.unavailable("c1")
        XCTAssertEqual(queue.entries.first?.state, .failed(WaitingMessages.unavailableNote))
        XCTAssertEqual(queue.note(for: "c1")?.failed, true)
        XCTAssertFalse(queue.mayWrite(in: "c1"))
        XCTAssertEqual(queue.listedUnread(switchedOff: false).map(\.id), ["c1"])
        kill(queue)
    }

    /// The server's list does not tell my unanswered request from an accepted
    /// conversation, and refuses a second message in it.
    func testMyOwnUnansweredRequestIsNotOfferedOnceSeen() {
        func page(_ state: DirectConversation.State) -> DirectConversation {
            DirectConversation(id: "c1", state: state, openedByMe: true,
                               messages: [DirectMessage(id: "m-1", mine: true, body: "здравейте", createdAt: Date(timeIntervalSince1970: 5))],
                               olderCursor: nil)
        }
        let first = launch()
        first.remember([row("c1", name: "Първа")])
        XCTAssertTrue(first.mayWrite(in: "c1"), "positive control")
        first.opened(page(.request))
        first.remember([row("c1", name: "Първа, преименувана")])
        let second = launch()
        XCTAssertFalse(second.mayWrite(in: "c1"))
        XCTAssertEqual(second.listedUnread(switchedOff: false), [])
        second.opened(page(.accepted))
        XCTAssertTrue(launch().mayWrite(in: "c1"))

        // Accepted and answered, seen in the list alone.
        second.opened(page(.request))
        XCTAssertFalse(second.mayWrite(in: "c1"), "positive control")
        second.remember([row("c1", name: "Първа, преименувана", at: 6)])
        XCTAssertTrue(launch().mayWrite(in: "c1"))
    }

    /// Handed back while the queue waited for its turn: it stays handed back.
    func testOneHandedBackWhileItWaitedIsNotSent() async {
        let server = Server()
        let (waits, gate) = AsyncStream<Void>.makeStream()
        let queue = WaitingMessages(send: { try await server.take($0) }, signal: { _ in for await _ in waits { return } })
        queue.add(entry("здравейте"))
        await Task.yield()
        queue.unavailable("c1")
        gate.finish()
        await queue.sending?.value
        let got = await server.got
        XCTAssertEqual(got, [])
        XCTAssertEqual(queue.entries.first?.state, .failed(WaitingMessages.unavailableNote))
    }

    /// A file that cannot be rewritten must not bring a discarded one back.
    func testADiscardedOneDoesNotComeBackWhenTheFileCannotBeWritten() {
        let queue = launch()
        queue.add(entry("грешка"))
        queue.add(entry("друго"))
        keys.setLocked(true)
        queue.remove(queue.entries[0].id)
        XCTAssertTrue(queue.isUnkept)
        XCTAssertEqual(queue.entries.map(\.text), ["друго"])
        keys.setLocked(false)
        XCTAssertEqual(vault.read(for: me), .nothing)
        kill(queue)
    }

    // MARK: - What the conversation hands over

    /// THE one that must not be lost: tapped, on its way with one bar, and the
    /// phone locked. Or the person went back and looks for it.
    func testTheFirstAttemptIsWrittenDownBeforeItIsMade() async {
        let (hangs, gate) = AsyncStream<Void>.makeStream()
        let started = expectation(description: "on its way")
        let first = WaitingMessages(send: { _ in
            started.fulfill()
            for await _ in hangs {}
            return nil
        }, signal: { _ in }, vault: vault, currentOwner: { [me] in me })
        first.resume()
        let store = DirectConversationStore(conversationID: "c1", title: "Тестова ферма", me: "me", queue: first)
        XCTAssertTrue(store.chat.hooks.keep("здравейте", nil, MessageSendKey()))
        XCTAssertNil(first.sending, "positive control: not the queue's own round")
        await fulfillment(of: [started], timeout: 5)
        XCTAssertEqual(first.entries.first?.state, .sending)
        let reopened = DirectConversationStore(conversationID: "c1", me: "me", queue: first)
        XCTAssertEqual(reopened.waiting.map(\.text), ["здравейте"], "back and in again: it is there")
        XCTAssertTrue(first.isHolding("c1"), "and a later one goes behind it")
        kill(first)

        let second = launch()
        XCTAssertEqual(second.entries.map(\.key), first.entries.map(\.key))
        XCTAssertEqual(second.entries.first?.mayHaveArrived, true)
        XCTAssertEqual(second.entries.first?.mayDelete, false)
        XCTAssertNotEqual(second.entries.first?.status, ChatWords.waiting)
        XCTAssertEqual(second.entries.first?.name, "Тестова ферма")
        kill(second)
        gate.finish()
    }

    /// One bar and no answer: more common in a field than «no network».
    func testALostAnswerIsAskedForAgainUnderItsKey() async {
        let server = Server([URLError(.timedOut)])
        let queue = launch(server, reached: true)
        queue.send(entry("здравейте"))
        await queue.firsts.values.first?.value
        await queue.sending?.value
        let keys = await server.got.map(\.key.value)
        XCTAssertEqual(keys.count, 2)
        XCTAssertEqual(Set(keys).count, 1)
        XCTAssertEqual(queue.entries, [])
        XCTAssertEqual(vault.read(for: me), .nothing, "what has gone is not kept, shown or not")
        XCTAssertEqual(queue.sent(in: "c1").count, 1)
        XCTAssertFalse(queue.hasUnsent)
    }

    // MARK: - A file of another version

    /// Sealed as the vault seals it, but with words of our own.
    private func seal(_ json: String) throws {
        let key = try XCTUnwrap(keys.key)
        let sealed = try AES.GCM.seal(Data(json.utf8), using: SymmetricKey(data: key), authenticating: Data(me.utf8))
        try XCTUnwrap(sealed.combined).write(to: vault.url(for: me))
    }

    func testAMessageThisVersionCannotReadIsCarriedAlong() throws {
        let first = launch()
        first.add(entry("моите думи"))
        kill(first)
        guard case .kept(var kept) = vault.read(for: me) else { return XCTFail("positive control") }
        let strange = JSONValue.object(["text": .string("от друга версия"), "kind": .number(7)])
        kept.unread = [strange]
        XCTAssertTrue(vault.write(kept, for: me))

        let second = launch()
        XCTAssertEqual(second.entries.map(\.text), ["моите думи"], "one that is not understood costs no other")
        second.remember([row("c1", name: "Първа")])
        second.remove(second.entries[0].id)
        kill(second)
        guard case .kept(let after) = vault.read(for: me) else { return XCTFail("it was written over") }
        XCTAssertEqual(after.unread, [strange])
        XCTAssertEqual(after.messages, [])
        XCTAssertTrue(launch().hasUnsent, "signing out would erase it, and says so")
    }

    func testAFileOfALaterFormatIsLeftAlone() throws {
        let first = launch()
        first.add(entry("моите думи"))
        kill(first)
        try seal("{\"format\":\(KeptMessages.format + 1),\"messages\":[]}")
        let file = try Data(contentsOf: vault.url(for: me))
        XCTAssertEqual(vault.read(for: me), .unreadable)
        let second = launch()
        XCTAssertTrue(second.hasUnsent)
        second.add(entry("ново"))
        XCTAssertTrue(second.isUnkept, "and its line says so")
        XCTAssertEqual(try Data(contentsOf: vault.url(for: me)), file)
        kill(second)

        // One without a format is this one, and what is missing is empty.
        try seal("{\"conversations\":[{\"id\":\"c1\",\"name\":\"Първа\"}]}")
        XCTAssertEqual(vault.read(for: me), .kept(KeptMessages(conversations: [.init(id: "c1", name: "Първа")])))
    }

    /// Their words may be left by a session the server refused, when the app
    /// ended before the erasing. Never for a phone that is only locked.
    func testALaunchWithNobodySignedInErasesThem() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        let auth = SignOutHygieneTests.code(
            try String(contentsOf: root.appendingPathComponent("Agrent/Auth/AuthClient.swift"), encoding: .utf8))
        let branch = try XCTUnwrap(auth.range(of: "else if TokenStore.isMissing {"))
        XCTAssertTrue(auth[branch.upperBound...].prefix(60).contains("SessionReset.startedSignedOut()"))
        let store = SignOutHygieneTests.code(
            try String(contentsOf: root.appendingPathComponent("Agrent/Auth/TokenStore.swift"), encoding: .utf8))
        XCTAssertTrue(store.contains("SecItemCopyMatching(query as CFDictionary, &item) == errSecItemNotFound"))
    }

    /// A send that fails after the person has gone is not taken in.
    func testNothingIsTakenInAfterTheQueueWasEmptied() {
        let queue = launch()
        let store = DirectConversationStore(conversationID: "c1", me: "me", queue: queue)
        queue.reset()
        XCTAssertFalse(store.chat.hooks.keep("здравейте", nil, MessageSendKey()))
        XCTAssertEqual(queue.entries, [])
        store.chat.hooks.newestPage(DirectConversation(
            id: "c1", state: .request, openedByMe: true,
            messages: [DirectMessage(id: "m-1", mine: true, body: "здравейте", createdAt: Date())], olderCursor: nil))
        XCTAssertEqual(queue.requests, [:])
    }

    // MARK: - The conversation with no signal

    func testNoSignalIsToldFromAnAnswer() async {
        let transport = FakeChatTransport()
        let engine = ChatEngine(threadID: "c1", transport: transport)
        transport.newestError = URLError(.notConnectedToInternet)
        await engine.refresh()
        XCTAssertTrue(engine.loadUnanswered)
        transport.newestError = APIClient.APIError.http(status: 500, code: nil, message: nil)
        await engine.refresh()
        XCTAssertFalse(engine.loadUnanswered)
    }

    /// A suspension keeps the session, so nothing else would erase them.
    func testASuspensionErasesThem() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        let auth = try String(contentsOf: root.appendingPathComponent("Agrent/Auth/AuthClient.swift"), encoding: .utf8)
        XCTAssertEqual(SignOutHygieneTests.code(auth).components(separatedBy: "SessionReset.accountSuspended()").count, 3,
                       "as it is seen, and at a launch on a suspended session")
    }
}
