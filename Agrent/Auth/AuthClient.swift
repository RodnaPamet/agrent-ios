import AuthenticationServices
import Foundation
import Observation

/// Sign-in runs in the SYSTEM browser, not a WKWebView.
///
/// That is not a style choice: Google refuses OAuth inside an embedded webview
/// (`disallowed_useragent`). `ASWebAuthenticationSession` is the supported
/// surface. Each sign-in gets its own empty cookie jar, not Safari's (#379;
/// see `present`).
@Observable
@MainActor
final class AuthClient: NSObject {
    enum State: Equatable {
        case signedOut
        case signingIn
        case signedIn
        /// Signed in, but the account has not accepted the terms of use — a
        /// first Sign in with Apple. Only `TermsAcceptanceView` is shown: the
        /// server answers 403 to every farm and person route until it is
        /// done (agrent-ios#193).
        case termsPending
        /// Signed in, but the account is new and nobody has let it in: only
        /// `AccessKeyView` is shown until a key is spent (agri-saas #3463,
        /// owner 2026-12-08). Before the terms: nothing to agree to yet.
        case accessKeyRequired
        /// Signed in, but the account has not declared it is 18 or older and
        /// the server asks it to (agri-saas OD33, flag
        /// `auth.age-confirmation`): only `AgeConfirmationView` is shown until
        /// it does. After the key and the terms, as the server orders them.
        case ageConfirmationRequired
        /// Apple accepted the person and the farm requires a second factor:
        /// only `SecondFactorView` is shown until the code is redeemed or the
        /// person goes back (agri-saas #1649, agrent-ios#274).
        case codeRequired
        /// Signed in, and this account's deletion is pending: only
        /// `DeletionPendingView` is shown — «Възстанови профила» or Изход —
        /// until the person chooses (owner, 2026-10-11; agrent-ios#281).
        /// Signing in does not cancel by itself.
        case deletionPending(erasesAt: Date?)
        /// Signed in, and the account is suspended (agrent-ios#283): every
        /// route answers `403 ACCOUNT_SUSPENDED` and a new sign-in only meets
        /// it again. Only `SuspendedView` is shown — the suspension and Изход,
        /// and «Отмени изтриването» when `erasesAt` says the person's OWN
        /// deletion is pending and the server would honour stopping it.
        case suspended(erasesAt: Date?)
        case failed(String)
    }

    /// Who signs a person in through the system browser. Both are the
    /// server's configured identity providers; the id is its own
    /// (`/api/auth/native/start?provider=`, which refuses anything else).
    enum Provider: String, Sendable {
        case google = "google"
        case microsoft = "microsoft-entra-id"
    }

    private(set) var state: State = .signedOut
    private var session: ASWebAuthenticationSession?

    /// Which way a sign-in in progress went, so the busy indicator is on
    /// THAT button — and VoiceOver hears it named — rather than always on
    /// Google's.
    enum Route: Equatable, Sendable { case google, microsoft, apple, passkey }
    private(set) var signingInVia: Route?

    /// The RAW nonce of each Apple request on its way, by the `state` string
    /// the request carries and Apple echoes on the credential. One per
    /// attempt and used once: the server claims a nonce before it answers, so
    /// the same one sent twice is a replay to it (`AppleSignIn`). Keyed, not
    /// one slot: two requests that overlap — a double tap before Apple's sheet
    /// is up — must not overwrite each other's nonce.
    private var appleNonces: [String: String] = [:]

    private var termsObserver: NSObjectProtocol?
    private var accessObserver: NSObjectProtocol?
    private var ageObserver: NSObjectProtocol?
    private var suspendedObserver: NSObjectProtocol?
    private var refusedObserver: NSObjectProtocol?
    private var appleObserver: NSObjectProtocol?
    /// Opened on the Keychain's word alone — a launch on a suspended pair —
    /// so the suspended screen asks `/me` once as it appears. A sign-in has
    /// just asked, and does not need to again.
    private var suspensionFromKeychain = false

    /// The ticket the code screen redeems, with its PKCE verifier. In memory
    /// only and never logged: the verifier is what makes a leaked ticket
    /// useless, and it is worth five minutes at most.
    private var pendingCode: AppleSignIn.PendingCode?
    /// The code screen's last refusal, said under the field.
    private(set) var codeError: String?
    /// Counts the codes the server refused, so the screen clears the field
    /// for those and only those: after a dropped connection or a busy
    /// server the code typed may still be good for its thirty seconds.
    private(set) var codesRefused = 0
    private(set) var submittingCode = false

    override init() {
        super.init()
        if let tokens = TokenStore.load() {
            // The suspension first: `/me` answers it whether or not the terms
            // were accepted, and with it nothing else can be opened anyway.
            if tokens.suspended == true {
                state = .suspended(erasesAt: tokens.suspendedErasesAt)
                suspensionFromKeychain = true
                // Again: the app may have been ended before it was done.
                SessionReset.accountSuspended()
            } else {
                state = Self.held(tokens) ?? .signedIn
                // The app may have been ended before `stateAfterSignIn` said so.
                if state == .signedIn { TokenStore.updateCurrent { $0.letIn() } }
            }
        } else if TokenStore.isMissing {
            SessionReset.startedSignedOut()
        }
        // A route answered the terms gate's 403 (`APIClient`): this session
        // goes to the terms screen, whichever provider it came from.
        termsObserver = NotificationCenter.default.addObserver(
            forName: APIClient.termsPendingNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.termsRefused() }
        }
        // And one answered `ACCESS_KEY_REQUIRED`: to the key screen.
        accessObserver = NotificationCenter.default.addObserver(
            forName: APIClient.accessPendingNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.accessRefused() }
        }
        // And one answered `AGE_CONFIRMATION_REQUIRED`: to the age screen.
        ageObserver = NotificationCenter.default.addObserver(
            forName: APIClient.agePendingNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.ageRefused() }
        }
        // And one answered `ACCOUNT_SUSPENDED`: to the suspended screen.
        suspendedObserver = NotificationCenter.default.addObserver(
            forName: APIClient.suspendedNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.suspensionSeen() }
        }
        // And a refresh the server refused: the session is over.
        refusedObserver = NotificationCenter.default.addObserver(
            forName: APIClient.sessionRefusedNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.sessionRefused() }
        }
        // And Apple's word that somebody ended their link: a reason to ask
        // (`AppleCredential`).
        appleObserver = NotificationCenter.default.addObserver(
            forName: ASAuthorizationAppleIDProvider.credentialRevokedNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.appleLinkChanged() }
        }
    }

    private func appleLinkChanged() {
        Task { await checkAppleCredential() }
    }

    /// Sign out if this session was made with Apple on this phone and Apple
    /// says the person ended that link (`AppleCredential`). A whole sign-out:
    /// the server's session is live, and is ended too.
    ///
    /// Applied only to the session that asked, as every late answer is.
    func checkAppleCredential() async {
        #if DEBUG
        // Under the seam the Keychain is the owner's, not ours.
        if UITestSeam.isActive { return }
        #endif
        guard let user = AppleCredential.asked(TokenStore.load(), state: state, deleting: requestingDeletion) else { return }
        let epoch = SessionEpoch.current
        guard await AppleCredential.isRevoked(user), SessionEpoch.isCurrent(epoch),
              AppleCredential.asked(TokenStore.load(), state: state, deleting: requestingDeletion) == user else { return }
        signOut()
        signInNotice = AppleCredential.notice(codeSent: appleCodeSentIn == epoch)
        Log.auth.info("apple link ended; signed out")
    }

    /// The server refused this session's refresh (`APIClient`): it expired —
    /// a session lasts 14 days however much it is used — or was revoked
    /// elsewhere. Its tokens are already gone, so the app goes to the sign-in
    /// screen rather than carrying on over its cache with nothing it can
    /// reach. A suspension also arrives as this refusal; the next sign-in's
    /// `/me` says so. One signing in or out, or already suspended, stays.
    func sessionRefused() {
        guard Self.endsOnRefusal(state) else { return }
        endSessionLocally(notice: SignInText.sessionRefused)
        Log.auth.info("refresh refused; back to sign-in")
    }

    /// Only a session in the app ends: one signing in or out, waiting for a
    /// code, suspended or pending deletion already shows what it should.
    nonisolated static func endsOnRefusal(_ state: State) -> Bool {
        state == .signedIn || state == .termsPending || state == .accessKeyRequired
            || state == .ageConfirmationRequired
    }

    /// Where a session's holds put it, or nil for none: the key, then the
    /// terms, then the age — as the server's middleware orders them (agri-saas
    /// #3463, OD33). The terms screen asks the age too, so a session owing
    /// both is released from both by one acceptance.
    nonisolated static func held(_ tokens: Tokens?) -> State? {
        if tokens?.accessPending == true { return .accessKeyRequired }
        if tokens?.termsPending == true { return .termsPending }
        if tokens?.agePending == true { return .ageConfirmationRequired }
        return nil
    }

    /// A route answered the access hold: a signed-in session, or one on the
    /// terms screen, goes to the key screen.
    func accessRefused() {
        guard state == .signedIn || state == .termsPending || state == .ageConfirmationRequired
        else { return }
        state = .accessKeyRequired
        Log.auth.info("access hold refused a request; asking for a key")
    }

    /// A key was spent (`AccessKeyView`). The flag off and the token expired
    /// on `APIClient`, so `/me` refreshes first into a token minted after it;
    /// then wherever a sign-in would land — the terms, if they are owed.
    func accessGranted() async {
        guard state == .accessKeyRequired else { return }
        let epoch = SessionEpoch.current
        await accessRecheck.stop()
        guard SessionEpoch.isCurrent(epoch) else { return }
        await APIClient.shared.accessGranted()
        await leaveKeyScreen(epoch)
    }

    /// Whether the key screen is still needed (#898), kept here so its wait
    /// between two asks outlives the screen.
    let accessRecheck = AccessRecheck()

    /// The key screen is up, or the person came back to it: ask whether the
    /// account is still held, and move on as after a spent key when it is
    /// not. A held answer and no answer both stay; the screen says the second.
    func recheckAccess(byHand: Bool = false) async {
        guard state == .accessKeyRequired else { return }
        let epoch = SessionEpoch.current
        if byHand { await APIClient.shared.tryRefreshAgain() }
        guard await accessRecheck.check(byHand: byHand),
              SessionEpoch.isCurrent(epoch), state == .accessKeyRequired else { return }
        await APIClient.shared.accessReleased()
        await leaveKeyScreen(epoch)
    }

    /// The hold's mark is off the pair: on to wherever a sign-in would land.
    private func leaveKeyScreen(_ epoch: Int) async {
        _ = await CurrentUserStore.shared.load()
        guard SessionEpoch.isCurrent(epoch), state == .accessKeyRequired else { return }
        state = Self.held(TokenStore.load()) ?? stateAfterSignIn()
        Log.auth.info("access hold left")
    }

    /// A route answered the age hold: only a signed-in session moves. One on
    /// the key or terms screen has a hold the server checks first — and the
    /// terms screen asks the age itself.
    func ageRefused() {
        guard state == .signedIn else { return }
        state = .ageConfirmationRequired
        Log.auth.info("age hold refused a request; asking for the declaration")
    }

    /// The declaration was recorded (`AgeConfirmationView`). The flag off and
    /// the token expired on `APIClient`, so `/me` refreshes first into a token
    /// minted after it; then wherever a sign-in would land.
    func ageConfirmed() async {
        guard state == .ageConfirmationRequired else { return }
        let epoch = SessionEpoch.current
        await APIClient.shared.ageConfirmed()
        _ = await CurrentUserStore.shared.load()
        guard SessionEpoch.isCurrent(epoch), state == .ageConfirmationRequired else { return }
        state = Self.held(TokenStore.load()) ?? stateAfterSignIn()
        Log.auth.info("age declared")
    }

    /// Only a signed-in session — or one on the age screen, since the terms
    /// come first on the server — moves; one signing in, out or already on
    /// the terms screen is left as it is.
    func termsRefused() {
        guard state == .signedIn || state == .ageConfirmationRequired else { return }
        state = .termsPending
        Log.auth.info("terms gate refused a request; showing the terms")
    }

    func signIn(with provider: Provider = .google) async {
        state = .signingIn
        signingInVia = provider == .google ? .google : .microsoft
        defer { signingInVia = nil }
        Log.auth.info("sign-in started (\(provider.rawValue, privacy: .public))")
        let pkce = PKCE()

        var comps = URLComponents(
            url: Config.baseURL.appending(path: "/api/auth/native/start"),
            resolvingAgainstBaseURL: false
        )!
        comps.queryItems = [
            .init(name: "redirect_uri", value: Config.redirectURI),
            .init(name: "code_challenge", value: pkce.challenge),
            .init(name: "code_challenge_method", value: "S256"),
            .init(name: "provider", value: provider.rawValue),
        ]

        do {
            let callback = try await present(url: comps.url!)
            guard let code = URLComponents(url: callback, resolvingAgainstBaseURL: false)?
                .queryItems?.first(where: { $0.name == "code" })?.value
            else {
                state = .failed("Входът приключи без код за достъп.")
                Log.auth.error("callback carried no code")
                return
            }
            try await exchange(code: code, verifier: pkce.verifier)
            // WHO, before the first screen. The identity keys the response
            // cache and owns the outbox; until it is known both are off (see
            // `SessionIdentity`). The phone has signal this instant — it just
            // completed the exchange — so this is the cheapest moment there
            // will be. Not fatal if it fails: `MainTabView` asks again.
            _ = await CurrentUserStore.shared.load()
            signInNotice = nil
            suspensionNotice = nil
            state = stateAfterSignIn()
            Log.auth.info("sign-in complete")
        } catch let error as ASWebAuthenticationSessionError where error.code == .canceledLogin {
            state = .signedOut
            Log.auth.info("sign-in cancelled by user")
        } catch {
            state = .failed(friendly(error))
            Log.auth.error("sign-in failed: \(Log.summary(for: error), privacy: .public)")
        }
    }

    // MARK: - Sign in with Apple (agrent-ios#193)

    /// Configure Apple's request: a FRESH nonce for this attempt — its hash to
    /// Apple, the raw value kept for the exchange — and the email, which
    /// Apple sends only on a first authorisation and the server needs to
    /// create or find the account.
    ///
    /// The email only: the server reads nothing else, and Apple gives a name
    /// once, on the first authorisation — asked for and not sent, it would be
    /// collected and lost.
    func prepareAppleRequest(_ request: ASAuthorizationAppleIDRequest) {
        let raw = AppleSignIn.makeNonce()
        let key = UUID().uuidString
        // Bounded: a request Apple never answers leaves its entry behind.
        if appleNonces.count >= 8 { appleNonces.removeAll() }
        appleNonces[key] = raw
        request.state = key
        request.requestedScopes = [.email]
        request.nonce = AppleSignIn.hashed(raw)
    }

    /// This session's sign-in made a new account behind «Hide My Email», so
    /// the person may have meant another (`RelayAccountNotice`).
    var isNewRelayAccount: Bool { TokenStore.load()?.newRelayAccount == true }

    /// «Вход с Apple» on this phone made this session, and with it the link in
    /// the person's Apple account (`DeletionPendingView`).
    var madeWithApple: Bool { TokenStore.load()?.appleUser != nil }

    /// The Apple requests waiting for an answer — for tests.
    var appleRequestsInFlight: Int { appleNonces.count }

    /// The raw nonce kept for a request's `state` — for tests, which pin that
    /// Apple was given ITS hash: raw and hash are both 64 hex characters, so
    /// only the pairing tells them apart.
    func appleNonce(forState key: String) -> String? { appleNonces[key] }

    /// Apple's answer: trade its identity token for this app's pair.
    func completeAppleSignIn(_ result: Result<ASAuthorization, Error>) async {
        // An answer while a sign-in is already running belongs to a request
        // that overlapped it: it neither cancels that sign-in nor races it.
        // Nor while a code is being asked for, whose ticket it would replace.
        guard state != .signingIn, state != .codeRequired else {
            if case .success(let authorization) = result,
               let key = (authorization.credential as? ASAuthorizationAppleIDCredential)?.state {
                appleNonces[key] = nil
            }
            Log.auth.info("apple answer ignored: a sign-in is already running")
            return
        }
        switch result {
        case .failure(let error):
            if (error as? ASAuthorizationError)?.code == .canceled {
                state = .signedOut
                Log.auth.info("apple sign-in cancelled by user")
            } else {
                state = .failed(AppleSignIn.Text.unavailableHere)
                Log.auth.error("apple authorization failed: \(Log.summary(for: error), privacy: .public)")
            }
        case .success(let authorization):
            guard let credential = authorization.credential as? ASAuthorizationAppleIDCredential,
                  let key = credential.state,
                  // Used up here, whatever happens next: a retry is a new
                  // request with a new nonce.
                  let raw = appleNonces.removeValue(forKey: key),
                  let data = credential.identityToken,
                  let token = String(data: data, encoding: .utf8)
            else {
                state = .failed(AppleSignIn.Text.failed)
                Log.auth.error("apple credential unusable: no identity token, or no nonce for its request")
                return
            }
            state = .signingIn
                signingInVia = .apple
            defer { signingInVia = nil }
            do {
                switch try await exchangeApple(identityToken: token, nonce: raw, user: credential.user) {
                case .granted:
                    await finishTokenSignIn()
                case .codeRequired(let pending):
                    awaitCode(pending)
                }
            } catch {
                if case .server(let status, let code, _) = error as? AuthError {
                    state = .failed(AppleSignIn.message(status: status, code: code))
                    // The server's code is not secret, and it is the only
                    // thing that tells `email_required` from `invalid_grant`.
                    Log.auth.error("apple exchange refused: \(status, privacy: .public) \(code ?? "no code", privacy: .public)")
                } else {
                    state = .failed(friendly(error))
                    Log.auth.error("apple sign-in failed: \(Log.summary(for: error), privacy: .public)")
                }
            }
        }
    }

    // MARK: - Passkey (agri-saas #3478)

    /// «Вход с passkey»: a challenge from the server, iOS's own passkey sheet
    /// with Face ID, then the server trades the signed answer for this app's
    /// pair. Existing accounts only, and no code step — a passkey IS the
    /// second factor (owner ruling 2026-12-10). Closing the sheet goes back
    /// to the buttons without a word.
    func signInWithPasskey() async {
        guard state != .signingIn, state != .codeRequired else { return }
        state = .signingIn
        signingInVia = .passkey
        defer { signingInVia = nil }
        do {
            let options: PasskeyAPI.SignInOptions = try await postUnauthenticated(
                PasskeyAPI.signInOptionsPath, body: [String: String]())
            guard let challenge = PasskeyAPI.bytes(base64URL: options.options.challenge) else {
                throw PasskeyCeremony.Failure.refused
            }
            let provider = ASAuthorizationPlatformPublicKeyCredentialProvider(
                relyingPartyIdentifier: options.options.rpId)
            let authorization = try await PasskeyCeremony().run(
                provider.createCredentialAssertionRequest(challenge: challenge))
            guard let assertion = authorization.credential as? ASAuthorizationPlatformPublicKeyCredentialAssertion,
                  let authenticatorData = assertion.rawAuthenticatorData,
                  let signature = assertion.signature
            else { throw PasskeyCeremony.Failure.refused }
            let granted: AppleSignIn.Granted = try await postUnauthenticated(
                PasskeyAPI.signInPath,
                body: PasskeyAPI.SignIn(challengeId: options.challengeId, response: .assertion(
                    credentialID: assertion.credentialID, clientDataJSON: assertion.rawClientDataJSON,
                    authenticatorData: authenticatorData, signature: signature, userID: assertion.userID)))
            saveTokenPair(granted, appleUser: nil)
            await finishTokenSignIn()
        } catch PasskeyCeremony.Failure.cancelled {
            state = .signedOut
            Log.auth.info("passkey sign-in cancelled by user")
        } catch {
            state = .failed(PasskeyText.signInFailed)
            Log.auth.error("passkey sign-in failed: \(Log.summary(for: error), privacy: .public)")
        }
    }

    /// A POST before anyone is signed in — no bearer, no cache: the answer may
    /// carry a token pair.
    private func postUnauthenticated<B: Encodable, T: Decodable>(_ path: String, body: B) async throws -> T {
        var req = URLRequest(url: Config.baseURL.appending(path: path))
        ClientHeader.stamp(&req)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONEncoder().encode(body)
        let (data, response) = try await NoURLCache.session.data(for: req)
        let status = (response as? HTTPURLResponse)?.statusCode ?? -1
        Log.auth.info("\(path, privacy: .public) → \(status, privacy: .public)")
        guard status == 200 else {
            let env = APIClient.envelope(from: data)
            throw AuthError.server(status: status, code: env?.code, message: env?.message)
        }
        return try JSONDecoder().decode(T.self, from: data)
    }

    // MARK: - Account deletion (agrent-ios#281)

    /// Said on the sign-in screen after the account was asked to be deleted:
    /// the date, and that signing in again can still undo it. Not a failure,
    /// so not `.failed`. In memory only, so it is cleared where a sign-in
    /// SUCCEEDS, not where one starts: a sign-in cancelled in the browser
    /// comes back to `.signedOut`, and the date would otherwise be gone.
    private(set) var signInNotice: String?

    /// Where a completed sign-in lands: the recovery screen when `/me` says
    /// this account's deletion is pending, the farm otherwise. Read from the
    /// `/me` the sign-in has just loaded — the one read made before any
    /// screen is shown.
    private func stateAfterSignIn() -> State {
        // Reached only once no hold is left, so the second-account notice has
        // been read and is over (`Tokens.newRelayAccount`).
        TokenStore.updateCurrent { $0.letIn() }
        // That `/me` was refused as suspended: `APIClient` marked the pair
        // before the read returned, so the mark is here to be read.
        if let tokens = TokenStore.load(), tokens.suspended == true {
            Log.auth.info("account suspended; showing the suspended screen")
            return .suspended(erasesAt: tokens.suspendedErasesAt)
        }
        guard let deletion = CurrentUserStore.shared.user?.deletion else { return .signedIn }
        Log.auth.info("account deletion pending; showing the recovery screen")
        return .deletionPending(erasesAt: deletion.erasesAt)
    }

    /// `/me` said a deletion is pending while a session was already open —
    /// a launch on stored tokens after a sign-in that left the recovery
    /// screen unanswered. Only a signed-in session moves; one signing in
    /// decides for itself (`stateAfterSignIn`).
    func deletionPendingSeen(_ deletion: CurrentUser.Deletion) {
        guard state == .signedIn else { return }
        state = .deletionPending(erasesAt: deletion.erasesAt)
        Log.auth.info("account deletion pending; showing the recovery screen")
    }

    /// A cancel of the pending deletion on its way, and its last refusal —
    /// final when no retry can help (`cancelRefused`). One cancel, two
    /// screens: the recovery screen's «Възстанови профила» (`restoreAccount`)
    /// and the suspended screen's «Отмени изтриването» (`cancelDeletion`). Only
    /// one of them is ever up.
    private(set) var cancellingDeletion = false
    private(set) var cancelError: String?
    /// The deletion is past cancelling: erased already, or its erasure is a
    /// moderator's termination, which the person cannot cancel. The screen
    /// then offers only Изход.
    private(set) var cancelRefused = false
    /// The farm whose code the server wants before it honours the cancel
    /// (agri-saas #3792): a farm that requires a second factor refuses the
    /// cancel with `403 MFA_REQUIRED` until this session presents it. The
    /// screen asks for that farm's code — `/api/account/**` is no farm route,
    /// so `FarmSecondFactor`'s app-wide prompt never hears of it — and the
    /// cancel goes again once the code is accepted (`cancelFactorAccepted`).
    /// A second farm that still wants one is named by the next refusal.
    private(set) var cancelOwesFactor: String?

    /// What a failed cancel leaves the screen able to do.
    enum CancelRefusal: Equatable {
        /// Past cancelling (`finalCancelRefusals`): only Изход is left.
        case pastCancelling
        /// A farm wants its code first, and the server named it.
        case owesFactor(slug: String)
        /// A farm wants its code first, and the server did not say which:
        /// a server before #3792's `params.tenantSlug`, which leaves the
        /// phone nowhere to send a code, so it says where it can be given.
        case factorOnWeb
        /// Anything else; trying again may help.
        case other
    }

    /// Sorts a cancel's refusal. Static and pure, so the sorting is tested
    /// without sending a cancel.
    static func cancelRefusal(_ error: Error) -> CancelRefusal {
        guard case APIClient.APIError.http(let status, let code?, _, let params, _) = error else { return .other }
        if finalCancelRefusals.contains(code) { return .pastCancelling }
        guard status == 403, code == "MFA_REQUIRED" else { return .other }
        if let slug = params?["tenantSlug"], !slug.isEmpty { return .owesFactor(slug: slug) }
        return .factorOnWeb
    }

    /// One handling of a cancel's refusal for both screens.
    private func cancelFailed(_ error: Error) {
        switch Self.cancelRefusal(error) {
        case .pastCancelling:
            cancelError = UserMessage.text(for: error)
            cancelRefused = true
        case .owesFactor(let slug):
            cancelError = AccountSuspensionText.codeNeeded(FarmSecondFactor.farmName(slug))
            cancelOwesFactor = slug
        case .factorOnWeb:
            cancelError = AccountDeletionText.cancelCodeOnWeb
        case .other:
            cancelError = UserMessage.text(for: error)
        }
    }

    /// The farm's code was accepted: the cancel goes again, from whichever
    /// screen is up. A suspension lifted meanwhile has swapped the screens,
    /// and the recovery screen's restore is then the cancel to send.
    func cancelFactorAccepted() async {
        cancelOwesFactor = nil
        switch state {
        case .suspended(erasesAt: _?): await cancelDeletion()
        case .deletionPending: await restoreAccount()
        default: return
        }
    }

    /// The code prompt for `slug` was closed without a code: the sentence
    /// stays, and the button asks again. Only for the farm it was asked for:
    /// the closing after an accepted code can land after the cancel sent again
    /// already named the next farm.
    func cancelFactorDismissed(for slug: String?) {
        if cancelOwesFactor == slug { cancelOwesFactor = nil }
    }

    /// The cancel's refusals that a retry cannot change.
    /// - `ACCOUNT_ALREADY_ERASED`: past the grace period.
    /// - `ACCOUNT_TERMINATED`: a moderator started the erasure (agri-saas
    ///   #1670). It reaches this screen when a suspension is lifted with the
    ///   erasure still running, or when the termination lands while the
    ///   screen is open; that cancel used to answer `ACCOUNT_SUSPENDED`.
    /// - `ACCOUNT_SUSPENDED`: what a server from before #1670 sends for both.
    static let finalCancelRefusals: Set<String> = [
        "ACCOUNT_ALREADY_ERASED", "ACCOUNT_TERMINATED", "ACCOUNT_SUSPENDED",
    ]

    /// Cancel the pending deletion (`DELETE /api/account/deletion`) and open
    /// the app. `wasRequested: false` — nothing was pending — is success.
    ///
    /// `/me` is read again, fresh, before the farm opens; when that read
    /// fails, the pending deletion is dropped from the held answer and its
    /// disk copy (`CurrentUserStore.deletionCancelled`) — either would send
    /// the person straight back here.
    /// Revoked sessions elsewhere stay revoked; the screen says so.
    func restoreAccount() async {
        guard case .deletionPending = state, !cancellingDeletion, !cancelRefused else { return }
        cancellingDeletion = true
        defer { cancellingDeletion = false }
        cancelError = nil
        cancelOwesFactor = nil
        let epoch = SessionEpoch.current
        do {
            _ = try await AccountDeletionAPI.cancel()
            guard SessionEpoch.isCurrent(epoch), case .deletionPending = state else { return }
            let fresh = await CurrentUserStore.shared.refresh()
            guard SessionEpoch.isCurrent(epoch), case .deletionPending = state else { return }
            // The server has cancelled it. A `/me` still saying "pending" did
            // not reach the server or predates the cancel: dropped in the same
            // turn as the state changes, so no render sees one without the
            // other, and no disk copy can bring it back.
            if fresh?.deletion != nil { CurrentUserStore.shared.deletionCancelled() }
            // ── STOPPED, AND STILL SUSPENDED ──
            //
            // Suspended while this screen was open: since agri-saas #1670 the
            // cancel is honoured for a deletion of the person's own, and the
            // `/me` after it is refused (`APIClient` has marked the pair).
            // «Профилът е възстановен.» and a farm that refuses everything
            // would be one true fact and one false one, so the suspended
            // screen says both — the deletion stopped, the access still not.
            if TokenStore.load()?.suspended == true {
                state = .suspended(erasesAt: nil)
                suspensionNotice = AccountSuspensionText.deletionCancelled
                Log.auth.info("account deletion cancelled; the account is suspended")
                return
            }
            state = .signedIn
            Log.auth.info("account deletion cancelled")
            // The farm replaces the recovery screen; said once that settles,
            // or nothing would tell a VoiceOver user the restore worked. High
            // priority, as `FarmGate`'s: a replaced screen's focus move is
            // what cuts a default one short.
            Task {
                try? await Task.sleep(for: .milliseconds(600))
                var line = AttributedString(AccountDeletionText.restored)
                line.accessibilitySpeechAnnouncementPriority = .high
                AccessibilityNotification.Announcement(line).post()
            }
        } catch {
            guard SessionEpoch.isCurrent(epoch) else { return }
            cancelFailed(error)
            Log.auth.error("account restore failed: \(Log.summary(for: error), privacy: .public)")
        }
    }

    // MARK: - The suspension (agrent-ios#283)

    /// Said on the suspended screen after the person stopped their own
    /// deletion there, or on the recovery screen just before it became this
    /// one: that the deletion is stopped and the access is not back.
    private(set) var suspensionNotice: String?

    /// A route refused this session with `ACCOUNT_SUSPENDED`; `APIClient`
    /// has marked the pair. A signed-in session moves to the suspended
    /// screen, and one already there takes `/me`'s latest word on a pending
    /// deletion. A session signing in decides for itself
    /// (`stateAfterSignIn`), and so does the recovery screen's cancel
    /// (`restoreAccount`), which has more to say than this can.
    func suspensionSeen() {
        guard let next = Self.stateOnSuspension(state, tokens: TokenStore.load()) else { return }
        if case .suspended = state {} else {
            suspensionNotice = nil
            SessionReset.accountSuspended()
            Log.auth.info("account suspended; showing the suspended screen")
        }
        state = next
    }

    /// Where a suspension refusal takes `state`, given the pair as it is now
    /// stored — nil to stay. Pure, for `AccountSuspensionTests`.
    ///
    /// The terms screen moves too: `init` puts the suspension first, and a
    /// refusal from the terms routes would otherwise leave an error there
    /// until a relaunch. Signing in, a code, and the recovery screen decide
    /// for themselves.
    static func stateOnSuspension(_ state: State, tokens: Tokens?) -> State? {
        guard let tokens, tokens.suspended == true else { return nil }
        switch state {
        case .signedIn, .termsPending, .accessKeyRequired, .ageConfirmationRequired:
            return .suspended(erasesAt: tokens.suspendedErasesAt)
        case .suspended(let erasesAt) where erasesAt != tokens.suspendedErasesAt:
            return .suspended(erasesAt: tokens.suspendedErasesAt)
        default:
            return nil
        }
    }

    /// The suspended screen is up. A launch on a suspended pair has only the
    /// Keychain's word for it, and a suspension can be lifted while the app
    /// is closed, so `/me` is asked once; a sign-in has just asked it.
    func suspendedScreenAppeared() async {
        guard suspensionFromKeychain else { return }
        suspensionFromKeychain = false
        await recheckSuspension()
    }

    /// Ask `/me` again — as the screen appears after a launch, and on every
    /// return to the foreground. A 200 is the suspension lifted (`APIClient`
    /// takes the marks off the pair), and the session goes where a sign-in
    /// would: the recovery screen if a deletion is pending, the farm
    /// otherwise. A refusal keeps the screen with `/me`'s latest word; no
    /// signal changes nothing, and a pair gone meanwhile lifts nothing.
    func recheckSuspension() async {
        guard case .suspended = state else { return }
        let epoch = SessionEpoch.current
        _ = await CurrentUserStore.shared.refresh()
        guard SessionEpoch.isCurrent(epoch), case .suspended = state,
              let tokens = TokenStore.load(), tokens.suspended != true else { return }
        // Nothing of this screen goes along: an error from a cancel tried
        // here would read on the next screen with nothing to explain it.
        // A final refusal does carry — a termination is still one. A code
        // owed is the recovery screen's to ask again, from its own button.
        cancelError = nil
        cancelOwesFactor = nil
        suspensionNotice = nil
        // The terms gate first, as a sign-in's own pair would say it: `/me`
        // answers past it, so a lift can find the terms still unaccepted.
        state = Self.held(tokens) ?? stateAfterSignIn()
        Log.auth.info("account suspension lifted")
    }

    /// «Отмени изтриването»: cancel the person's OWN pending deletion while
    /// the account is suspended. `DELETE /api/account/deletion` admits a
    /// suspended account for exactly this (agri-saas #1670), and the screen
    /// offers it only for a date from `/me`'s refusal, which is the server's
    /// word that the cancel will be honoured.
    ///
    /// The suspension stays: the deletion stopping does not give the farm
    /// back, and the screen says so rather than leaving it to be inferred.
    /// A refusal is `restoreAccount`'s — `ACCOUNT_TERMINATED` if a moderator
    /// terminated the account meanwhile, which is final.
    func cancelDeletion() async {
        guard case .suspended(erasesAt: _?) = state, !cancellingDeletion, !cancelRefused else { return }
        cancellingDeletion = true
        defer { cancellingDeletion = false }
        cancelError = nil
        cancelOwesFactor = nil
        let epoch = SessionEpoch.current
        do {
            // `APIClient` takes the date off the stored pair as the answer
            // lands, with the request's own pair (`deletionCancelled`).
            _ = try await AccountDeletionAPI.cancel()
            guard SessionEpoch.isCurrent(epoch) else { return }
            switch state {
            case .suspended:
                state = .suspended(erasesAt: nil)
                suspensionNotice = AccountSuspensionText.deletionCancelled
                Log.auth.info("account deletion cancelled; the account is suspended")
            case .deletionPending:
                // Lifted while the cancel was out (`recheckSuspension`): the
                // recovery screen is offering the deletion this just ended.
                CurrentUserStore.shared.deletionCancelled()
                state = .signedIn
                Log.auth.info("account deletion cancelled; the suspension was lifted meanwhile")
            default:
                return
            }
        } catch {
            guard SessionEpoch.isCurrent(epoch) else { return }
            cancelFailed(error)
            Log.auth.error("account deletion cancel failed: \(Log.summary(for: error), privacy: .public)")
        }
    }

    /// A deletion request on its way — on the client, not the page, so going
    /// Back and opening «Изтрий профила» again cannot send a second one.
    private(set) var requestingDeletion = false
    /// The session (`SessionEpoch`) whose deletion went out with Apple's code
    /// and may have been recorded, although no answer came. The server may have
    /// ended the link then, so a «revoked» afterwards is probably ours.
    private var appleCodeSentIn: Int?

    /// Ask the server to delete this account (`DeleteAccountView`'s one
    /// call). Throws what the page should say when it fails.
    ///
    /// The answer is applied only to the session that asked: Изход and
    /// another sign-in while it was out must not have THAT session ended by
    /// it (`SessionEpoch`, as `termsAccepted`). The app is kept alive for
    /// the request when it goes to the background — the answer is what ends
    /// the session, and one lost to suspension strands dead tokens. Given back
    /// when iOS's half minute is over (`AssistantKeepAlive`): with Apple's code
    /// the request may wait longer than that, and iOS kills an app that keeps it.
    ///
    /// A request that lands and loses its answer revokes this phone's session
    /// all the same, and then any retry meets a refused refresh:
    /// `notSignedIn`. That is not a failure to show on a page whose tokens are
    /// gone; it is the session already ended, so it is ended here too, and the
    /// sign-in screen says only what is known.
    ///
    /// ── Apple first, and never in the way (agri-saas #3881) ──
    ///
    /// An account with «Вход с Apple» shows Apple's sheet once more, after the
    /// person's own confirmation, for the code the server ends the link with.
    /// `appleLink` is what the page learned as it opened; nil asks again, for
    /// a few seconds. A closed sheet, a refusal or no answer sends the
    /// deletion without a code. The session is checked again after each wait:
    /// one that ended under the sheet has nothing to delete.
    ///
    /// After a code whose answer was lost, what the page knew is not used: the
    /// deletion may be recorded and the link gone, and Apple's sheet would then
    /// make the link anew for a session that can no longer send the code. The
    /// server is asked first, and a revoked session has no answer.
    func requestAccountDeletion(appleLink known: AccountDeletionAPI.AppleLink? = nil) async throws {
        guard !requestingDeletion else { return }
        requestingDeletion = true
        defer { requestingDeletion = false }
        let epoch = SessionEpoch.current
        var link = appleCodeSentIn == epoch ? nil : known
        if link == nil { link = await AccountDeletionAPI.appleLink(within: .seconds(5)) }
        guard SessionEpoch.isCurrent(epoch) else { return }
        var appleCode: String?
        if link?.asksApple == true { appleCode = await AppleCredential.deletionCode() }
        guard SessionEpoch.isCurrent(epoch) else { return }
        let grace = AssistantKeepAlive()
        grace.begin()
        defer { grace.end() }
        appleCodeSentIn = appleCode == nil ? nil : epoch
        do {
            let requested = try await AccountDeletionAPI.request(appleCode: appleCode)
            guard SessionEpoch.isCurrent(epoch) else { return }
            accountDeletionRequested(requested, appleConnected: link?.connected == true)
        } catch APIClient.APIError.notSignedIn {
            guard SessionEpoch.isCurrent(epoch) else { return }
            endSessionLocally(notice: AccountDeletionText.sessionEnded)
            Log.auth.info("account deletion: session already revoked; signed out")
        } catch {
            // A plain no: nothing was recorded, so nothing of ours ended the link.
            if !ChatPolicy.outcomeUnknown(error) { appleCodeSentIn = nil }
            throw error
        }
    }

    /// The deletion request was recorded (`AccountDeletionAPI.request`), and
    /// with it the server revoked every session — this phone's included.
    ///
    /// Ended here, locally and at once, rather than by asking first: the
    /// tokens are already dead, so any request in between would only meet a
    /// refused refresh. Изход's local half (`SessionReset`), without its
    /// revoke — there is nothing left for that to revoke. The date goes to
    /// the sign-in screen instead of an alert, which that refused refresh
    /// could tear down before it is read.
    private func accountDeletionRequested(_ requested: AccountDeletionAPI.Requested, appleConnected: Bool) {
        let recorded = AccountDeletionText.requested(erasesAt: requested.erasesAt, graceDays: requested.graceDays)
        let apple = AccountDeletionText.apple(requested.appleLink, connected: appleConnected)
        endSessionLocally(notice: [recorded, apple].compactMap { $0 }.joined(separator: " "))
        Log.auth.info("account deletion requested; signed out")
    }

    private func endSessionLocally(notice: String) {
        #if DEBUG
        // As `signOut`: under the seam the Keychain is the owner's, not ours.
        if UITestSeam.isActive {
            SessionReset.endSession(clearTokens: {}, cache: nil)
            signInNotice = notice
            state = .signedOut
            return
        }
        #endif
        // Read BEFORE the local clear, as `signOut` does: after it the farms
        // and the bearer are gone. Every session end tries the push removals,
        // not only «Изход» (#678) — see `SessionRevocation.unregisterThisDevice`.
        // After a refused refresh there is no bearer left and `farewell` is
        // nil, so nothing is sent; what stops the notifications then is
        // `PushRegistrar.reset`, which needs none.
        let farewell = PushRegistrar.shared.farewell(accessToken: TokenStore.load()?.accessToken)
        SessionReset.endSession()
        SessionRevocation.unregisterThisDevice(farewell)
        pendingCode = nil
        codeError = nil
        signInNotice = notice
        state = .signedOut
    }

    /// The terms are accepted (`TermsAcceptanceView`): the session is an
    /// ordinary one from here.
    ///
    /// The flag off and the access token expired in one step on `APIClient`
    /// (see `APIClient.termsAccepted`), so `/me` — the next request — first
    /// refreshes into a token minted after the acceptance. And only for the
    /// session that accepted: an Изход, or another sign-in, while this was
    /// out is not overruled by its answer.
    func termsAccepted() async {
        guard state == .termsPending else { return }
        let epoch = SessionEpoch.current
        await APIClient.shared.termsAccepted()
        _ = await CurrentUserStore.shared.load()
        guard SessionEpoch.isCurrent(epoch), state == .termsPending else { return }
        // The same landing as a sign-in: an account whose deletion is pending
        // goes to the recovery screen, not past it.
        state = stateAfterSignIn()
        Log.auth.info("terms accepted")
    }

    // MARK: - The second factor (agri-saas #1649, agrent-ios#274)

    /// Ask for the code: the code screen takes over until it is redeemed,
    /// refused for good, or abandoned.
    func awaitCode(_ pending: AppleSignIn.PendingCode) {
        signInNotice = nil
        pendingCode = pending
        codeError = nil
        state = .codeRequired
        Log.auth.info("apple sign-in needs a second factor")
    }

    /// Redeem the ticket with the six digits from the authenticator.
    ///
    /// A wrong code, a dropped connection or a busy server keeps the screen
    /// and the ticket; a used-up, expired or refused ticket ends this
    /// sign-in, because no code can redeem it (`AppleSignIn.codeOutcome`).
    /// An expired ticket is not even sent: the deadline is this phone's own.
    func submitCode(_ code: String) async {
        guard state == .codeRequired, let pending = pendingCode, !submittingCode else { return }
        guard Date() < pending.deadline else {
            endCode(AppleSignIn.Text.codeExpired)
            return
        }
        submittingCode = true
        defer { submittingCode = false }
        // Cleared first, so the same refusal twice in a row is still a change
        // the screen announces.
        codeError = nil
        do {
            var req = URLRequest(url: Config.baseURL.appending(path: AppleSignIn.codePath))
            ClientHeader.stamp(&req)
            req.httpMethod = "POST"
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try JSONEncoder().encode(AppleSignIn.CodeRequest(
                ticket: pending.ticket, code: code, codeVerifier: pending.verifier))

            // `NoURLCache.session`: the 200 carries the pair.
            let (data, response) = try await NoURLCache.session.data(for: req)
            let status = (response as? HTTPURLResponse)?.statusCode ?? -1
            Log.auth.info("apple code → \(status, privacy: .public)")
            guard pendingCode == pending else { return }
            if status == 200 {
                let granted = try JSONDecoder().decode(AppleSignIn.Granted.self, from: data)
                pendingCode = nil
                saveTokenPair(granted, appleUser: pending.appleUser)
                await finishTokenSignIn()
                return
            }
            let env = APIClient.envelope(from: data)
            // The server's code is not secret; the code typed is never logged.
            Log.auth.error("apple code refused: \(status, privacy: .public) \(env?.code ?? "no code", privacy: .public)")
            switch AppleSignIn.codeOutcome(status: status, code: env?.code, params: env?.params,
                                           expired: Date() >= pending.deadline) {
            case .retype(let text):
                codesRefused += 1
                codeError = text
            case .again(let text): codeError = text
            case .restart(let text): endCode(text)
            }
        } catch {
            guard pendingCode == pending else { return }
            Log.auth.error("apple code failed: \(Log.summary(for: error), privacy: .public)")
            if Date() >= pending.deadline {
                endCode(AppleSignIn.Text.codeExpired)
            } else {
                codeError = UserMessage.text(for: error)
            }
        }
    }

    /// Back to the sign-in buttons. The ticket is dropped here and expires
    /// on the server on its own; it never authenticated anything.
    func cancelCode() {
        guard state == .codeRequired, !submittingCode else { return }
        pendingCode = nil
        codeError = nil
        state = .signedOut
        Log.auth.info("second factor cancelled by user")
    }

    /// This sign-in is over and the reason is said on the sign-in screen.
    private func endCode(_ text: String) {
        pendingCode = nil
        codeError = nil
        state = .failed(text)
    }

    /// The holds come from the pair `saveTokenPair` just stored — by Apple's
    /// sign-in, its code step, or a passkey.
    private func finishTokenSignIn() async {
        signInNotice = nil
        suspensionNotice = nil
        if let held = Self.held(TokenStore.load()) {
            state = held
            Log.auth.info("token sign-in complete, held")
        } else {
            _ = await CurrentUserStore.shared.load()
            state = stateAfterSignIn()
            Log.auth.info("token sign-in complete")
        }
    }

    /// What Apple's identity token came back as: the pair, saved, or a
    /// ticket waiting for its code.
    private enum AppleStep {
        case granted
        case codeRequired(AppleSignIn.PendingCode)
    }

    private func exchangeApple(identityToken: String, nonce: String, user: String) async throws -> AppleStep {
        // Fresh per attempt, like the nonce. Its challenge declares that this
        // build can collect a second factor; its verifier is kept only if a
        // ticket comes back.
        let pkce = PKCE()
        var req = URLRequest(url: Config.baseURL.appending(path: AppleSignIn.path))
        ClientHeader.stamp(&req)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONEncoder().encode(AppleSignIn.Request(
            identityToken: identityToken, nonce: nonce, codeChallenge: pkce.challenge))

        // `NoURLCache.session`, as for the code exchange: the 200 carries the
        // pair. The identity token is never logged.
        let (data, response) = try await NoURLCache.session.data(for: req)
        let status = (response as? HTTPURLResponse)?.statusCode ?? -1
        Log.auth.info("apple exchange → \(status, privacy: .public)")
        switch try AppleSignIn.answer(status: status, data: data) {
        case .granted(let granted):
            saveTokenPair(granted, appleUser: user)
            return .granted
        case .codeRequired(let required):
            return .codeRequired(AppleSignIn.PendingCode(
                ticket: required.ticket, verifier: pkce.verifier,
                deadline: Date().addingTimeInterval(required.expiresIn), appleUser: user))
        case nil:
            let env = APIClient.envelope(from: data)
            throw AuthError.server(status: status, code: env?.code, message: env?.message)
        }
    }

    /// The pair of a sign-in that answers in Apple's shape. `appleUser` is
    /// Apple's id for a sign-in with Apple, and nil for a passkey, which
    /// answers in the same shape and must not be taken for one.
    private func saveTokenPair(_ granted: AppleSignIn.Granted, appleUser: String?) {
        // From nothing, as every sign-in starts — see `exchange`.
        SessionReset.beginFreshSession()
        TokenStore.save(Tokens(
            accessToken: granted.accessToken,
            refreshToken: granted.refreshToken,
            expiresAt: Date().addingTimeInterval(TimeInterval(granted.expiresIn)),
            termsPending: granted.termsPending ? true : nil,
            accessPending: granted.accessPending ? true : nil,
            agePending: granted.agePending ? true : nil,
            sessionID: UUID().uuidString,
            mintedAt: Date(),
            newRelayAccount: granted.newRelayAccount ? true : nil,
            appleUser: appleUser
        ))
    }

    func signOut() {
        #if DEBUG
        // UNDER THE SEAM THE KEYCHAIN IS NOT OURS TO CLEAR.
        //
        // The seam was written for a runner, whose Keychain is empty, and on
        // that reading `TokenStore.clear()` is a no-op. It is not a no-op on
        // the machine the seam is actually used on: the screenshot harness
        // runs against the owner's SIGNED-IN simulator, and there this line
        // destroys a real Google session that has to be re-established
        // through a browser.
        //
        // Silently, which is the worse half. `AgrentApp.openingState` returns
        // `.signedIn` whenever the seam is on, so the app carries on showing
        // `MainTabView` with the tokens already gone. Nothing on screen
        // changes at the moment the damage is done.
        //
        // The seam does not read the Keychain — `APIClient` hands out
        // `UITestSeam.stubTokens` — so there is nothing of the seam's to
        // clear here and nothing to lose by not clearing it.
        //
        // The singletons ARE the seam's to reset — they hold fixture data in
        // this process and nothing else — so the in-memory half of a real
        // sign-out still runs. The response cache is NOT purged: under the
        // seam its fixture entries are keyed on the fixture user, so the
        // owner's real entries are not the seam's to delete either.
        if UITestSeam.isActive {
            SessionReset.endSession(clearTokens: {}, cache: nil)
            state = .signedOut
            return
        }
        #endif

        // Read BEFORE the local clear, for the revoke below: `endSession`
        // deletes the Keychain item, and after it there is nothing to send.
        let refreshToken = TokenStore.load()?.refreshToken
        // And this phone's push registrations with the person's farms (#272),
        // with the access token their removal needs — gone after the clear
        // too, as `PushRegistrar.reset` forgets the farms.
        let farewell = PushRegistrar.shared.farewell(accessToken: TokenStore.load()?.accessToken)

        // ── LOCAL FIRST, AND WHOLE ──
        //
        // Tokens, identity, every per-user singleton and the response cache
        // (agri-saas#1191 P0.9 — see `SessionReset` for the list and the
        // reason for each entry). Synchronous and network-free: this cannot
        // fail for lack of signal, which is where a farm phone is when its
        // owner hands it to the next person.
        SessionReset.endSession()

        // ── THEN the server, best-effort ──
        //
        // `POST /api/auth/native/revoke` (agri-saas#1206): this device's
        // session only, one attempt in a detached task. NOT
        // `/api/auth/logout`: that clears a web cookie and would revoke
        // nothing. After the local clear and never awaited, so the network
        // can neither delay nor undo the sign-out — see `SessionRevocation`
        // for what "this device's session" is.
        //
        // The push removals go first, inside the same detached task: a
        // revoked session's access token is refused at once.
        SessionRevocation.revokeThisDevice(refreshToken: refreshToken, unregistering: farewell)

        pendingCode = nil
        codeError = nil
        cancelError = nil
        cancelRefused = false
        cancelOwesFactor = nil
        suspensionNotice = nil
        suspensionFromKeychain = false
        state = .signedOut
    }

    // MARK: - internals

    private func present(url: URL) async throws -> URL {
        try await withCheckedThrowingContinuation { cont in
            let s = ASWebAuthenticationSession(
                url: url,
                callbackURLScheme: Config.redirectScheme
            ) { callbackURL, error in
                if let error { cont.resume(throwing: error) }
                else if let callbackURL { cont.resume(returning: callbackURL) }
                else { cont.resume(throwing: URLError(.badServerResponse)) }
            }
            s.presentationContextProvider = self
            // Its own empty cookie jar, not Safari's (#379, owner 2026-10-21).
            // Safari's was shared for a one-tap sign-in, and that let a
            // website session in Safari decide how the app's sign-in ended.
            // Safari was signed in to the website as another account, so the
            // server refused the Google account into that session and sent
            // the sheet back to the login page, with nothing said, until the
            // owner changed Safari's session. A sign-in here starts from
            // nothing, so the account is the one picked in this sheet.
            //
            // The cost: Google doesn't remember the account between sign-ins,
            // so it asks for it each time. Password AutoFill still works, and
            // a phone signs in rarely.
            s.prefersEphemeralWebBrowserSession = true
            self.session = s
            s.start()
        }
    }

    private func exchange(code: String, verifier: String) async throws {
        var req = URLRequest(url: Config.baseURL.appending(path: "/api/auth/native/exchange"))
        ClientHeader.stamp(&req)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONEncoder().encode(["code": code, "code_verifier": verifier])

        // `NoURLCache.session`, not `URLSession.shared`: this POST is not
        // cacheable, but its 200 carries the access AND refresh tokens, and
        // "nothing lands in Cache.db" is cheaper to hold as a rule than to
        // argue per request (#134).
        let (data, response) = try await NoURLCache.session.data(for: req)
        let status = (response as? HTTPURLResponse)?.statusCode ?? -1
        Log.auth.info("native exchange → \(status, privacy: .public)")
        guard status == 200 else {
            // The envelope, not the body. This used to throw the raw
            // response text, which `friendly` then returned verbatim — so a
            // failed token exchange printed JSON onto the sign-in screen,
            // the exact defect `APIError.http` was restructured to remove
            // and the one screen that had not been restructured with it.
            let env = APIClient.envelope(from: data)
            throw AuthError.server(status: status, code: env?.code, message: env?.message)
        }
        let payload = try JSONDecoder().decode(ExchangeResponse.self, from: data)
        // A sign-in starts from NOTHING, before the new pair is saved — not
        // every session ends with Изход (a refused refresh clears only the
        // tokens), and the next account must not inherit what that left.
        SessionReset.beginFreshSession()
        TokenStore.save(Tokens(
            accessToken: payload.accessToken,
            refreshToken: payload.refreshToken,
            expiresAt: Date().addingTimeInterval(TimeInterval(payload.expiresIn)),
            sessionID: UUID().uuidString,
            mintedAt: Date()
        ))
    }

    /// Through `UserMessage`, like every other screen.
    ///
    /// This read `error.localizedDescription` as its fallback, which is
    /// precisely what `UserMessage`'s own header documents as the bug: the
    /// device reports en-BG, so a `URLError` rendered
    /// "Could not connect to the server." under a Bulgarian heading. Sign-in
    /// is the FIRST screen a farmer sees and the one most likely to fail —
    /// no signal, wrong configuration — so it was the worst place left
    /// holding the defect the rest of the app had fixed.
    private func friendly(_ error: Error) -> String {
        if case .server(_, let code, _) = error as? AuthError,
           code == "redirect_uri_not_allowed" || code == "invalid_redirect_uri" {
            // Configuration rather than a fault, and the only failure here
            // worth naming precisely — the generic sentence would send
            // somebody looking for a network problem that is not there.
            // The identifiers stay in Latin because they are things to
            // copy, not words to read.
            return """
            Сървърът отхвърли адреса за връщане на това приложение. \
            Добавете \(Config.redirectURI) в NATIVE_AUTH_REDIRECT_ALLOWLIST \
            на сървъра и създайте контейнера наново.
            """
        }
        if case .server(let status, let code, let message) = error as? AuthError {
            return UserMessage.httpText(status: status, code: code, message: message)
        }
        return UserMessage.text(for: error)
    }

    private struct ExchangeResponse: Decodable {
        let accessToken: String
        let refreshToken: String
        let expiresIn: Int
    }
}

/// A refusal from the auth endpoints, taken apart rather than carried whole.
///
/// It was `case server(String)` holding the raw response body, and
/// `friendly` returned that string unchanged — so the sign-in screen could
/// render `{"error":{"code":"invalid_grant","message":"…"}}` at a farmer.
/// Structured now, for the same reason and in the same shape as
/// `APIError.http`.
enum AuthError: Error {
    case server(status: Int, code: String?, message: String?)
}

extension AuthClient: ASWebAuthenticationPresentationContextProviding {
    nonisolated func presentationAnchor(for _: ASWebAuthenticationSession) -> ASPresentationAnchor {
        MainActor.assumeIsolated {
            UIApplication.shared.connectedScenes
                .compactMap { $0 as? UIWindowScene }
                .flatMap(\.windows)
                .first { $0.isKeyWindow } ?? ASPresentationAnchor()
        }
    }
}
