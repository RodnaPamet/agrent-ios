import Foundation

/// A real sign-out — agri-saas#1191 P0.9, the LOCAL half.
///
/// The plan's test, and the only one that matters: account B signing in on
/// the same phone after A signs out sees NOTHING of account A. Before this,
/// Изход cleared the tokens and `CurrentUserStore` and nothing else, so B got
/// A's unread badge, A's bottom bar, A's dashboard, A's queued sprays (in the
/// banner, and SENT under B's session — a БАБХ record attributed to the wrong
/// person), and A's cached journal, members and farm profile whenever the
/// network was slower than the disk.
///
/// ── Local, synchronous, and never waits on the network ──
///
/// Everything here runs before `AuthClient` flips to `.signedOut`, with no
/// `await` in front of it. A sign-out that depends on a request completing is
/// a sign-out that does not happen in a field. The server-side revoke is a
/// separate, fire-and-forget seam (`SessionRevocation`) that runs AFTER.
///
/// ── What is reset, store by store ──
///
/// Every `static let` singleton in the app is accounted for here, and
/// `SignOutHygieneTests.testEverySingletonIsAccountedFor` fails the build's
/// tests when a new one is added without joining this list.
///
///   RESET to its initial state, in `resetUserState()`:
///     · `CurrentUserStore.shared`   — A's name, email, role.
///     · `BottomTabsStore.shared`    — A's server-synced bar order and the
///                                      operator flag derived from A's role.
///                                      Per USER (it is A's `/me`), not per
///                                      device, so it is user data.
///     · `ExchangeUnreadStore.shared`— which of A's farm's threads are unread.
///     · `ChannelUnreadStore.shared` — how many new posts wait in A's channels.
///     · `ChannelPostRemoval.shared` — a post of A's waiting for «Отмени»: not
///                                      sent, so never deleted as B.
///     · `ChannelHelpful.shared` — the posts A found useful.
///     · `LiveUpdates.shared` — A's live stream, closed so B opens their own.
///     · `NotificationsStore.shared` — A's notifications on the open farm and the count (#471).
///     · `OutboxStore.shared`        — its in-memory list and its pause. The
///                                      QUEUE ON DISK IS NOT TOUCHED; see below.
///                                      Nor is `isClientTooOld` (#168): it is
///                                      the server's word on this BUILD, which
///                                      the next person runs too.
///     · `WaitingMessages.shared`    — A's personal messages with no signal
///                                      (agri-saas #3859), and the names of
///                                      A's conversations. From memory, from
///                                      the disk and with their key (#145), so
///                                      they are gone: never sent as B, nor
///                                      shown. A suspension ends no session
///                                      but erases these too
///                                      (`accountSuspended`).
///     · `RateLimitPause.messages`   — A's farm's message budget. B may be on
///                                      another farm, and a pause that is wrong
///                                      for B blocks B's sends for up to a
///                                      minute; a pause that is reset when it
///                                      was right for B costs exactly one 429,
///                                      which closes it again.
///     · `FeatureFlags.shared`       — the flags `/me` resolved for A's
///                                      cohort (agri-saas#1209). Never on disk,
///                                      so the reset is the whole of it; B's own
///                                      `/me` adopts B's.
///     · `DashboardPreferences.shared` — the Табло arrangement and the price
///                                      block's crop. Stored per DEVICE (there
///                                      is no server key), but it is a person's
///                                      choice, not a property of the phone,
///                                      and the crop A follows says something
///                                      about A's farm. Reset by default, per
///                                      the owner's rule; the cost is that two
///                                      people sharing a phone each re-arrange
///                                      after the other.
///     · `AccountAvatarStore.shared` — A's picture on the account card.
///                                      In memory only (#136), so the reset is
///                                      the whole of it; B's Админ asks for B's.
///     · `FarmModules.shared`        — which modules A's farm has switched on
///                                      (#905). In memory only; «Дом» says it
///                                      again for B's farm.
///     · `FarmStore.shared`          — which farm A had open (#179), and with
///                                      it `ActiveFarm.shared`, the mirror it
///                                      alone writes. B's sign-in settles B's
///                                      farm. A's CHOICE stays remembered on
///                                      the phone under A's id (`FarmMemory`),
///                                      for when A signs back in — it names a
///                                      farm A belongs to, never B's data.
///     · `PushRegistrar.shared`      — which of A's farms this phone is
///                                      registered with for push (#272). The
///                                      token itself is the PHONE's and is
///                                      kept; B registers it with B's farms.
///                                      The server's rows for A are removed by
///                                      the `DELETE`s `AuthClient.signOut`
///                                      sends ahead of the revoke. Its reset
///                                      also stops iOS accepting this app's
///                                      notifications and clears those shown,
///                                      which needs no signal and no bearer.
///     · `PushInbox.shared`          — a tapped notification not yet opened
///                                      (#368): A's farm and task, never
///                                      opened for B.
///     · `AIConsent.shared`          — whether A agreed to send AI requests to
///                                      the provider (#852). B is asked for
///                                      B's own answer.
///     · `PushPermission.shared`     — A's Профил switch, as read into memory.
///                                      A's stored choice stays under A's id,
///                                      for when A comes back; the iOS
///                                      permission and the closed card are the
///                                      phone's and stay too.
///
///   PURGED, then made unreachable by key:
///     · `ResponseCache.shared`      — `removeAll()` here, and every entry is
///                                      keyed on `CacheScope` (user + farm), so
///                                      a purge that does not run still cannot
///                                      serve A's bytes to B.
///
///   PARKED, not dropped:
///     · `PendingOperations.shared`  — A's queued operations stay on disk,
///                                      stamped with A's id, invisible to and
///                                      never sent by B, and resume when A
///                                      signs back in. Each is the only copy of
///                                      a record of regulated work.
///
///   NOT user data, left alone:
///     · `APIClient.shared`          — a session and a decoder. Its one piece of
///                                      state, an in-flight refresh, is made safe
///                                      by `APIClient.mayCommitRefresh`: a
///                                      refresh that lands after Изход no longer
///                                      writes A's tokens back into the Keychain,
///                                      and a request of A's still out is not
///                                      sent again with B's pair
///                                      (`refreshDecision`).
///     · `SessionIdentity.shared`    — cleared (it IS the session), by
///                                      `TokenStore.clear()` and again here.
///     · `@AppStorage("exchange.showMap")` and
///       `@AppStorage("locations.parcelMapMode")` — list-or-map and which map
///                                      renderer. How THIS SCREEN draws, chosen
///                                      for this phone's size and signal; they
///                                      name nothing of anybody's farm. Kept.
///
///   NOT singletons, and why they need nothing: every other store
///   (`AdminStore` — the members list and the farm's ЕИК/УРН —
///   `JournalStore`, `ExchangeInboxStore`, `ConversationStore`, …) is a
///   view's `@State`, and every view that owns one lives under `MainTabView`,
///   which `AgrentApp` tears down the moment `auth.state` leaves `.signedIn`.
///   Their requests in flight can only write to the store that is being
///   discarded — except where they write to a SINGLETON, which is what
///   `SessionEpoch` is for.
@MainActor
enum SessionReset {
    /// Clear the tokens, the identity, every per-user singleton, and the
    /// response cache. Returns the purge so a test can await it; the app
    /// does not, because nothing should wait on a file deletion.
    ///
    /// Parameters are seams for `SignOutHygieneTests`, which must not clear
    /// the Keychain or the response cache of whatever simulator it runs on.
    @discardableResult
    static func endSession(
        clearTokens: () -> Void = TokenStore.clear,
        identity: SessionIdentity = .shared,
        cache: ResponseCache? = .shared
    ) -> Task<Void, Never> {
        // FIRST: anything in flight that started under the old session is
        // now stale, and checks this before writing to a singleton.
        SessionEpoch.advance()
        clearTokens()
        identity.clear()
        resetUserState()
        return Task { await cache?.removeAll() }
    }

    /// The same, at the START of a sign-in, before the new tokens are saved.
    ///
    /// Because not every session ends with Изход. A refresh that is refused
    /// (401) clears the tokens and nothing else, and the app may be killed
    /// before anyone taps anything; the next person to sign in would then
    /// inherit whatever the last one left. A sign-in that starts from nothing
    /// does not depend on the previous session having ended cleanly.
    @discardableResult
    static func beginFreshSession(
        clearTokens: () -> Void = TokenStore.clear,
        identity: SessionIdentity = .shared,
        cache: ResponseCache? = .shared
    ) -> Task<Void, Never> {
        endSession(clearTokens: clearTokens, identity: identity, cache: cache)
    }

    /// The server suspended the account. The session goes on, on its one
    /// screen, but what this person had waiting to send does not stay on the
    /// phone behind it (#145, owner, 2026-12-28).
    static func accountSuspended() {
        WaitingMessages.shared.reset()
    }

    /// The app has started with nobody signed in. A refusal clears the tokens
    /// first, and the app may have ended before the rest was done: what that
    /// person had waiting is then still on the phone (#145). Only when the
    /// Keychain says that there are none (`TokenStore.isMissing`), never while
    /// it is locked.
    static func startedSignedOut() {
        WaitingMessages.shared.reset()
    }

    /// Every user-data singleton back to how a fresh launch finds it.
    ///
    /// THE LIST. A new `static let shared` that holds anything of a user's
    /// joins it, or `SignOutHygieneTests` fails — see the header for each
    /// entry's reason.
    static func resetUserState() {
        CurrentUserStore.shared.clear()
        BottomTabsStore.shared.reset()
        ExchangeUnreadStore.shared.reset()
        ChannelUnreadStore.shared.reset()
        ChannelPostRemoval.shared.reset()
        ChannelHelpful.shared.reset()
        LiveUpdates.shared.reset()
        NotificationsStore.shared.reset()
        // A file sent from another app, still waiting (#911).
        IncomingFiles.shared.forget()
        ConversationCall.shared.forget()
        // An invoice whose answer was lost (#918) is that person's.
        InvoiceForms.shared.reset()
        DeliveryNote.reset()
        OutboxStore.shared.reset()
        WaitingMessages.shared.reset()
        RateLimitPause.messages.reset()
        DashboardPreferences.shared.reset()
        // The crop a «Дом» price tile asked «Тенденции» for.
        TrendsFocus.shared.reset()
        // The filters the assistant opened a list with (#909).
        ScreenAsk.shared.reset()
        OnScreen.shared.reset()
        FeatureFlags.shared.reset()
        AccountAvatarStore.shared.reset()
        FarmLogoStore.shared.reset()
        HomeRingPress.shared.down = false
        // ЕПОРД's session in the in-app web view (#780): the farmer's, on
        // this phone, and not the next person's.
        Task { await EpordWebView.forget() }
        FarmModules.shared.reset()
        FarmStore.shared.reset()
        PushRegistrar.shared.reset()
        PushInbox.shared.reset()
        PushPermission.shared.reset()
        // A farm's pending code prompt was this person's (#689).
        FarmSecondFactor.shared.reset()
        // Whether this person agreed to AI processing (#852) is theirs.
        AIConsent.shared.reset()
        VoiceConsent.shared.reset()
        AnswerSpeaker.shared.reset()
        // A save still inside its five seconds was this person's.
        OneTapSaves.shared.reset()
        // Usage events not yet sent were this person's (#493).
        UsageEvents.shared.reset()
        // A half-made farm's name does not stay on a shared phone after its
        // person has gone (#197).
        FarmWizardDrafts(defaults: .standard).clear()
        // Which planned sprayings were put off with «Не сега» (#822).
        UserDefaults.standard.removeObject(forKey: EpordReminder.laterKey)
        // «Напомняне за ЕПОРД» is the PERSON's since #831 — this phone's copy
        // of their server setting — so the next person starts from their own.
        UserDefaults.standard.removeObject(forKey: EpordReminder.offKey)
        // Nor a generated ДНЕВНИК, which names the farm's producer (#246) —
        // normally gone with its sheet, but not if the app died under it.
        FarmRecordAPI.removeGenerated()
        // Nor a document preview, for the same reason (#684).
        PreviewFile.removeAll()
        // Nor the СЕУ and GPS packs, which are the farm's parcel outlines.
        ExportsAPI.removeKept()
        // Nor a voice recording that was never sent: it is this person's voice.
        VoiceNoteRecorder.removeLeftovers()
    }
}

/// Which session a piece of in-flight work belongs to.
///
/// A request that started under A and answers after Изход must not write A's
/// answer into a singleton B is about to read: `/me` resolving into
/// `CurrentUserStore`, the inbox's first page into the unread badge, a failed
/// bar save rolling `BottomTabsStore` back to A's order. Each captures the
/// epoch before its `await` and drops its result if the epoch has moved.
///
/// A counter rather than a check of WHO is signed in, because "A signed out
/// and A signed back in" is also a new session: the badge A had before is not
/// A's badge now.
@MainActor
enum SessionEpoch {
    private(set) static var current = 0

    static func advance() { current &+= 1 }

    static func isCurrent(_ epoch: Int) -> Bool { epoch == current }
}

/// Server-side revocation: end THIS DEVICE's session on agri-saas
/// (agri-saas#1191 P0.9, the server half; the route is agri-saas#1206).
///
/// ── Best-effort, fire-and-forget, AFTER the local clear ──
///
/// By the time this runs `SessionReset.endSession()` has already removed the
/// tokens, the identity and every per-user singleton. Nothing here can undo
/// or delay that: it is a detached task, never awaited, and its answer is
/// only logged. ONE attempt, no retry loop. Offline, the request fails and
/// the refresh token dies with the Keychain item it was in — nothing on this
/// phone can present it again, and the server expires it on its own
/// schedule. A retry would be SAFE (the route answers 200 even for an unknown
/// token, RFC 7009, so a second attempt cannot error for work the first
/// already did), but a retry queue that outlives the sign-out would be the
/// one piece of A's credential still on the phone after A left, which is
/// exactly what sign-out exists to prevent.
///
/// ── What it revokes: the session the credential DESCENDS FROM ──
///
/// The server ends the session the refresh token hangs from, plus every token
/// on it — not the account; the person's other phones stay signed in, per the
/// owner's "only this phone" decision. A native credential is a CHILD of the
/// session the browser sign-in created (#1206). Since #379,
/// `AuthClient.present` sets `prefersEphemeralWebBrowserSession = true`, so
/// that browser session lives in the sign-in sheet's own cookie jar and is
/// discarded with it. The session revoked here is therefore the app's alone.
/// A login to app.agrent.bg in Safari on the same phone is a separate session
/// and stays signed in. (While the sheet shared Safari's jar, a native
/// session could descend from that web login and end it too.)
///
/// ── Unauthenticated, by the route's construction ──
///
/// The refresh token IS the credential (`security: NO_AUTH` in the spec, the
/// pre-auth rate-limit tier, like `/token/refresh`), so no `Authorization`
/// header is sent — and there is none to send: the access token was cleared
/// with the rest. On `NoURLCache.session` rather than `APIClient` for the
/// same reason: no bearer, no refresh-on-401, no fixture seam, nothing in
/// Cache.db.
///
/// ── NOT `/api/auth/logout` ──
///
/// That route clears a web cookie. The native session is a bearer pair with
/// no cookie, so calling it would succeed and revoke nothing — a sign-out
/// that LOOKS server-side and is not. A source guard in
/// `SignOutHygieneTests` keeps it out of the sign-out path.
///
/// ── Until agri-saas#1206 deploys ──
///
/// The route is merged (in the route snapshot from agri-saas main a3df5f0,
/// documented). On a server that predates it, the request falls through to
/// NextAuth's `/api/auth/[...nextauth]` catch-all and is refused, and that
/// answer is ignored like any other: the outcome is the old one (the token
/// dies with the Keychain item).
enum SessionRevocation {
    /// `POST`, body `{ "refreshToken": "…" }` — the field name in both the
    /// route (`'refreshToken' in body`) and its `NativeRevokeRequest` schema.
    static let path = "/api/auth/native/revoke"

    /// The request as a pure value, so its path, method, headers and body are
    /// testable with no network. No `Authorization`; see above.
    static func request(refreshToken: String, baseURL: URL = Config.baseURL) -> URLRequest {
        var req = URLRequest(url: baseURL.appending(path: path))
        ClientHeader.stamp(&req)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        // A one-key String dictionary cannot fail to encode; `try?` keeps the
        // builder non-throwing for a caller that must not branch on it.
        req.httpBody = try? JSONEncoder().encode(["refreshToken": refreshToken])
        // Short: nobody waits on it, but a detached request hanging for the
        // session default (60s) keeps the token in memory that much longer.
        req.timeoutInterval = 15
        return req
    }

    /// Fire once and return at once. `send` is the seam for tests, which
    /// must never reach a real server; the app passes nothing.
    ///
    /// `refreshToken` is read by the caller BEFORE the local clear — after
    /// it, the Keychain has nothing left to read.
    ///
    /// `farewell`, when there is one, is this phone's push registrations
    /// (#272), removed FIRST and awaited inside the detached task: the revoke
    /// ends the session the access token belongs to, and the server refuses
    /// a revoked session's access token at once, so a removal sent after it
    /// would answer 401 and leave the person's rows behind. Both go through
    /// `send`, so a test sees their order.
    @discardableResult
    static func revokeThisDevice(
        refreshToken: String?,
        unregistering farewell: PushFarewell? = nil,
        send: @escaping @Sendable (URLRequest) async throws -> Int = SessionRevocation.sendOnce
    ) -> Task<Void, Never>? {
        // Nothing to present (a refused refresh already cleared it), or an
        // empty string the route would answer 400 to: no request at all.
        // Nor a removal — its bearer was cleared with the same pair.
        guard let refreshToken, !refreshToken.isEmpty else { return nil }
        let req = request(refreshToken: refreshToken)
        return Task.detached(priority: .utility) {
            await farewell?.send(using: send)
            do {
                let status = try await send(req)
                // The status and nothing else: a 200 says nothing about
                // whether a token matched (RFC 7009), and no token material
                // is ever logged.
                Log.auth.info("native revoke → \(status, privacy: .public)")
            } catch {
                Log.auth.info("native revoke not sent: \(Log.summary(for: error), privacy: .public)")
            }
        }
    }

    /// This phone's push removals on their own, for a session that ends
    /// WITHOUT «Изход» (#678): the server refused the session, or the account
    /// was asked to be deleted. There is no refresh token worth revoking then,
    /// but the push rows are still there, and on a shared farm phone they keep
    /// the previous person's notifications arriving after somebody else signs
    /// in.
    ///
    /// Best effort, one attempt, detached — as `revokeThisDevice`. Where the
    /// access token is already dead the removals answer 401 and change
    /// nothing; the server then cleans up when the next person registers this
    /// device token, because a token belongs to one person at a time
    /// (agri-saas #3219). Sending anyway costs one refused request and covers
    /// every case where the token still works, such as a deletion request.
    @discardableResult
    static func unregisterThisDevice(
        _ farewell: PushFarewell?,
        send: @escaping @Sendable (URLRequest) async throws -> Int = SessionRevocation.sendOnce
    ) -> Task<Void, Never>? {
        guard let farewell else { return nil }
        return Task.detached(priority: .utility) {
            await farewell.send(using: send)
        }
    }

    /// The real send: one request on the cache-less session, status out.
    @Sendable
    static func sendOnce(_ req: URLRequest) async throws -> Int {
        let (_, response) = try await NoURLCache.session.data(for: req)
        return (response as? HTTPURLResponse)?.statusCode ?? -1
    }
}
