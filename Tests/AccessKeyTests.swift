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
