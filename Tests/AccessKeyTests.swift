import XCTest
@testable import Agrent

// agri-saas #3463 (owner, 2026-12-08): a new account nobody has let in is
// asked for an access key before anything else. Synthetic keys only.

@MainActor
final class AccessKeyStoreTests: XCTestCase {

    private final class Sent {
        var keys: [String] = []
    }

    func testAKeyThatLandsReturnsTrueAndStaysSending() async {
        let sent = Sent()
        let store = AccessKeyStore(send: { key in
            sent.keys.append(key)
            return AccessKeyAPI.Redeemed(ok: true, granted: true)
        })
        store.key = "  agr-2345-6789 \n"
        let landed = await store.redeem()
        XCTAssertTrue(landed)
        XCTAssertEqual(sent.keys, ["agr-2345-6789"], "sent as typed, only trimmed — the server forgives the rest")
        XCTAssertTrue(store.sending, "the button stays down while the app moves on")
        XCTAssertNil(store.failure)
    }

    func testABadKeyIsSaidAndTheFieldIsKept() async {
        let store = AccessKeyStore(send: { _ in
            throw APIClient.APIError.http(status: 400, code: "ACCESS_KEY_INVALID", message: nil)
        })
        store.key = "AGR-2345-6789"
        let landed = await store.redeem()
        XCTAssertFalse(landed)
        XCTAssertEqual(store.failure, AccessKeyText.invalid)
        XCTAssertFalse(store.sending)
        XCTAssertEqual(store.key, "AGR-2345-6789", "kept, to fix a typo rather than type it again")
    }

    func testAnyOtherFailureIsTheUsualSentence() async {
        let store = AccessKeyStore(send: { _ in throw URLError(.notConnectedToInternet) })
        store.key = "AGR-2345-6789"
        _ = await store.redeem()
        XCTAssertEqual(store.failure, UserMessage.text(for: URLError(.notConnectedToInternet)))
    }

    func testNothingTypedSendsNothing() async {
        let sent = Sent()
        let store = AccessKeyStore(send: { key in
            sent.keys.append(key)
            return AccessKeyAPI.Redeemed(ok: true, granted: true)
        })
        store.key = " - "
        XCTAssertFalse(store.canSend)
        let landed = await store.redeem()
        XCTAssertFalse(landed)
        XCTAssertTrue(sent.keys.isEmpty)
    }

    func testTheWordsAreBulgarian() {
        for text in [AccessKeyText.title, AccessKeyText.lead, AccessKeyText.send, AccessKeyText.invalid,
                     UserMessage.text(for: APIClient.APIError.http(status: 403, code: "ACCESS_KEY_REQUIRED", message: nil))] {
            XCTAssertNotNil(text.range(of: "\\p{Cyrillic}", options: .regularExpression), text)
        }
    }
}

@MainActor
final class AccessHoldTests: XCTestCase {

    private func tokens(access: Bool? = nil, terms: Bool? = nil) -> Tokens {
        Tokens(accessToken: "a", refreshToken: "r", expiresAt: .distantFuture, termsPending: terms, accessPending: access)
    }

    /// The key before the terms, as the server orders them.
    func testTheKeyComesBeforeTheTerms() {
        XCTAssertEqual(AuthClient.held(tokens(access: true, terms: true)), .accessKeyRequired)
        XCTAssertEqual(AuthClient.held(tokens(access: true)), .accessKeyRequired)
        XCTAssertEqual(AuthClient.held(tokens(terms: true)), .termsPending)
        XCTAssertNil(AuthClient.held(tokens()), "control: nothing owed, nothing held")
        XCTAssertNil(AuthClient.held(nil))
    }

    /// A refresh keeps the mark, as it keeps the terms'.
    func testARefreshCarriesTheHold() {
        let next = APIClient.rotated(tokens(access: true),
                                     to: Tokens(accessToken: "a2", refreshToken: "r2", expiresAt: .distantFuture))
        XCTAssertEqual(next.accessPending, true)
        XCTAssertEqual(next.accessToken, "a2")
    }

    /// A held session that the server ends goes to sign-in like the others.
    func testARefusedRefreshEndsAHeldSession() {
        XCTAssertTrue(AuthClient.endsOnRefusal(.accessKeyRequired))
    }

    /// A suspension outranks the key screen.
    func testASuspensionTakesTheKeyScreen() {
        var suspended = tokens(access: true)
        suspended.suspended = true
        XCTAssertEqual(AuthClient.stateOnSuspension(.accessKeyRequired, tokens: suspended),
                       .suspended(erasesAt: nil))
    }

    /// Apple's answer says it, leniently: absent is not held.
    func testAppleSaysWhetherTheAccountIsHeld() throws {
        func grant(_ extra: String) throws -> AppleSignIn.Granted {
            let json = #"{"accessToken":"a","refreshToken":"r","tokenType":"Bearer","expiresIn":900,"refreshExpiresAt":"2026-11-08T00:00:00.000Z""#
                + extra + "}"
            return try JSONDecoder().decode(AppleSignIn.Granted.self, from: Data(json.utf8))
        }
        XCTAssertTrue(try grant(#","termsPending":true,"accessPending":true"#).accessPending)
        XCTAssertFalse(try grant(#","accessPending":false"#).accessPending)
        XCTAssertFalse(try grant("").accessPending, "an older server's answer read as held")
    }

    /// A queued write refused by the hold is the session's state, not the
    /// write's fault: it waits rather than failing.
    func testTheOutboxWaitsOnTheHold() {
        XCTAssertTrue(OutboxStore.sessionStateCodes.contains("ACCESS_KEY_REQUIRED"))
        XCTAssertTrue(OutboxStore.sessionStateCodes.contains("ENTRA_GROUP_REQUIRED"))
    }

    func testThePathIsUnderAuth() {
        XCTAssertEqual(AccessKeyAPI.path, "/api/auth/access-key")
    }
}

// MARK: - Whether the hold still stands (#898)

/// A person held before registration opened to everybody must not stay on the
/// key screen after it. Nothing here asks a server.
@MainActor
final class AccessRecheckTests: XCTestCase {

    private final class Server {
        var asked = 0
        var error: (any Error)?
        var clock = ContinuousClock.now
        var tokenIsFresh = false
    }

    private func makeRecheck(_ server: Server) -> AccessRecheck {
        AccessRecheck(ask: {
            server.asked += 1
            if let error = server.error { throw error }
        }, tokenIsFresh: { server.tokenIsFresh }, now: { server.clock })
    }

    private func refusal(_ code: String, status: Int = 403) -> APIClient.APIError {
        .http(status: status, code: code, message: nil)
    }

    func testAnOpenAnswerLetsThePersonOn() async {
        let server = Server()
        let recheck = makeRecheck(server)
        let open = await recheck.check()
        XCTAssertTrue(open)
        XCTAssertNil(recheck.failure)
        XCTAssertFalse(recheck.checking)
    }

    func testAHeldAnswerStaysAndSaysNothing() async {
        let server = Server()
        server.error = refusal("ACCESS_KEY_REQUIRED")
        let recheck = makeRecheck(server)
        let open = await recheck.check()
        XCTAssertFalse(open)
        XCTAssertNil(recheck.failure, "still held is what the screen already says")
    }

    /// The server asks for the key first: being asked for the next thing
    /// means the key is no longer wanted.
    func testWhatIsAskedAfterTheKeyMeansTheKeyIsNotWanted() {
        XCTAssertEqual(AccessRecheck.answer(to: refusal("TERMS_ACCEPTANCE_REQUIRED")), .open)
        XCTAssertEqual(AccessRecheck.answer(to: refusal("AGE_CONFIRMATION_REQUIRED")), .open)
        XCTAssertEqual(AccessRecheck.answer(to: refusal("ACCESS_KEY_REQUIRED")), .held)
        XCTAssertEqual(AccessRecheck.answer(to: refusal("ACCOUNT_SUSPENDED")), .dropped)
        XCTAssertEqual(AccessRecheck.answer(to: APIClient.APIError.notSignedIn), .dropped)
        XCTAssertEqual(AccessRecheck.answer(to: CancellationError()), .dropped)
    }

    /// No other failure may open the app.
    func testNoOtherFailureIsAnOpenDoor() {
        for error: any Error in [refusal("FORBIDDEN"), refusal("NOT_FOUND", status: 404),
                                 refusal("INTERNAL", status: 500), URLError(.timedOut)] {
            guard case .unanswered(let text) = AccessRecheck.answer(to: error) else {
                XCTFail("\(error) was read as an answer")
                continue
            }
            XCTAssertTrue(text.hasPrefix(AccessKeyText.unchecked))
            XCTAssertTrue(text.hasSuffix("."), text)
        }
    }

    /// Going in and out of the app does not ask every time; time passing, or
    /// the person's own press, does.
    func testAnAnswerIsNotAskedForAgainAtOnce() async {
        let server = Server()
        server.error = refusal("ACCESS_KEY_REQUIRED")
        let recheck = makeRecheck(server)
        for _ in 0..<5 { _ = await recheck.check() }
        XCTAssertEqual(server.asked, 1)
        _ = await recheck.check(byHand: true)
        XCTAssertEqual(server.asked, 2, "a press asks")
        server.clock += AccessRecheck.interval
        _ = await recheck.check()
        XCTAssertEqual(server.asked, 3, "and so does the wait running out")
    }

    /// A new person meets the screen seconds after signing in: their token has
    /// just said they are held. It counts as no ask, so the next return does.
    func testAFreshTokenIsNotSpentOnAnAutomaticAsk() async {
        let server = Server()
        server.tokenIsFresh = true
        let recheck = makeRecheck(server)
        let skipped = await recheck.check()
        XCTAssertFalse(skipped)
        XCTAssertEqual(server.asked, 0)
        XCTAssertNil(recheck.failure)
        _ = await recheck.check(byHand: true)
        XCTAssertEqual(server.asked, 1, "a press asks whatever the token's age")
        let later = makeRecheck(server)
        _ = await later.check()
        server.tokenIsFresh = false
        _ = await later.check()
        XCTAssertEqual(server.asked, 2, "the skipped ask was counted as one")
    }

    /// A check that got no answer leaves the token as it was, so «Продължи»
    /// goes straight out; and the press may refresh although a wait is on.
    /// Read from the source: the pair is the simulator's real Keychain.
    func testAFailedCheckDoesNotStandBeforeTheKey() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        let key = SignOutHygieneTests.code(try String(
            contentsOf: root.appending(path: "Agrent/Auth/AccessKey.swift"), encoding: .utf8))
        XCTAssertNotNil(key.range(
            of: #"static func askWhetherHeld\(\) async throws \{\s*try await APIClient\.shared\.renewToken\(\)"#,
            options: .regularExpression))
        XCTAssertNotNil(key.range(
            of: #"await APIClient\.shared\.tryRefreshAgain\(\)\s*return try await APIClient\.shared\.post\(path"#,
            options: .regularExpression))
        let api = SignOutHygieneTests.code(try String(
            contentsOf: root.appending(path: "Agrent/API/APIClient.swift"), encoding: .utf8))
        XCTAssertNotNil(api.range(
            of: #"func renewToken\(\) async throws \{\s*_ = try await refresh\(currentTokens\(\)\)\s*\}"#,
            options: .regularExpression), "the check writes the token before it has an answer")
    }

    /// Offline it says so, and the next return asks again without waiting:
    /// nothing reached the server.
    func testOfflineIsSaidAndTheNextReturnAsksAgain() async {
        let server = Server()
        server.error = URLError(.notConnectedToInternet)
        let recheck = makeRecheck(server)
        let offline = await recheck.check()
        XCTAssertFalse(offline)
        XCTAssertEqual(recheck.failure, "Не успяхме да проверим дали достъпът вече е отворен. Няма интернет връзка.")
        server.error = nil
        let open = await recheck.check()
        XCTAssertTrue(open)
        XCTAssertNil(recheck.failure)
        XCTAssertEqual(server.asked, 2)
    }

    /// Two returns at once are one question, and only one caller acts on it.
    func testOneQuestionAtATime() async {
        var asked = 0
        let recheck = AccessRecheck(ask: {
            asked += 1
            try await Task.sleep(for: .milliseconds(50))
        }, tokenIsFresh: { false })
        async let first = recheck.check()
        async let second = recheck.check(byHand: true)
        let answers = await [first, second]
        XCTAssertEqual(asked, 1)
        XCTAssertEqual(answers.filter { $0 }.count, 1)
    }

    /// A key spent while a question is out drops the question.
    func testASpentKeyDropsTheQuestion() async {
        let recheck = AccessRecheck(ask: { try await Task.sleep(for: .seconds(60)) }, tokenIsFresh: { false })
        let check = Task { await recheck.check() }
        while !recheck.checking { await Task.yield() }
        await recheck.stop()
        let open = await check.value
        XCTAssertFalse(open)
        XCTAssertNil(recheck.failure, "a dropped question is not a failure to show")
    }

    /// Only the key screen asks: anywhere else nothing is sent.
    func testOnlyAHeldSessionAsks() async {
        let auth = AuthClient()
        auth.awaitCode(.init(ticket: "t", verifier: "v", deadline: Date().addingTimeInterval(300)))
        await auth.recheckAccess(byHand: true)
        XCTAssertEqual(auth.state, .codeRequired)
        XCTAssertFalse(auth.accessRecheck.checking)
    }

    /// The question goes to a route the hold refuses. `/me` is under
    /// `/api/auth/`, which the hold lets through, so its 200 says nothing.
    func testTheQuestionIsNotAskedWhereTheHoldLetsEverythingThrough() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        func source(_ path: String) throws -> String {
            try String(contentsOf: root.appending(path: path), encoding: .utf8)
        }
        XCTAssertTrue(MeAPI.path.hasPrefix("/api/auth/"), "positive control: /me is past the hold")
        XCTAssertFalse(FarmsAPI.farmsPath.hasPrefix("/api/auth/"))
        let key = try source("Agrent/Auth/AccessKey.swift")
        XCTAssertTrue(key.contains("APIClient.shared.data(for: FarmsAPI.farmsPath)"))
        // Both moments are wired: the screen appearing, and the return.
        let view = try source("Agrent/Auth/AccessKeyView.swift")
        XCTAssertTrue(view.contains(".signOutConfirmation("), "positive control")
        XCTAssertTrue(view.contains("if foreground.isReturn(to: phase) { recheck() }"))
        XCTAssertTrue(view.contains("await auth.recheckAccess(byHand: byHand)"))
    }

    func testTheWordsAreBulgarianAndPlain() {
        for text in [AccessKeyText.unchecked, AccessKeyText.checkAgain, AccessKeyText.checking] {
            XCTAssertNil(text.range(of: "[A-Za-z]", options: .regularExpression), text)
        }
    }
}

// MARK: - «Ключове за достъп» on the phone (owner, 2026-12-08)

@MainActor
final class AccessKeysAdminTests: XCTestCase {

    private func key(_ code: String, used: Bool = false, revoked: Bool = false, email: String? = nil) -> AccessKeysAdminAPI.Key {
        AccessKeysAdminAPI.Key(id: code, code: code, note: nil, createdAt: Date(timeIntervalSince1970: 0),
                               usedAt: used ? Date(timeIntervalSince1970: 86_400) : nil,
                               usedByEmail: email, revokedAt: revoked ? Date(timeIntervalSince1970: 3_600) : nil)
    }

    func testStatusUsedOutranksRevoked() {
        XCTAssertEqual(key("AGR-2222-2222").status, .free)
        XCTAssertEqual(key("AGR-3333-3333", used: true).status, .used)
        XCTAssertEqual(key("AGR-4444-4444", revoked: true).status, .revoked)
    }

    func testSharingTheFreeOnesHandsOverOnlyThem() {
        let keys = [key("AGR-2222-2222"), key("AGR-3333-3333", used: true), key("AGR-4444-4444"),
                    key("AGR-5555-5555", revoked: true)]
        XCTAssertEqual(AccessKeysRules.freeList(keys), "AGR-2222-2222\nAGR-4444-4444")
    }

    func testTheCountAndNoteAreWhatTheServerTakes() {
        XCTAssertEqual(AccessKeysRules.clampedCount(0), 1)
        XCTAssertEqual(AccessKeysRules.clampedCount(500), 100)
        XCTAssertEqual(AccessKeysRules.clampedCount(12), 12)
        XCTAssertNil(AccessKeysRules.note("   "))
        XCTAssertEqual(AccessKeysRules.note("  за Петър "), "за Петър")
    }

    func testTheKeysDecodeFromTheServersShape() async throws {
        let json = #"{"keys":[{"id":"k1","code":"AGR-7KQ2-M9XD","note":"за Петър","createdAt":"2026-12-08T20:00:00.000Z","usedAt":"2026-12-09T08:00:00.000Z","usedByEmail":"someone@example.test","revokedAt":null}]}"#
        struct List: Decodable { let keys: [AccessKeysAdminAPI.Key] }
        let list = try await APIClient.shared.decode(Data(json.utf8), as: List.self)
        XCTAssertEqual(list.keys.first?.status, .used)
        XCTAssertEqual(list.keys.first?.usedByEmail, "someone@example.test")
    }

    func testMakingReadsTheListAgainAndRevokingToo() async {
        var made: [(Int, String?)] = []
        var revoked: [String] = []
        var reads = 0
        let store = AccessKeysStore(
            fetch: { reads += 1; return [] },
            make: { made.append(($0, $1)); return [] },
            cancel: { revoked.append($0) })
        let created = await store.create(count: 150, note: " ")
        XCTAssertTrue(created)
        XCTAssertEqual(made.first?.0, 100, "capped as the server caps it")
        XCTAssertNil(made.first?.1)
        await store.revoke(key("AGR-2222-2222"))
        XCTAssertEqual(revoked, ["AGR-2222-2222"])
        XCTAssertEqual(reads, 2)
    }

    func testThePathsAreTheFarms() {
        XCTAssertTrue(AccessKeysAdminAPI.listPath.hasSuffix("/admin/access-keys"))
        XCTAssertTrue(AccessKeysAdminAPI.revokePath("k1").hasSuffix("/admin/access-keys/k1/revoke"))
    }

    func testTheWordsAreBulgarianAndPlain() {
        for text in [AccessKeysText.title, AccessKeysText.intro, AccessKeysText.revokeMessage, AccessKeysText.empty,
                     AccessKeysText.summary(free: 1, used: 2, revoked: 3)] {
            XCTAssertNil(text.range(of: "[A-Za-z]", options: .regularExpression), text)
        }
    }
}
