import AuthenticationServices
import XCTest
@testable import Agrent

/// Sign in with Apple and in-app terms acceptance (agrent-ios#193, P4.4).
/// Nothing here reaches Apple or the server: the nonce, the shapes and the
/// words are pure, and the terms store is driven with fakes.
@MainActor
final class AppleSignInTests: XCTestCase {

    // MARK: - The nonce

    /// Fresh on every call, and long enough not to be guessed.
    func testEveryNonceIsFresh() {
        let nonces = (0..<50).map { _ in AppleSignIn.makeNonce() }
        XCTAssertEqual(Set(nonces).count, nonces.count, "a nonce came round twice")
        XCTAssertTrue(nonces.allSatisfy { $0.count == 64 && $0.allSatisfy(\.isHexDigit) })
    }

    /// SHA-256, lowercase hex — agri-saas `hashNonce`, byte for byte, or the
    /// token's nonce never matches and every sign-in is `invalid_grant`.
    func testTheHashIsTheServers() {
        XCTAssertEqual(AppleSignIn.hashed("abc"),
                       "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
    }

    /// Apple gets the HASH; each request gets its OWN nonce, filed under the
    /// `state` Apple echoes back — so two that overlap (a double tap) cannot
    /// overwrite each other's — and only the email is asked for.
    func testEachAppleRequestHasItsOwnNonce() async throws {
        let auth = AuthClient()
        let first = ASAuthorizationAppleIDProvider().createRequest()
        auth.prepareAppleRequest(first)
        XCTAssertEqual(first.requestedScopes, [.email], "asked for what the server never reads")
        let key = try XCTUnwrap(first.state, "no key for Apple to echo the nonce back under")
        // Raw and hash are both 64 hex characters, so a length proves nothing;
        // only the PAIRING does. The server checks the token's claim against
        // `hashNonce(raw)`: swap the two and every sign-in is `invalid_grant`,
        // indistinguishable from a bad signature.
        let raw = try XCTUnwrap(auth.appleNonce(forState: key), "no raw nonce kept for the exchange")
        XCTAssertEqual(first.nonce, AppleSignIn.hashed(raw), "Apple was given something other than the kept nonce's hash")
        XCTAssertNotEqual(first.nonce, raw, "Apple was given the raw nonce")

        let second = ASAuthorizationAppleIDProvider().createRequest()
        auth.prepareAppleRequest(second)
        XCTAssertNotEqual(second.nonce, first.nonce, "a retry reused the nonce — the server reads that as a replay")
        XCTAssertNotEqual(second.state, first.state)
        XCTAssertEqual(auth.appleRequestsInFlight, 2, "the second request overwrote the first's nonce")

        await auth.completeAppleSignIn(.failure(ASAuthorizationError(.canceled)))
        XCTAssertEqual(auth.state, .signedOut, "a cancel is not a failure")
    }

    /// Apple's own sheet failing is not the server's refusal.
    func testAnAppleSheetFailureSaysItIsThisDevice() async {
        let auth = AuthClient()
        auth.prepareAppleRequest(ASAuthorizationAppleIDProvider().createRequest())
        await auth.completeAppleSignIn(.failure(ASAuthorizationError(.failed)))
        XCTAssertEqual(auth.state, .failed(AppleSignIn.Text.unavailableHere))
    }

    // MARK: - The wire

    /// The raw nonce, and the PKCE challenge under the spelling the spec
    /// documents first: `code_challenge` is how this build says it can take
    /// a ticket (agri-saas #1649). Without it, a two-factor farm refuses.
    func testTheBodyCarriesTheRawNonceAndDeclaresItCanTakeACode() throws {
        let body = try JSONEncoder().encode(AppleSignIn.Request(identityToken: "t", nonce: "raw",
                                                                codeChallenge: "c"))
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: String])
        XCTAssertEqual(json, ["identityToken": "t", "nonce": "raw", "code_challenge": "c"])
    }

    /// The exchange sends the nonce it TOOK from its request's entry, as it
    /// was kept: the raw value whose hash Apple got. Read from the source
    /// because no runtime hook reaches that path: Apple's credential has no
    /// public initialiser. The positive control fails a moved file.
    func testTheExchangeSendsTheKeptRawNonce() throws {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Agrent/Auth/AuthClient.swift")
        let code = SignOutHygieneTests.code(try String(contentsOf: url, encoding: .utf8))
        XCTAssertTrue(code.contains("func completeAppleSignIn("), "positive control: AuthClient moved")
        XCTAssertTrue(code.contains("let raw = appleNonces.removeValue(forKey: key)"),
                      "the exchange no longer takes its request's kept nonce")
        XCTAssertTrue(code.contains("exchangeApple(identityToken: token, nonce: raw, user: credential.user)"),
                      "the exchange sends something other than the raw nonce")
    }

    /// `termsPending` read leniently: absent is not pending.
    func testTheGrantReadsTermsPending() throws {
        func grant(_ extra: String) throws -> AppleSignIn.Granted {
            let json = #"{"accessToken":"a","refreshToken":"r","tokenType":"Bearer","expiresIn":900,"refreshExpiresAt":"2026-11-08T00:00:00.000Z""#
                + extra + "}"
            return try JSONDecoder().decode(AppleSignIn.Granted.self, from: Data(json.utf8))
        }
        XCTAssertTrue(try grant(#","termsPending":true"#).termsPending)
        XCTAssertFalse(try grant(#","termsPending":false"#).termsPending)
        XCTAssertFalse(try grant("").termsPending, "an older server's answer read as pending")
    }

    /// The refusals, in the server's bare-string shape, and their words.
    func testTheRefusalsHaveTheirOwnWords() {
        func code(_ json: String) -> String? { APIClient.envelope(from: Data(json.utf8))?.code }
        XCTAssertEqual(AppleSignIn.message(status: 503, code: code(#"{"error":"apple_sign_in_disabled"}"#)),
                       AppleSignIn.Text.notAvailable)
        XCTAssertEqual(AppleSignIn.message(status: 404, code: nil), AppleSignIn.Text.notAvailable,
                       "a server without the route is «not switched on», not a failure")
        XCTAssertEqual(AppleSignIn.message(status: 400, code: code(#"{"error":"email_required"}"#)),
                       AppleSignIn.Text.emailRequired)
        // Every token failure is one code, and one sentence: try again.
        XCTAssertEqual(AppleSignIn.message(status: 400, code: code(#"{"error":"invalid_grant"}"#)),
                       AppleSignIn.Text.failed)
        // Not about the token: the house words for the status, not "try again".
        XCTAssertEqual(AppleSignIn.message(status: 429, code: nil),
                       UserMessage.httpText(status: 429, code: nil, message: nil))
        XCTAssertNotEqual(AppleSignIn.message(status: 426, code: nil), AppleSignIn.Text.failed,
                          "an old build was told to try again")
        for text in [AppleSignIn.Text.notAvailable, AppleSignIn.Text.failed,
                     AppleSignIn.Text.emailRequired, AppleSignIn.Text.unavailableHere,
                     AppleSignIn.Text.secondFactor, AppleSignIn.Text.enrollmentRequired] {
            XCTAssertTrue(text.hasSuffix("."), text)
        }
    }

    /// The two second-factor refusals of Apple sign-in, each a coded 403 in
    /// the canonical envelope rather than the bare `invalid_grant`, and each
    /// with its own remedy (agri-saas #1644, #1649). `MFA_REQUIRED` — the
    /// code could not be asked for — names Google, which asks in its sheet
    /// (Microsoft left the sign-in screen in #872; the server's own message
    /// below still names it), and not the house sentence, which tells a
    /// signed-in session to sign in again. `MFA_ENROLLMENT_REQUIRED` — no authenticator
    /// to ask — sends the person to set one up, which another provider would
    /// not get them past.
    func testAFarmThatRequiresASecondFactorSendsAppleToGoogle() {
        let body = #"{"error":{"code":"MFA_REQUIRED","message":"This farm requires a second factor, which Apple sign-in cannot yet collect. Sign in with Google or Microsoft, or from the web."}}"#
        let code = APIClient.envelope(from: Data(body.utf8))?.code
        XCTAssertEqual(code, "MFA_REQUIRED", "precondition: the canonical envelope's code")
        XCTAssertEqual(AppleSignIn.message(status: 403, code: code), AppleSignIn.Text.secondFactor)
        XCTAssertNotEqual(AppleSignIn.Text.secondFactor, UserMessage.bulgarian["MFA_REQUIRED"])
        XCTAssertEqual(AppleSignIn.message(status: 403, code: "MFA_ENROLLMENT_REQUIRED"),
                       AppleSignIn.Text.enrollmentRequired)
        // Positive control: any other 403 still gets the house words.
        XCTAssertEqual(AppleSignIn.message(status: 403, code: "FORBIDDEN"),
                       UserMessage.httpText(status: 403, code: "FORBIDDEN", message: nil))
    }

    func testTheProvidersAreTheServersIds() {
        XCTAssertEqual(AuthClient.Provider.google.rawValue, "google")
        XCTAssertEqual(AuthClient.Provider.microsoft.rawValue, "microsoft-entra-id")
    }

    /// «Вход с Microsoft» is not offered (owner, 2026-12-21): production's
    /// Entra app admits one directory (agri-saas #2140), so most farmers who
    /// tapped it were refused. The provider stays in `AuthClient`.
    func testTheSignInScreenOffersNoMicrosoft() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        let app = try String(contentsOf: root.appendingPathComponent("Agrent/AgrentApp.swift"), encoding: .utf8)
        XCTAssertFalse(app.contains("signIn(with: .microsoft)"))
        XCTAssertFalse(app.contains("Вход с Microsoft"))
        // Positive control: the same screen's Google button is read.
        XCTAssertTrue(app.contains("signIn(with: .google)"))
        for text in [AppleSignIn.Text.notAvailable, AppleSignIn.Text.secondFactor, PasskeyText.intro] {
            XCTAssertFalse(text.contains("Microsoft"), text)
        }
    }

    /// The terms gate's 403 from ANY route marks the session and is said to
    /// `AuthClient`, which shows the terms screen — the one way out for a
    /// Google or Microsoft account the server holds at the gate. No runtime
    /// seam reaches `APIClient.send`'s error branch, so the wiring is read.
    func testTheTermsGateFromAnyRouteOpensTheTermsScreen() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        func read(_ path: String) throws -> String {
            try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
        }
        let api = try read("Agrent/API/APIClient.swift")
        XCTAssertTrue(api.contains("private func send("), "positive control: the send function moved")
        XCTAssertTrue(api.contains(#"if http.statusCode == 403, env?.code == "TERMS_ACCEPTANCE_REQUIRED" {"#)
                      && api.contains("markTermsPending(for: tokens)"), "a terms refusal is only one screen's error")
        let auth = try read("Agrent/Auth/AuthClient.swift")
        XCTAssertTrue(auth.contains("forName: APIClient.termsPendingNotification"),
                      "nothing turns the refusal into the terms screen")
    }

    // MARK: - A second account behind «Hide My Email» (agri-saas #3872)

    /// Said by the sign-in that made the account, kept through a refresh, and
    /// absent on every pair and answer from before.
    func testANewRelayAccountIsReadAndKept() throws {
        func grant(_ extra: String) throws -> AppleSignIn.Granted {
            let json = #"{"accessToken":"a","refreshToken":"r","expiresIn":900"# + extra + "}"
            return try JSONDecoder().decode(AppleSignIn.Granted.self, from: Data(json.utf8))
        }
        XCTAssertTrue(try grant(#","newRelayAccount":true"#).newRelayAccount)
        XCTAssertFalse(try grant(#","newRelayAccount":false"#).newRelayAccount)
        XCTAssertFalse(try grant("").newRelayAccount, "an older server's answer")

        let old = #"{"accessToken":"a","refreshToken":"r","expiresAt":0}"#
        XCTAssertNil(try JSONDecoder().decode(Tokens.self, from: Data(old.utf8)).newRelayAccount)
        var stored = Tokens(accessToken: "a", refreshToken: "r", expiresAt: .distantPast)
        stored.newRelayAccount = true
        let next = APIClient.rotated(stored, to: Tokens(accessToken: "b", refreshToken: "s", expiresAt: .distantFuture))
        XCTAssertEqual(next.newRelayAccount, true, "the key screen refreshes the token as it appears")
    }

    /// agri-saas #3878 asks everybody again when the terms change: by then the
    /// account is not a new one, and must not be called empty.
    func testTheSecondAccountNoticeEndsOnceTheyAreInOrHaveAFarm() throws {
        var new = Tokens(accessToken: "a", refreshToken: "r", expiresAt: .distantFuture, termsPending: true)
        new.newRelayAccount = true
        XCTAssertEqual(AuthClient.held(new), .termsPending, "positive control: held, and the notice is due")

        var letIn = new
        letIn.termsPending = nil
        XCTAssertNil(AuthClient.held(letIn))
        letIn.letIn()
        XCTAssertNil(letIn.newRelayAccount)
        // Later the terms change, and the same session is held again.
        letIn.termsPending = true
        XCTAssertEqual(AuthClient.held(letIn), .termsPending)
        XCTAssertNil(letIn.newRelayAccount)

        var farm = new
        farm.gainedFarm()
        XCTAssertNil(farm.newRelayAccount)
        XCTAssertEqual(farm.farmsStale, true)
        XCTAssertEqual(farm.termsPending, true, "a farm lifts no hold")

        // Every way past the holds goes through `stateAfterSignIn`, and a
        // launch straight into the app says it too.
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        let auth = SignOutHygieneTests.code(try String(
            contentsOf: root.appendingPathComponent("Agrent/Auth/AuthClient.swift"), encoding: .utf8))
        XCTAssertNotNil(auth.range(
            of: #"func stateAfterSignIn\(\) -> State \{\s*TokenStore\.updateCurrent \{ \$0\.letIn\(\) \}"#,
            options: .regularExpression))
        XCTAssertTrue(auth.contains("if state == .signedIn { TokenStore.updateCurrent { $0.letIn() } }"))
        XCTAssertTrue(auth.contains("Self.held(TokenStore.load()) ?? stateAfterSignIn()"),
                      "positive control: the holds are asked first")
    }

    /// The guidance is on every screen such a person meets, and names the page
    /// that connects Apple as the page names itself.
    func testTheWayBackToTheFirstAccountIsSaidWhereItIsNeeded() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        func read(_ path: String) throws -> String {
            try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
        }
        for screen in ["Agrent/Auth/AccessKeyView.swift", "Agrent/Auth/TermsAcceptanceView.swift"] {
            let view = try read(screen)
            XCTAssertTrue(view.contains(".signOutConfirmation("), "positive control: \(screen)")
            XCTAssertTrue(view.contains("RelayAccountNotice()"), screen)
        }
        XCTAssertTrue(try read("Agrent/AgrentApp.swift").contains("RelayAccountText.beforeApple"))
        for screen in ["Agrent/Core/FarmGate.swift", "Agrent/Account/FarmWizardView.swift"] {
            XCTAssertTrue(try read(screen).contains("RelayAccountText.noFarmHint"), screen)
        }
        XCTAssertTrue(try read("Agrent/Auth/AuthClient.swift")
            .contains("newRelayAccount: granted.newRelayAccount ? true : nil"))
        for text in [RelayAccountText.body, RelayAccountText.noFarmHint] {
            XCTAssertTrue(text.contains("„\(SignInMethodsText.title)“"), text)
            XCTAssertTrue(text.hasSuffix("."), text)
        }
        XCTAssertEqual(SignInMethodsText.connect(.apple), "Свържете Apple", "the button the notice names")
    }

    // MARK: - Pending terms live with the session

    /// A pair stored before the field existed is not pending; a pending one
    /// round-trips.
    func testPendingTermsAreKeptWithTheTokens() throws {
        let old = #"{"accessToken":"a","refreshToken":"r","expiresAt":0}"#
        XCTAssertNil(try JSONDecoder().decode(Tokens.self, from: Data(old.utf8)).termsPending)
        let pending = Tokens(accessToken: "a", refreshToken: "r", expiresAt: Date(timeIntervalSince1970: 0),
                             termsPending: true)
        let again = try JSONDecoder().decode(Tokens.self, from: JSONEncoder().encode(pending))
        XCTAssertEqual(again.termsPending, true)
    }
}

/// The terms screen's store: the version SHOWN is the version sent, and a
/// change of terms under an open screen is asked again — never answered with
/// the server's `currentVersion`.
@MainActor
final class TermsAcceptanceTests: XCTestCase {

    private final class Server {
        var versions: [String]
        var refuseFirstAsStale = false
        private(set) var sent: [TermsAPI.Accept] = []
        init(_ versions: [String]) { self.versions = versions }

        func current() throws -> TermsAPI.Current {
            TermsAPI.Current(version: versions.count > 1 ? versions.removeFirst() : versions[0], url: "/terms")
        }

        func accept(_ body: TermsAPI.Accept) throws -> TermsAPI.Accepted {
            sent.append(body)
            if refuseFirstAsStale, sent.count == 1 {
                throw APIClient.APIError.http(status: 400, code: "terms_version_stale", message: nil,
                                              params: ["currentVersion": "v2"])
            }
            return TermsAPI.Accepted(ok: true, version: body.termsVersion)
        }
    }

    /// Declared, as the person must before the acceptance is offered
    /// (agri-saas OD33); `testTheAgeIsDeclaredBeforeTheTerms` holds the other side.
    private func store(_ server: Server) -> TermsStore {
        let terms = TermsStore(fetch: { try server.current() }, send: { try server.accept($0) })
        terms.ageDeclared = true
        return terms
    }

    /// The server refuses an acceptance without the age declaration, so none
    /// is sent until the box is ticked — and the body says it, literally true.
    func testTheAgeIsDeclaredBeforeTheTerms() async {
        let server = Server(["v1"])
        let terms = TermsStore(fetch: { try server.current() }, send: { try server.accept($0) })
        await terms.load()
        let early = await terms.accept()
        XCTAssertFalse(early)
        XCTAssertTrue(server.sent.isEmpty, "consent sent before the age was declared")
        terms.ageDeclared = true
        let landed = await terms.accept()
        XCTAssertTrue(landed)
        XCTAssertEqual(server.sent.map(\.ageConfirmed), [true])
    }

    /// Somebody who accepted an older version is told that the terms changed
    /// (#904). A server that does not say asks the plain way.
    func testAChangeIsSaidOnlyWhenTheServerSaysSo() async throws {
        for (json, isChange) in [
            (#"{"version":"v2","url":"/terms","changed":true}"#, true),
            (#"{"version":"v2","url":"/terms","changed":false}"#, false),
            (#"{"version":"v2","url":"/terms"}"#, false),
        ] {
            let terms = TermsStore(fetch: {
                try await APIClient.shared.decode(Data(json.utf8), as: TermsAPI.Current.self)
            }, send: { TermsAPI.Accepted(ok: true, version: $0.termsVersion) })
            XCTAssertFalse(terms.isChange, "nothing is said before it is known")
            await terms.load()
            XCTAssertEqual(terms.isChange, isChange, json)
        }
        XCTAssertTrue(UserMessage.isBulgarianSentence(TermsText.changedWhy))
    }

    func testTheShownVersionIsTheOneAccepted() async {
        let server = Server(["v1"])
        let terms = store(server)
        await terms.load()
        XCTAssertEqual(terms.state, .ready(TermsAPI.Current(version: "v1", url: "/terms")))
        let landed = await terms.accept()
        XCTAssertTrue(landed)
        XCTAssertEqual(server.sent, [TermsAPI.Accept(shown: "v1")])
        XCTAssertTrue(server.sent[0].acceptedTerms, "consent sent as anything but literally true")
    }

    /// Stale: the new version is fetched and shown, and nothing is resent
    /// until the person accepts again.
    func testChangedTermsAreShownAndAskedAgain() async {
        let server = Server(["v1", "v2"])
        server.refuseFirstAsStale = true
        let terms = store(server)
        await terms.load()
        let first = await terms.accept()
        XCTAssertFalse(first)
        XCTAssertEqual(terms.acceptFailure, TermsText.changed)
        XCTAssertEqual(terms.state, .ready(TermsAPI.Current(version: "v2", url: "/terms")))
        XCTAssertEqual(server.sent.map(\.termsVersion), ["v1"],
                       "consent was resent for a version the person had not seen")

        let second = await terms.accept()
        XCTAssertTrue(second)
        XCTAssertEqual(server.sent.map(\.termsVersion), ["v1", "v2"])
    }

    /// The acceptance landed: the button stays busy through the hand-off, so
    /// it cannot be pressed into sending it twice.
    func testALandedAcceptanceStaysBusy() async {
        let terms = store(Server(["v1"]))
        await terms.load()
        let landed = await terms.accept()
        XCTAssertTrue(landed)
        XCTAssertTrue(terms.accepting, "the button came back while the app was still handing over")
    }

    /// A server without the route says it is not there yet, not «check the
    /// connection».
    func testTermsNotServedYetSaySo() async {
        let terms = TermsStore(fetch: {
            throw APIClient.APIError.http(status: 404, code: "NOT_FOUND", message: nil)
        }, send: { _ in TermsAPI.Accepted(ok: true, version: "x") })
        await terms.load()
        XCTAssertEqual(terms.state, .failed(TermsText.notYet))
    }

    func testTermsThatCannotBeReadSaySo() async {
        let terms = TermsStore(fetch: { throw URLError(.notConnectedToInternet) }, send: { _ in
            XCTFail("sent consent with no terms on screen")
            return TermsAPI.Accepted(ok: true, version: "x")
        })
        await terms.load()
        XCTAssertEqual(terms.state, .failed(TermsText.unavailable))
        let landed = await terms.accept()
        XCTAssertFalse(landed)
    }

    /// `/terms` is relative — the product has more than one host.
    func testTheTermsPageIsOnTheApiHost() {
        XCTAssertEqual(TermsAPI.Current(version: "v", url: "/terms").page?.absoluteString,
                       "https://app.agrent.bg/terms")
        XCTAssertEqual(TermsAPI.Current(version: "v", url: "https://example.invalid/t").page?.absoluteString,
                       "https://example.invalid/t")
    }

    /// Bulgarian sentences; the one Latin word allowed is the product's name.
    func testTheWordsAreBulgarianSentences() {
        for text in [TermsText.lead, TermsText.changed, TermsText.unavailable, TermsText.notYet] {
            XCTAssertTrue(text.hasSuffix("."), text)
            let rest = text.replacingOccurrences(of: "Agrent", with: "")
            XCTAssertNil(rest.range(of: "[A-Za-z]", options: .regularExpression), "Latin in: \(text)")
        }
    }
}
