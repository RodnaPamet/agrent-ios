import XCTest
@testable import Agrent

/// The «Вход с Apple» link, ended with the account and noticed when somebody
/// ended it (agri-saas #3881). Nothing here shows Apple's sheet, asks iOS about
/// a real person, sends a deletion or ends a session: the answers, the words
/// and the decisions are pure, and the order around them is read from the source.
@MainActor
final class AppleLinkTests: XCTestCase {
    private func source(_ path: String) throws -> String {
        SignOutHygieneTests.code(try String(
            contentsOf: URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
                .appendingPathComponent(path), encoding: .utf8))
    }

    /// The body of one function, from its declaration to its closing brace.
    private func function(_ declaration: String, in code: String) throws -> String {
        let start = try XCTUnwrap(code.range(of: declaration), "\(declaration) moved")
        let end = try XCTUnwrap(code[start.upperBound...].range(of: "\n    }\n"))
        return String(code[start.upperBound..<end.lowerBound])
    }

    // MARK: - Asking for the code

    /// Apple's sheet only for a connected account whose link the server can end
    /// from a phone.
    func testTheSheetIsShownOnlyWhenItCanDoSomething() throws {
        func link(_ json: String) throws -> AccountDeletionAPI.AppleLink {
            try JSONDecoder().decode(AccountDeletionAPI.AppleLink.self, from: Data(json.utf8))
        }
        XCTAssertTrue(try link(#"{"connected":true,"canEndInApp":true,"canEndOnWeb":false}"#).asksApple)
        XCTAssertFalse(try link(#"{"connected":true,"canEndInApp":false,"canEndOnWeb":true}"#).asksApple)
        XCTAssertFalse(try link(#"{"connected":false,"canEndInApp":true,"canEndOnWeb":true}"#).asksApple)
    }

    /// The deletion does not wait for that question: no answer in the time, a
    /// refusal and an older server are all «not known».
    func testAnUnansweredQuestionHoldsNothingBack() async {
        let yes = AccountDeletionAPI.AppleLink(connected: true, canEndInApp: true)
        let answered = await AccountDeletionAPI.appleLink(within: .seconds(60)) { yes }
        XCTAssertEqual(answered, yes, "positive control: an answer in time is used")
        let silent = await AccountDeletionAPI.appleLink(within: .milliseconds(20)) {
            try await Task.sleep(for: .seconds(3600))
            return yes
        }
        XCTAssertNil(silent)
        let refused = await AccountDeletionAPI.appleLink(within: .seconds(60)) {
            throw APIClient.APIError.http(status: 405, code: nil, message: nil)
        }
        XCTAssertNil(refused)
    }

    /// Without a code the body says nothing about Apple, as before #3881.
    func testTheCodeGoesUnderTheServersNameOrNotAtAll() throws {
        func body(_ code: String?) throws -> [String: String]? {
            let data = try JSONEncoder().encode(AccountDeletionAPI.Request(appleAuthorizationCode: code))
            return try JSONSerialization.jsonObject(with: data) as? [String: String]
        }
        XCTAssertEqual(try body("made-up"), ["appleAuthorizationCode": "made-up"])
        XCTAssertEqual(try body(nil), [:])
    }

    /// The question, Apple's sheet, then the request: in that order, each
    /// answered for the session that asked, and the sheet's failure a missing
    /// code rather than an error that stops the deletion. Read from the source,
    /// because nothing at runtime may send it.
    func testTheDeletionGoesOnWithoutApple() throws {
        let ask = try function("func requestAccountDeletion(", in: source("Agrent/Auth/AuthClient.swift"))
        let busy = try XCTUnwrap(ask.range(of: "requestingDeletion = true"))
        let sheet = try XCTUnwrap(ask.range(
            of: "if link?.asksApple == true { appleCode = await AppleCredential.deletionCode() }"))
        let sent = try XCTUnwrap(ask.range(of: "AccountDeletionAPI.request(appleCode: appleCode)"))
        XCTAssertLessThan(busy.lowerBound, sheet.lowerBound, "Apple's sheet can be opened twice")
        XCTAssertLessThan(sheet.lowerBound, sent.lowerBound)
        XCTAssertTrue(ask[sheet.upperBound..<sent.lowerBound].contains("guard SessionEpoch.isCurrent(epoch) else { return }"),
                      "a session that ended under the sheet is deleted all the same")
        XCTAssertFalse(ask[..<sheet.upperBound].contains("try "), "something before the request can stop it")

        let credential = try source("Agrent/Auth/AppleCredential.swift")
        XCTAssertTrue(credential.contains("static func deletionCode() async -> String? {"), "a failed sheet throws")
        let code = try function("static func deletionCode() async -> String? {", in: credential)
        XCTAssertTrue(code.contains("credential.authorizationCode"))
        XCTAssertFalse(code.contains("requestedScopes"), "asked for something about the person")
        // The answer takes up to some fifteen seconds with a code.
        let request = try function("static func request(appleCode: String?)", in: source("Agrent/API/AccountDeletionAPI.swift"))
        XCTAssertTrue(request.contains("postAllowedToThink("), "gives up before Apple has answered")
    }

    /// That wait is longer than iOS lets an app run in the background, and an
    /// app still holding its background task then is killed: the one used here
    /// gives it back in time.
    func testALongWaitInTheBackgroundIsNotKilled() throws {
        let ask = try function("func requestAccountDeletion(", in: source("Agrent/Auth/AuthClient.swift"))
        XCTAssertFalse(ask.contains("beginBackgroundTask("), "a background task nothing gives back in time")
        let begun = try XCTUnwrap(ask.range(of: "grace.begin()"))
        let ended = try XCTUnwrap(ask.range(of: "defer { grace.end() }"))
        let sent = try XCTUnwrap(ask.range(of: "AccountDeletionAPI.request(appleCode: appleCode)"))
        XCTAssertLessThan(begun.lowerBound, ended.lowerBound)
        XCTAssertLessThan(ended.lowerBound, sent.lowerBound)
        XCTAssertTrue(ask.contains("let grace = AssistantKeepAlive()"))
        XCTAssertTrue(try source("Agrent/Assistant/AssistantKeepAlive.swift")
            .contains("MainActor.assumeIsolated { self?.end() }"), "positive control: the grace ends by itself")
    }

    /// A code went out and its answer was lost: the server may have recorded the
    /// deletion and ended the link. Apple's sheet is not shown again on what the
    /// page knew before — it would make the link anew for a revoked session — and
    /// a «revoked» then is not blamed on the person.
    func testALostAnswerIsNotTakenForNothingHappened() throws {
        XCTAssertEqual(AppleCredential.notice(codeSent: true), AccountDeletionText.sessionEnded)
        XCTAssertEqual(AppleCredential.notice(codeSent: false), AppleCredential.ended)
        let ask = try function("func requestAccountDeletion(", in: source("Agrent/Auth/AuthClient.swift"))
        let link = try XCTUnwrap(ask.range(of: "var link = appleCodeSentIn == epoch ? nil : known"))
        let marked = try XCTUnwrap(ask.range(of: "appleCodeSentIn = appleCode == nil ? nil : epoch"))
        let sent = try XCTUnwrap(ask.range(of: "AccountDeletionAPI.request(appleCode: appleCode)"))
        XCTAssertLessThan(link.lowerBound, marked.lowerBound)
        XCTAssertLessThan(marked.lowerBound, sent.lowerBound)
        XCTAssertTrue(ask[sent.upperBound...].contains(
            "if !ChatPolicy.outcomeUnknown(error) { appleCodeSentIn = nil }"), "a refusal is taken for a lost answer")
    }

    // MARK: - What became of the link

    func testTheAnswerSaysWhatBecameOfTheLink() throws {
        func outcome(_ field: String) throws -> AccountDeletionAPI.AppleOutcome? {
            let json = #"{"requested":true,"alreadyRequested":false,"erasesAt":null,"graceDays":30"# + field + "}"
            return try JSONDecoder().decode(AccountDeletionAPI.Requested.self, from: Data(json.utf8)).appleLink
        }
        XCTAssertEqual(try outcome(#","appleLink":"ended","appleConfirmUrl":null"#), .ended)
        XCTAssertEqual(try outcome(#","appleLink":"retrying""#), .retrying)
        XCTAssertEqual(try outcome(#","appleLink":"by_hand""#), .byHand)
        XCTAssertEqual(try outcome(#","appleLink":"not_connected""#), .notConnected)
        XCTAssertEqual(try outcome(#","appleLink":"a_newer_word""#), .byHand)
        // An older server, and one this build cannot read: never the answer
        // that the request was recorded lost with it.
        XCTAssertNil(try outcome(""))
        XCTAssertNil(try outcome(#","appleLink":{"state":"ended"}"#))
    }

    /// The instructions are said whenever nobody ended the link, and never
    /// after it was ended or to somebody without one.
    func testTheSignInScreenSaysWhatIsLeftToDo() {
        typealias Words = AccountDeletionText
        XCTAssertEqual(Words.apple(.ended, connected: true), Words.appleEnded)
        XCTAssertFalse(Words.appleEnded.contains("«Настройки»"), "sent to remove what is gone")
        XCTAssertEqual(Words.apple(.retrying, connected: true), Words.appleRetrying)
        XCTAssertTrue(Words.appleRetrying.contains("«Настройки» → Вашето име → «Вход с Apple» → Agrent."))
        XCTAssertEqual(Words.apple(.byHand, connected: true), Words.appleByHand)
        // The question had no answer, and the deletion's own names the link.
        XCTAssertEqual(Words.apple(.byHand, connected: false), Words.appleByHand)
        XCTAssertNil(Words.apple(.notConnected, connected: false))
        XCTAssertEqual(Words.apple(nil, connected: true), Words.appleByHand)
        XCTAssertNil(Words.apple(nil, connected: false), "everybody is told about Apple by an older server")
    }

    /// Signing in with Apple during the thirty days makes the link anew, so the
    /// recovery screen says how to end it — to a session made with Apple only.
    func testTheRecoveryScreenSaysTheLinkIsBack() throws {
        XCTAssertTrue(AccountDeletionText.pendingApple.contains("Ако не възстановите профила"))
        XCTAssertTrue(AccountDeletionText.pendingApple.hasSuffix("«Настройки» → Вашето име → «Вход с Apple» → Agrent."))
        let view = try source("Agrent/Auth/DeletionPendingView.swift")
        let asked = try XCTUnwrap(view.range(of: "if auth.madeWithApple {"), "said to everybody, or to nobody")
        XCTAssertTrue(view[asked.upperBound...].prefix(80).contains("Text(Words.pendingApple)"))
        XCTAssertTrue(try source("Agrent/Auth/AuthClient.swift")
            .contains("var madeWithApple: Bool { TokenStore.load()?.appleUser != nil }"))
    }

    // MARK: - A link ended in the Apple account

    private func pair(appleUser: String?) -> Tokens {
        var tokens = Tokens(accessToken: "a", refreshToken: "r", expiresAt: .distantFuture)
        tokens.appleUser = appleUser
        return tokens
    }

    /// THE INVARIANT: a session made any other way has nobody to ask about, so
    /// nothing Apple says can end it.
    func testOnlyASessionMadeWithAppleIsAskedAbout() throws {
        let open: [AuthClient.State] = [.signedIn, .termsPending, .accessKeyRequired, .ageConfirmationRequired,
                                        .deletionPending(erasesAt: nil), .suspended(erasesAt: nil)]
        for state in open {
            XCTAssertEqual(AppleCredential.asked(pair(appleUser: "made-up"), state: state, deleting: false), "made-up")
            XCTAssertNil(AppleCredential.asked(pair(appleUser: nil), state: state, deleting: false),
                         "a Google or passkey session was asked about")
            XCTAssertNil(AppleCredential.asked(nil, state: state, deleting: false))
            // Ended by the deletion itself, whose answer says so.
            XCTAssertNil(AppleCredential.asked(pair(appleUser: "made-up"), state: state, deleting: true))
        }
        for state in [AuthClient.State.signedOut, .signingIn, .codeRequired, .failed("x")] {
            XCTAssertNil(AppleCredential.asked(pair(appleUser: "made-up"), state: state, deleting: false), "\(state)")
        }
    }

    /// Kept through a refresh, and absent on every pair from before.
    func testApplesIdLivesWithTheSession() throws {
        let old = #"{"accessToken":"a","refreshToken":"r","expiresAt":0}"#
        XCTAssertNil(try JSONDecoder().decode(Tokens.self, from: Data(old.utf8)).appleUser)
        let fresh = Tokens(accessToken: "b", refreshToken: "s", expiresAt: .distantFuture)
        XCTAssertEqual(APIClient.rotated(pair(appleUser: "made-up"), to: fresh).appleUser, "made-up")
        XCTAssertNil(APIClient.rotated(pair(appleUser: nil), to: fresh).appleUser)
    }

    /// Only «Вход с Apple» and its code step give the pair Apple's id. A passkey
    /// answers in the same shape and says nil; Google's pair never names it.
    /// Read from the source: Apple's credential has no public initialiser.
    func testOnlyAppleSignInKeepsApplesId() throws {
        let auth = try source("Agrent/Auth/AuthClient.swift")
        let passkey = try function("func signInWithPasskey() async {", in: auth)
        XCTAssertTrue(passkey.contains("saveTokenPair(granted, appleUser: nil)"))
        let google = try function("private func exchange(code: String, verifier: String)", in: auth)
        XCTAssertTrue(google.contains("TokenStore.save(Tokens("), "positive control")
        XCTAssertFalse(google.contains("appleUser"))
        let apple = try function("private func exchangeApple(", in: auth)
        XCTAssertTrue(apple.contains("saveTokenPair(granted, appleUser: user)"))
        XCTAssertTrue(apple.contains("appleUser: user))"), "the code step forgets who it was")
        XCTAssertTrue(try function("func submitCode(_ code: String) async {", in: auth)
            .contains("saveTokenPair(granted, appleUser: pending.appleUser)"))
        XCTAssertEqual(auth.components(separatedBy: "saveTokenPair(granted").count - 1, 3, "a sign-in this does not read")
    }

    /// Apple's notification and every return to the app ask; the answer is
    /// applied to the session that asked, and only «revoked» ends it.
    func testARevokedLinkSignsOutTheSessionThatAsked() throws {
        let auth = try source("Agrent/Auth/AuthClient.swift")
        XCTAssertTrue(auth.contains("forName: ASAuthorizationAppleIDProvider.credentialRevokedNotification"),
                      "nobody listens")
        let check = try function("func checkAppleCredential() async {", in: auth)
        let asked = try XCTUnwrap(check.range(of: "await AppleCredential.isRevoked(user)"))
        let out = try XCTUnwrap(check.range(of: "signOut()"))
        XCTAssertLessThan(asked.lowerBound, out.lowerBound)
        XCTAssertTrue(check[asked.upperBound..<out.lowerBound].contains("SessionEpoch.isCurrent(epoch)"))
        XCTAssertTrue(check[asked.upperBound..<out.lowerBound].contains("== user else { return }"),
                      "another session, or a deletion begun meanwhile, is signed out")
        XCTAssertTrue(check.contains("signInNotice = AppleCredential.notice(codeSent: appleCodeSentIn == epoch)"),
                      "signed out with no word why")
        XCTAssertTrue(try source("Agrent/Auth/AppleCredential.swift").contains("returning: state == .revoked"))
        XCTAssertTrue(try source("Agrent/AgrentApp.swift").contains(".modifier(AppleCredentialWatch(auth: auth))"))
        XCTAssertTrue(AppleCredential.ended.hasSuffix("Влезте отново."))
    }
}
