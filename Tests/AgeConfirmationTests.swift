import XCTest
@testable import Agrent

// agri-saas OD33 (owner, 2026-12-21): the minimum age is 18, by declaration.
// Nothing here sends one: the store's send is an injected closure.

@MainActor
final class AgeConfirmationStoreTests: XCTestCase {

    func testNothingIsSentUntilTheBoxIsTicked() async {
        var sends = 0
        let store = AgeConfirmationStore(send: { sends += 1; return .init(ok: true) })
        XCTAssertFalse(store.canSend)
        let early = await store.confirm()
        XCTAssertFalse(early)
        XCTAssertEqual(sends, 0)

        store.declared = true
        let landed = await store.confirm()
        XCTAssertTrue(landed)
        XCTAssertEqual(sends, 1)
        XCTAssertTrue(store.sending, "the button stays down while the app moves on")
    }

    func testAFailureIsSaidAndTheBoxStaysTicked() async {
        let store = AgeConfirmationStore(send: { throw URLError(.notConnectedToInternet) })
        store.declared = true
        let landed = await store.confirm()
        XCTAssertFalse(landed)
        XCTAssertEqual(store.failure, UserMessage.text(for: URLError(.notConnectedToInternet)))
        XCTAssertFalse(store.sending)
        XCTAssertTrue(store.declared)
    }

    /// The body is literally `true` — the server checks identity.
    func testTheBodyIsLiterallyTrue() throws {
        let json = try JSONEncoder().encode(AgeConfirmationAPI.Confirm())
        XCTAssertEqual(String(decoding: json, as: UTF8.self), #"{"ageConfirmed":true}"#)
        XCTAssertTrue(TermsAPI.Accept(shown: "v1").ageConfirmed)
    }

    func testThePathIsUnderAuth() {
        XCTAssertEqual(AgeConfirmationAPI.path, "/api/auth/confirm-age")
    }

    func testTheWordsAreBulgarian() {
        XCTAssertEqual(AgeText.declaration, "Потвърждавам, че съм навършил 18 години")
        for text in [AgeText.title, AgeText.lead, AgeText.send,
                     UserMessage.text(for: APIClient.APIError.http(status: 403, code: "AGE_CONFIRMATION_REQUIRED", message: nil))] {
            let rest = text.replacingOccurrences(of: "Agrent", with: "")
            XCTAssertNil(rest.range(of: "[A-Za-z]", options: .regularExpression), "Latin in: \(text)")
        }
    }
}

@MainActor
final class AgeHoldTests: XCTestCase {

    private func tokens(access: Bool? = nil, terms: Bool? = nil, age: Bool? = nil) -> Tokens {
        Tokens(accessToken: "a", refreshToken: "r", expiresAt: .distantFuture,
               termsPending: terms, accessPending: access, agePending: age)
    }

    /// The key, then the terms, then the age — as the server's middleware
    /// orders them. The terms screen asks the age too.
    func testTheAgeComesLast() {
        XCTAssertEqual(AuthClient.held(tokens(access: true, age: true)), .accessKeyRequired)
        XCTAssertEqual(AuthClient.held(tokens(terms: true, age: true)), .termsPending)
        XCTAssertEqual(AuthClient.held(tokens(age: true)), .ageConfirmationRequired)
        XCTAssertNil(AuthClient.held(tokens()), "control: nothing owed, nothing held")
    }

    func testARefreshCarriesTheHold() {
        let next = APIClient.rotated(tokens(age: true),
                                     to: Tokens(accessToken: "a2", refreshToken: "r2", expiresAt: .distantFuture))
        XCTAssertEqual(next.agePending, true)
    }

    func testARefusedRefreshEndsAHeldSession() {
        XCTAssertTrue(AuthClient.endsOnRefusal(.ageConfirmationRequired))
    }

    func testASuspensionTakesTheAgeScreen() {
        var suspended = tokens(age: true)
        suspended.suspended = true
        XCTAssertEqual(AuthClient.stateOnSuspension(.ageConfirmationRequired, tokens: suspended),
                       .suspended(erasesAt: nil))
    }

    /// The sign-in answers say it, leniently: absent is not held.
    func testTheSignInAnswerSaysWhetherTheAccountIsHeld() throws {
        func grant(_ extra: String) throws -> AppleSignIn.Granted {
            let json = #"{"accessToken":"a","refreshToken":"r","tokenType":"Bearer","expiresIn":900,"refreshExpiresAt":"2026-12-22T00:00:00.000Z""#
                + extra + "}"
            return try JSONDecoder().decode(AppleSignIn.Granted.self, from: Data(json.utf8))
        }
        XCTAssertTrue(try grant(#","agePending":true"#).agePending)
        XCTAssertFalse(try grant(#","agePending":false"#).agePending)
        XCTAssertFalse(try grant("").agePending, "an older server's answer read as held")
    }

    /// `/me` says whether the person ever declared: a date, an explicit null,
    /// or — from a server before the field — nothing at all.
    func testMeSaysWhetherTheAgeWasDeclared() async throws {
        func me(_ extra: String) async throws -> CurrentUser {
            let json = #"{"user":{"id":"u1","name":null,"email":null,"role":null"# + extra + "}}"
            return try await APIClient.shared.decode(Data(json.utf8), as: CurrentUser.self)
        }
        let declared = try await me(#","ageConfirmedAt":"2026-12-21T10:00:00.000Z""#)
        XCTAssertEqual(declared.ageConfirmed, true)
        let never = try await me(#","ageConfirmedAt":null"#)
        XCTAssertEqual(never.ageConfirmed, false)
        let older = try await me("")
        XCTAssertNil(older.ageConfirmed, "an older server must not make the wizard ask")
    }

    /// A queued write refused by the hold waits rather than failing.
    func testTheOutboxWaitsOnTheHold() {
        XCTAssertTrue(OutboxStore.sessionStateCodes.contains("AGE_CONFIRMATION_REQUIRED"))
    }
}
