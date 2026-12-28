import XCTest
@testable import Agrent

/// What «Изтриване на профила» says about work still on this phone
/// (agri-saas #3796): how many records, how many of them cannot go now, a way
/// to send them first — and never a word that they were sent when they were
/// not. Synthetic throughout; nothing here reaches a network, and nothing
/// here asks for a deletion.
@MainActor
final class UnsentWorkTests: XCTestCase {

    private var directories: [String] = []
    private var clock = Date(timeIntervalSince1970: 1_900_000_000)

    override func tearDown() async throws {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        for name in directories {
            try? FileManager.default.removeItem(at: support.appendingPathComponent(name))
        }
        directories = []
    }

    private final class Wire {
        var sent: [String] = []
        var owner: String? = "usr-a-0001"
        var answer: (PendingOperation) async throws -> Void = { _ in }
    }

    private func makeOutbox(_ wire: Wire) -> OutboxStore {
        let name = "UnsentWork-\(UUID().uuidString)"
        directories.append(name)
        return OutboxStore(queue: PendingOperations(directoryName: name), currentOwner: { wire.owner },
                           identify: {}, send: { item in
            wire.sent.append(item.id)
            try await wire.answer(item)
        })
    }

    private func record(owner: String = "usr-a-0001") -> PendingOperation {
        clock.addTimeInterval(1)
        return PendingOperation(
            id: "synthetic-\(Int(clock.timeIntervalSince1970))", locationID: "loc", ownerUserID: owner,
            parcelSummary: "SYNTH-1 · Пръскане", payload: Data(#"{"operationType":"SPRAY"}"#.utf8),
            createdAt: clock, attempts: 0, lastAttemptAt: nil, lastError: nil)
    }

    // MARK: - The count

    /// Nothing waiting, nothing said; and another person's records on the
    /// same phone are not this one's to be told about.
    func testNothingWaitingSaysNothing() async {
        let outbox = makeOutbox(Wire())
        XCTAssertNil(UnsentWork(outbox).sentence)
        await outbox.enqueue(record(owner: "usr-b-0002"))
        XCTAssertNil(UnsentWork(outbox).sentence, "another person's record was counted")
        await outbox.enqueue(record())
        XCTAssertEqual(UnsentWork(outbox).count, 1, "positive control: their own is")
    }

    /// The web's `unsent.waiting`, with «записи» for its «промени и снимки».
    func testTheSentenceIsTheWebs() async {
        let outbox = makeOutbox(Wire())
        await outbox.enqueue(record())
        await outbox.enqueue(record())
        XCTAssertEqual(UnsentWork(outbox).sentence,
                       "На това устройство има Ваша работа, която още не е изпратена (записи: 2), "
                       + "и ако изтриете профила си, тя няма да бъде изпратена.")
        XCTAssertEqual(UnsentWork.sendFirst, "Първо синхронизирай")
        XCTAssertEqual(UnsentWork.notAllSent,
                       "Не всичко беше изпратено. Можете да опитате отново или да продължите с изтриването.")
        XCTAssertEqual(UnsentWork.allSent, "Вашата работа, която чакаше на това устройство, е изпратена.")
        XCTAssertEqual(A11y.Spoken.sendUnsentFirst.first, UnsentWork.sendFirst,
                       "Voice Control's first name is not the button's")
    }

    /// A refused record is unsent all the same: counted, and said to be one
    /// that cannot go. The web's `waitingSomeStuck`.
    func testARefusedRecordIsCountedAsOneThatCannotGo() async {
        let wire = Wire()
        let outbox = makeOutbox(wire)
        let refused = record(), waiting = record()
        await outbox.enqueue(refused)
        await outbox.enqueue(waiting)
        wire.answer = { item in
            if item.id == refused.id {
                throw APIClient.APIError.http(status: 400, code: "BAD_REQUEST", message: nil)
            }
            throw URLError(.notConnectedToInternet)
        }
        let sentAll = await outbox.flushToTheEnd()
        XCTAssertEqual(sentAll, false)
        XCTAssertEqual(outbox.refused.map(\.id), [refused.id], "positive control: the server refused it")
        let work = UnsentWork(outbox)
        XCTAssertEqual([work.count, work.stuck], [2, 1])
        XCTAssertEqual(work.sentence,
                       "На това устройство има Ваша работа, която още не е изпратена "
                       + "(записи: 2, от тях в момента не могат да се изпратят: 1), "
                       + "и ако изтриете профила си, тя няма да бъде изпратена.")
    }

    /// A build the server refuses sends nothing, so nothing can go now, and
    /// the banner's reason stands where the button would be.
    func testARefusedBuildCanSendNothing() async {
        let outbox = makeOutbox(Wire())
        await outbox.enqueue(record())
        XCTAssertEqual(UnsentWork(outbox).stuck, 0, "positive control")
        XCTAssertNil(OutboxBanner.caption(for: outbox))
        outbox.absorbClientTooOld(APIClient.APIError.clientTooOld)
        XCTAssertEqual(UnsentWork(outbox).stuck, 1)
        XCTAssertEqual(OutboxBanner.caption(for: outbox), UserMessage.outboxClientTooOld)
    }

    // MARK: - Sending first

    func testSendingFirstEmptiesTheQueueAndSaysSo() async {
        let wire = Wire()
        let outbox = makeOutbox(wire)
        let one = record(), two = record()
        await outbox.enqueue(one)
        await outbox.enqueue(two)
        let sentAll = await outbox.flushToTheEnd()
        XCTAssertEqual(sentAll, true)
        XCTAssertEqual(wire.sent, [one.id, two.id])
        XCTAssertNil(UnsentWork(outbox).sentence)
        XCTAssertEqual(UnsentWork.outcome(sentAll: sentAll, count: outbox.pending.count, canSend: false),
                       UnsentWork.allSent)
    }

    /// Coming back to the app starts a pass of its own. Somebody who taps the
    /// button then waits for THAT one: an answer given at once would say «не
    /// всичко» about records on their way.
    func testSendingFirstWaitsForThePassAlreadyRunning() async {
        let wire = Wire()
        let outbox = makeOutbox(wire)
        await outbox.enqueue(record())
        let gate = Gate()
        wire.answer = { _ in await withCheckedContinuation { gate.release = $0 } }
        let running = Task { await outbox.flush() }
        while gate.release == nil { await Task.yield() }
        XCTAssertTrue(outbox.isFlushing, "positive control: a pass is in the air")

        let asked = Task { gate.answers.append(await outbox.flushToTheEnd()) }
        for _ in 0..<50 { await Task.yield() }
        XCTAssertTrue(gate.answers.isEmpty, "answered while the record was still on its way")
        gate.release?.resume()
        await running.value
        await asked.value
        XCTAssertEqual(gate.answers, [true])
        XCTAssertFalse(outbox.isFlushing)
    }

    /// Holds one send in the air until the test lets it go.
    @MainActor
    private final class Gate {
        var release: CheckedContinuation<Void, Never>?
        var answers: [Bool?] = []
    }

    /// The deletion can land while a record is still on its way: the list is
    /// emptied because the session ended, not because anything was sent.
    func testAnEndedSessionIsNeverSaidToHaveSentAnything() async {
        let wire = Wire()
        let outbox = makeOutbox(wire)
        await outbox.enqueue(record())
        wire.answer = { [weak outbox] _ in
            wire.owner = nil
            outbox?.reset()
            throw APIClient.APIError.notSignedIn
        }
        let sentAll = await outbox.flushToTheEnd()
        XCTAssertTrue(outbox.pending.isEmpty, "positive control: the list reads as empty")
        XCTAssertNil(sentAll, "an emptied list was taken for a sent one")
        XCTAssertNil(UnsentWork.outcome(sentAll: sentAll, count: 0, canSend: false))
    }

    /// «Изпратена» only for a pass that sent everything, and only while the
    /// queue is still empty; «не всичко» only while something still waits.
    func testTheOutcomeNeverClaimsMoreThanHappened() {
        XCTAssertNil(UnsentWork.outcome(sentAll: nil, count: 0, canSend: true), "nobody asked")
        XCTAssertNil(UnsentWork.outcome(sentAll: nil, count: 2, canSend: true))
        XCTAssertEqual(UnsentWork.outcome(sentAll: true, count: 0, canSend: true), UnsentWork.allSent)
        XCTAssertNil(UnsentWork.outcome(sentAll: true, count: 1, canSend: true), "recorded since: not «изпратена»")
        XCTAssertEqual(UnsentWork.outcome(sentAll: false, count: 1, canSend: true), UnsentWork.notAllSent)
        XCTAssertNil(UnsentWork.outcome(sentAll: false, count: 0, canSend: true),
                     "settled another way: nothing to claim")
    }

    /// «Можете да опитате отново» only while there is a button to try with: not
    /// when all that is left was refused, not in a build the server refuses,
    /// not during a pause.
    func testTryingAgainIsOfferedOnlyWhenItCanBeDone() async {
        let answers: [(Error, String)] = [
            (URLError(.notConnectedToInternet), UnsentWork.notAllSent),
            (APIClient.APIError.http(status: 400, code: "BAD_REQUEST", message: nil), UnsentWork.notAllSentNoRetry),
            (APIClient.APIError.clientTooOld, UnsentWork.notAllSentNoRetry),
            (APIClient.APIError.http(status: 429, code: nil, message: nil, retryAfterSeconds: 30),
             UnsentWork.notAllSentNoRetry),
        ]
        for (error, expected) in answers {
            let wire = Wire()
            let outbox = makeOutbox(wire)
            await outbox.enqueue(record())
            wire.answer = { _ in throw error }
            let sentAll = await outbox.flushToTheEnd()
            let left = UnsentWork(outbox)
            XCTAssertEqual(left.count, 1, "positive control: it is still here")
            XCTAssertEqual(UnsentWork.outcome(sentAll: sentAll, count: left.count, canSend: left.canSend),
                           expected, "\(error)")
            outbox.reset()
        }
        XCTAssertEqual(UnsentWork.notAllSentNoRetry, "Не всичко беше изпратено.")
    }

    // MARK: - On the page

    /// Above the request, and never in its way. Read from the source: a
    /// List has no runtime hook here.
    func testThePageSaysItBeforeTheQuestionAndBlocksNothing() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        let page = SignOutHygieneTests.code(try String(
            contentsOf: root.appendingPathComponent("Agrent/Account/DeleteAccountView.swift"), encoding: .utf8))
        let said = try XCTUnwrap(page.range(of: "UnsentWorkSection(outbox: outbox"))
        let asks = try XCTUnwrap(page.range(of: "confirming = true"), "positive control: the request's button")
        XCTAssertLessThan(said.lowerBound, asks.lowerBound, "said after the question")
        XCTAssertTrue(page.contains("@State private var outbox = OutboxStore.shared"), "a second queue")
        XCTAssertTrue(page.contains("await outbox.refresh()"), "outside a farm nothing else reads the queue")
        XCTAssertTrue(page.contains(".disabled(auth.requestingDeletion || handover.sending != nil)"),
                      "unsent work holds the deletion back")
    }
}
