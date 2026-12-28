import Foundation

/// Who is signed in.
///
/// ── Why this exists, and what it closes ──
///
/// The app knew its TOKENS and not its USER. That cost two things:
/// `assigneeUserId` on a field operation, which is `z.string().min(1)` —
/// required, not nullable — and the self-deactivation guard on the admin
/// screen, which had to fall back to the server's 403 after the tap.
///
/// Both were solvable only by reading the access token's claims, and
/// guessing which claim carries an id is exactly the kind of inference
/// this codebase has been bitten by repeatedly. `GET /api/auth/me` makes
/// the guess unnecessary.
///
/// ── `tenant` is WHERE A FIRST SIGN-IN STARTS, and nothing more ──
///
/// The response carries `{ user, tenant }` and the tenant block is a trap:
/// it comes from `tenantMemberships` ordered `createdAt asc, take 1` — the
/// user's OLDEST membership, not the one they are currently looking at.
/// For a single-tenant user those coincide; for anyone else they do not.
///
/// It was left out for that reason until farms stopped being pinned
/// (agrent-ios#179). It is read in ONE place: `FarmStore.resolve`, for a
/// person with no farm remembered on this phone — where the oldest
/// membership is a fair place to start and nil means "no farm yet". Which
/// farm is open is `FarmStore`'s answer, never this field's.
///
/// ── The path carries no tenant slug ──
///
/// So it sits outside the operator lockdown and a MECHANISATOR can call
/// it — which matters, because that persona is blocked from
/// `/users/assignable` and self-assignment is the only assignment they
/// can express.
struct CurrentUser: Decodable, Equatable, Sendable {
    let id: String
    let name: String?
    let email: String?

    /// The role IN THE OPEN FARM once anything has said what that is —
    /// `CurrentUserStore.user` carries it (#179 stage 3, see `inFarm`).
    /// Until then, and as `/me` sends it, the role on the OLDEST membership:
    /// the same caveat as the tenant block.
    ///
    /// It is NOT a permission decision either way. It is used only to decide
    /// whether to OFFER an affordance; the server decides.
    let role: String?

    /// The saved bottom-row order, or nil when never chosen.
    ///
    /// nil and `[]` are DIFFERENT and the column is nullable to keep them
    /// so: "never chose" draws the default, "deliberately cleared" does
    /// not. Collapsing them is unrecoverable.
    ///
    /// Nested inside `user`, beside `role` — confirmed by the server
    /// side after this was first written against a deployment that did
    /// not yet have the column. The earlier version read both here and
    /// at the envelope root, because a probe could only show where the
    /// field was NOT, and guessing wrong would have decoded nil forever
    /// rather than failing: a save that silently never persists. With the
    /// location known, the second read is noise.
    let bottomTabOrder: [String]?

    /// The account's picture, AS STORED on the server (agri-saas#1299/#1316),
    /// or nil for none — the account card then draws initials and asks
    /// nothing. A straight projection of `User.image`, in one of two shapes
    /// that are fetched differently; `AccountAvatarAPI.source` tells them
    /// apart and says why it matters (whose credentials go where).
    ///
    /// Optional AND decoded with `try?`: the spec does not require it, a
    /// server older than the field omits it (absent = null, never a third
    /// state), and a value this build cannot read must cost the picture,
    /// never the identity the spray sheet needs.
    let avatarUrl: String?

    /// The 07:15 channel digest (#620; agri-saas #3076): whether this person
    /// ALSO gets a morning recap of channel mentions and replies. Additive,
    /// never a batching of other pushes. The server sends a boolean always;
    /// nil is a server from before the field, and the switch is not drawn.
    let channelDigestOptIn: Bool?

    /// «Напомняне за ЕПОРД» (#831; agri-saas #3654): whether planned sprayings
    /// in ЕПОРД's 3–15 day window notify this person. ON by default on the
    /// server; nil is a server from before the field, and the device's own
    /// setting stands.
    let epordReminder: Bool?

    /// «Видяно» in personal conversations (agri-saas #3859): on by default on
    /// the server. nil is a server from before the field, and the switch is
    /// not drawn.
    let readReceipts: Bool?

    /// Whether this person has agreed to send AI requests to the provider
    /// (#852; agri-saas #3728). nil is a server from before the field, and
    /// `AIConsent` reads `/api/account/ai-consent` itself when it must know.
    let aiConsent: AIConsentState?

    /// Whether this person has declared they are 18 or older (agri-saas OD33,
    /// `user.ageConfirmedAt`). Three states, on purpose: true for a date,
    /// false for an explicit null — never declared — and nil when the key is
    /// absent, a server from before the field. Only `false` makes the farm
    /// wizard ask; nil asks nothing, so an older server is never sent a
    /// declaration it has no route for. The date itself is not kept: nothing
    /// here shows it.
    let ageConfirmed: Bool?

    /// Runtime feature flags as the server resolved them for this caller
    /// (agri-saas#1209) — at the ENVELOPE root, beside `user`, not inside it.
    ///
    /// DO NOT READ THIS FOR A DECISION; read `FeatureFlags.shared.isOn`. This
    /// value may have come from the on-disk copy of `/me` (cache-first), and
    /// flags must not outlive their launch. `CurrentUserStore` hands only a
    /// FRESH answer's flags to `FeatureFlags`; see that type for why.
    ///
    /// Optional, and decoded with `try?`, although the #1209 spec makes it
    /// `required`: an older server omits it (= all off), and a map this build
    /// cannot read must cost the flags, never the identity — `/me` failing to
    /// decode would leave the spray sheet with no `assigneeUserId`.
    /// `DecoderToleranceTests` holds `CurrentUser` to requiring `user` only.
    let featureFlags: [String: Bool]?

    /// The person's OLDEST membership, or nil for a person with no farm —
    /// see the header for the one place it is read.
    let tenant: Tenant?

    /// A deletion this person asked for and has not cancelled — nil when
    /// none is pending (agrent-ios#281, agri-saas #1597). Inside `user`,
    /// beside `role`. While it is set, the app shows only the recovery
    /// screen (`AuthClient.deletionPendingSeen`).
    ///
    /// Lenient like the picture: absent and null both mean nothing pending,
    /// so an older server never strands anyone on the recovery screen, and a
    /// value this build cannot read costs the field, never the identity. A
    /// SUSPENDED account never gets here: `/me` refuses it with
    /// `ACCOUNT_SUSPENDED` before composing a payload.
    let deletion: Deletion?

    struct Deletion: Decodable, Equatable, Sendable {
        let requestedAt: Date?
        /// When the erasure runs — the server's, said as it is and never
        /// derived here.
        let erasesAt: Date?

        private enum CodingKeys: String, CodingKey { case requestedAt, erasesAt }

        init(requestedAt: Date?, erasesAt: Date?) {
            self.requestedAt = requestedAt
            self.erasesAt = erasesAt
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            requestedAt = (try? c.decodeIfPresent(String.self, forKey: .requestedAt)).flatMap { $0 }
                .flatMap(BgDate.parseInstant)
            erasesAt = (try? c.decodeIfPresent(String.self, forKey: .erasesAt)).flatMap { $0 }
                .flatMap(BgDate.parseInstant)
        }
    }

    struct Tenant: Decodable, Equatable, Sendable {
        let id: String
        let name: String
        let slug: String
    }

    /// The server's permission tier for the membership `role` came from
    /// (agri-saas #1768, #1781): `computePermissions(role)` as it ships, of
    /// which the app reads one value. ADVISORY, like `role`: it decides what
    /// to offer, and `assertCanWrite` still decides the write.
    ///
    /// For the OLDEST membership, as `role` is — `/me` has no farm in its
    /// path. So `inFarm` replaces it with the open farm's own, from the farm
    /// list (agri-saas #1787), and drops it when another farm's role arrives
    /// without one: a tier is a function of a role (agrent-ios #312).
    ///
    /// Lenient: absent, null or unreadable is nil — "not told", never "may
    /// not write" — so a server from before the field takes no control away.
    let permissions: Permissions?

    /// Codable, because a remembered `Farm` carries its own (`ActiveFarm`).
    struct Permissions: Codable, Equatable, Hashable, Sendable {
        let canWrite: Bool
        /// The administrator's tier: abandoning an unfinished treatment
        /// (#326) is `assertCanAdmin`. Optional, unlike `canWrite`, because
        /// a farm remembered before this field (`ActiveFarm`) was written
        /// without it, and a missing key must not cost it its decode.
        var canAdmin: Bool? = nil
        /// Downloading the farm's files: the ДНЕВНИК as a PDF, the СЕУ and
        /// GPS packs (agri-saas #3877). Optional as `canAdmin` is, and for
        /// the same reason.
        var canExport: Bool? = nil
    }

    private enum Outer: String, CodingKey { case user, featureFlags, tenant }
    private enum Inner: String, CodingKey {
        case id, name, email, role, bottomTabOrder, avatarUrl, deletion, permissions, channelDigestOptIn, epordReminder
        // `navTrialLayout` is not read: the bottom-bar trial is retired
        // (agri-saas #3745) and the server sends it as null until it drops it.
        case ageConfirmedAt, aiConsent, readReceipts
    }

    init(from decoder: Decoder) throws {
        let outer = try decoder.container(keyedBy: Outer.self)
        let user = try outer.nestedContainer(keyedBy: Inner.self, forKey: .user)
        self.id = try user.decode(String.self, forKey: .id)
        self.name = try user.decodeIfPresent(String.self, forKey: .name)
        self.email = try user.decodeIfPresent(String.self, forKey: .email)
        self.role = try user.decodeIfPresent(String.self, forKey: .role)
        self.bottomTabOrder = try user.decodeIfPresent([String].self, forKey: .bottomTabOrder)
        self.avatarUrl = (try? user.decodeIfPresent(String.self, forKey: .avatarUrl)) ?? nil
        self.deletion = (try? user.decodeIfPresent(Deletion.self, forKey: .deletion)) ?? nil
        self.permissions = (try? user.decodeIfPresent(Permissions.self, forKey: .permissions)) ?? nil
        self.channelDigestOptIn = (try? user.decodeIfPresent(Bool.self, forKey: .channelDigestOptIn)) ?? nil
        self.epordReminder = (try? user.decodeIfPresent(Bool.self, forKey: .epordReminder)) ?? nil
        self.readReceipts = (try? user.decodeIfPresent(Bool.self, forKey: .readReceipts)) ?? nil
        self.aiConsent = (try? user.decodeIfPresent(AIConsentState.self, forKey: .aiConsent)) ?? nil
        if user.contains(.ageConfirmedAt) {
            self.ageConfirmed = (try? user.decodeNil(forKey: .ageConfirmedAt)) == false
        } else {
            self.ageConfirmed = nil
        }
        self.featureFlags = (try? outer.decodeIfPresent([String: Bool].self, forKey: .featureFlags)) ?? nil
        // Lenient like the flags: a tenant block that will not decode costs a
        // first sign-in its starting farm (it is asked to choose), never the
        // identity every other screen needs.
        self.tenant = (try? outer.decodeIfPresent(Tenant.self, forKey: .tenant)) ?? nil
    }

    /// A MECHANISATOR, as far as `role` knows — the open farm's role once the
    /// farm list has said it, the OLDEST membership's until then.
    ///
    /// `isOperatorAllowedPath` in the server's `guard.ts` is a middleware
    /// lockdown, not presentation: anything under `/api/t/{slug}/` outside
    /// `farm-tasks|field-operations|tasks|locations|agro` returns 403
    /// `operator_scope` for this role. So a tab whose screen calls
    /// anything else is not a tab this person has — it is a tab that
    /// errors.
    ///
    /// Only MECHANISATOR. READER and AUDITOR are refused *writes*
    /// (`mayWrite`), and whether the same path lockdown applies to them is
    /// not something this app has been told. Extending a rule past what was
    /// verified is how a screen gets taken away from somebody who could have
    /// used it.
    var isOperator: Bool { Self.isOperator(role: role) }

    static func isOperator(role: String?) -> Bool { role?.uppercased() == "MECHANISATOR" }

    /// May this person create a field operation? The same question as
    /// `mayWrite`: `createFieldOperation` calls `assertCanWrite`. An operator
    /// cannot — their job is COMPLETION (`/my-work`), and the path allowlist
    /// letting `/locations/:id/operations` through is not the write
    /// succeeding.
    var mayCreateOperations: Bool { mayWrite }

    /// Whether to OFFER a write: the server's own `canWrite` for the open
    /// farm (agri-saas #1768) — never whether one is allowed. `assertCanWrite`
    /// decides that, and a refusal after a role changed under a held answer
    /// is said by `WRITE_FORBIDDEN_FOR_ROLE`, naming the role.
    ///
    /// ── Told, not worked out (#312) ──
    ///
    /// This used to be the server's role ladder copied here — MECHANISATOR,
    /// READER and AUDITOR may not write — which drifts the moment a role's
    /// level moves there. The tier now comes from the farm list's row for the
    /// open farm (`inFarm`), or `/me`'s while the open farm's role is the one
    /// `/me` answered for.
    ///
    /// ── FAILS OPEN when not told ──
    ///
    /// Hiding a button from somebody who could have used it is worse than
    /// showing one that might be refused: the refusal is a sentence they can
    /// read and report, the absence is a feature they conclude does not
    /// exist. So no tier — a server from before it, a farm remembered before
    /// it, the moments before the list answers — offers the write, and the
    /// server's refusal is rendered.
    ///
    /// Named for what it is rather than for the first screen that needed it:
    /// exchange messaging gates the same way (open, send, close, block,
    /// unblock and retract are `assertCanWrite`; reading and marking read are
    /// `assertCanRead`).
    var mayWrite: Bool { permissions?.canWrite ?? true }

    /// Whether to OFFER an administrator's action — abandoning an unfinished
    /// treatment (#326) — on the server's `canAdmin` for the open farm.
    /// Fails open when not told, as `mayWrite` does and for the same reason:
    /// the server's refusal is a sentence that can be read, and the action is
    /// behind a confirmation either way.
    var mayAdmin: Bool { permissions?.canAdmin ?? true }

    /// Whether to OFFER a download of the farm's files, on the server's
    /// `canExport` for the open farm (agri-saas #3877: every export refuses a
    /// role without the right). Fails open when not told, as `mayWrite` does:
    /// the refusal (`ROLE_PERMISSION_WITHHELD`) is a sentence that can be
    /// read. A file somebody uploaded is not an export.
    var mayExport: Bool { permissions?.canExport ?? true }

    /// This person as they stand in ONE farm: `role` replaced by their role
    /// there, when it is known, and the tier with it — the farm's own when
    /// the farm list sent one. `/me`'s tier stays only while the role it was
    /// computed for is still the role in force; another farm's role without
    /// a tier of its own leaves none. Everything else is the person's own.
    func inFarm(role farmRole: String?, permissions farmTier: Permissions? = nil) -> CurrentUser {
        let roleHere = farmRole ?? role
        let tierHere = farmTier ?? (roleHere == role ? permissions : nil)
        guard roleHere != role || tierHere != permissions else { return self }
        return CurrentUser(id: id, name: name, email: email, role: roleHere,
                           bottomTabOrder: bottomTabOrder, featureFlags: featureFlags,
                           avatarUrl: avatarUrl, tenant: tenant, deletion: deletion,
                           permissions: tierHere, channelDigestOptIn: channelDigestOptIn,
                           epordReminder: epordReminder,
                           ageConfirmed: ageConfirmed, aiConsent: aiConsent, readReceipts: readReceipts)
    }

    init(id: String, name: String?, email: String?, role: String?,
         bottomTabOrder: [String]? = nil, featureFlags: [String: Bool]? = nil,
         avatarUrl: String? = nil, tenant: Tenant? = nil, deletion: Deletion? = nil,
         permissions: Permissions? = nil, channelDigestOptIn: Bool? = nil,
         epordReminder: Bool? = nil,
         ageConfirmed: Bool? = nil, aiConsent: AIConsentState? = nil, readReceipts: Bool? = nil) {
        self.id = id
        self.name = name
        self.email = email
        self.role = role
        self.bottomTabOrder = bottomTabOrder
        self.featureFlags = featureFlags
        self.avatarUrl = avatarUrl
        self.tenant = tenant
        self.deletion = deletion
        self.permissions = permissions
        self.channelDigestOptIn = channelDigestOptIn
        self.epordReminder = epordReminder
        self.ageConfirmed = ageConfirmed
        self.aiConsent = aiConsent
        self.readReceipts = readReceipts
    }
}

enum MeAPI {
    /// No tenant slug in the path, deliberately — see `CurrentUser`.
    static let path = "/api/auth/me"

    static func decode(from data: Data) async throws -> CurrentUser {
        try await APIClient.shared.decode(data, as: CurrentUser.self)
    }
}

/// Held for the session — identity does not change under an operator
/// mid-spray — and re-read from the network every time the app returns to
/// the foreground (`refresh()`, owner decision 2026-10-02).
///
/// It IS through `ResponseCache` (see `load()` — the 15-second offline launch
/// is why), scoped to the user by `CacheScope` and purged at Изход. That
/// matters for `featureFlags`, which ride in the same bytes: only a FRESH
/// answer's flags reach `FeatureFlags`, so a cached `/me` serves the identity
/// across launches and never the flags.
@Observable
@MainActor
final class CurrentUserStore {
    static let shared = CurrentUserStore()

    /// Who is signed in — with `role` as their role in the OPEN farm, when
    /// `FarmStore` knows it (#179 stage 3). Every screen reads this, so every
    /// role gate follows the farm that is open without knowing farms exist.
    var user: CurrentUser? { here(answered) }

    /// `/me` as it answered: its `role` is the OLDEST membership's.
    private var answered: CurrentUser?

    /// This person's role in the open farm, and the server's tier for it;
    /// nil while nothing has said, and then `/me`'s stand. Written by
    /// `FarmStore` alone — `adoptRoleHere`.
    private var roleHere: String?
    private var tierHere: CurrentUser.Permissions?
    /// ONE slot for `load()` and `refresh()` alike: whichever started first is
    /// the request, and the other awaits it. Two slots would mean two `/me`s
    /// racing to write `user` and the flags, and the later ANSWER — not the
    /// later request — would win.
    @ObservationIgnored private var inFlight: Task<CurrentUser?, Never>?

    /// Seams for `CurrentUserRefreshTests`: the two producers of `/me` — the
    /// cache-first one `load()` uses and the network-only one `refresh()`
    /// uses — and where a resolved answer is adopted. The app uses the real
    /// five. Tabs is a closure rather than a store because `BottomTabsStore`
    /// has a private init and no second instance to hand in.
    ///
    /// BOTH producers are seams, and that is what lets a test COUNT: every
    /// `/api/auth/me` this app sends is one call of one of these two closures
    /// (a source guard holds `MeAPI.path` to this file), so a fake that counts
    /// its calls counts the requests a launch or a foreground would send.
    @ObservationIgnored private let fetchCacheFirst: @MainActor () async -> Resolution
    @ObservationIgnored private let fetchFresh: @MainActor () async -> LoadState<CurrentUser>
    @ObservationIgnored private let identity: SessionIdentity
    @ObservationIgnored private let flags: FeatureFlags
    @ObservationIgnored private let adoptTabs: @MainActor (CurrentUser) -> Void
    @ObservationIgnored private let adoptOperator: @MainActor (Bool) -> Void

    /// What the cache-first read settled on: the user from the LAST publish
    /// that carried one (the network's when there is a network, the disk's
    /// when there is not), and the flags from a `.fresh` publish only.
    ///
    /// `freshFlags` — outer nil: no network answer arrived, so no flags may be
    /// adopted. Inner nil: a fresh answer from a server with no `featureFlags`
    /// key. See `commit`.
    struct Resolution {
        var user: CurrentUser?
        var freshFlags: [String: Bool]??
    }

    /// The real cache-first `/me`: published from disk first, then the network.
    ///
    /// The flags from a NETWORK answer only. `.loaded(_, .fresh)` is what
    /// `CachedResource.load` returns for a 200 (the app sends no
    /// `If-None-Match`, so a 304 does not arise); the cache-first publish and
    /// the offline fallback are both `.stale`. Stale flags are a kill switch
    /// that did not reach this phone, so they are never adopted — see
    /// `FeatureFlags`.
    @MainActor
    static func resolveCacheFirst() async -> Resolution {
        var resolution = Resolution()
        await CachedResource.loadShowingCacheFirst(MeAPI.path) { data in
            try await MeAPI.decode(from: data)
        } publish: { state in
            // Cache first, then the network answer if it differs. The LAST
            // publish wins, which is the fresh one when there is a network
            // and the cached one when there is not.
            if let value = state.value { resolution.user = value }
            if case .loaded(let value, .fresh) = state { resolution.freshFlags = .some(value.featureFlags) }
        }
        return resolution
    }

    init(
        fetchCacheFirst: @escaping @MainActor () async -> Resolution = {
            await CurrentUserStore.resolveCacheFirst()
        },
        fetchFresh: @escaping @MainActor () async -> LoadState<CurrentUser> = {
            await CachedResource.load(MeAPI.path) { data in try await MeAPI.decode(from: data) }
        },
        identity: SessionIdentity = .shared,
        // nil-then-`.shared` in the body rather than a `= .shared` default: a
        // default argument is evaluated outside the main actor, and
        // `FeatureFlags.shared` is main-actor state.
        flags: FeatureFlags? = nil,
        adoptTabs: @escaping @MainActor (CurrentUser) -> Void = {
            BottomTabsStore.shared.adopt($0.bottomTabOrder, isOperator: $0.isOperator)
        },
        adoptOperator: @escaping @MainActor (Bool) -> Void = {
            BottomTabsStore.shared.adoptOperator($0)
        }
    ) {
        self.fetchCacheFirst = fetchCacheFirst
        self.fetchFresh = fetchFresh
        self.identity = identity
        self.flags = flags ?? FeatureFlags.shared
        self.adoptTabs = adoptTabs
        self.adoptOperator = adoptOperator
    }

    /// Who is signed in — from cache first, like every other read.
    ///
    /// ── The only uncached read in the app, and it cost 15 seconds ──
    ///
    /// This went straight to `APIClient.data(for:)`. Offline that waits out
    /// the request timeout before returning nil, and it is the FIRST thing
    /// `MainTabView.task` awaits — so the whole app sat behind it on every
    /// cold launch with no signal. Measured on a real phone: 15.8 seconds
    /// from the task starting to anything else happening.
    ///
    /// It gates more than startup. The spray sheet of the time required
    /// a known user, so across a fresh launch in a field a farmer could not
    /// have recorded a spray at all — the offline outbox depended on an
    /// identity the app refused to remember.
    ///
    /// The in-memory `user` is kept for the session; the cache is what
    /// survives a launch. Both are needed: the first avoids a round trip
    /// per caller, the second avoids a network round trip per launch.
    func load() async -> CurrentUser? {
        if let user { return user }
        if let inFlight { return here(await inFlight.value) }

        // ── A `/me` that answers after Изход is not anybody's ──
        //
        // Started under A, resolved after A signed out: writing it to `user`
        // would hand B A's identity — the field operation's `assigneeUserId`,
        // the operator flag, the outbox's owner. So the epoch is captured
        // here and the result is dropped if it has moved.
        let epoch = SessionEpoch.current
        // Where the AI consent's writes stood when this read began: an answer
        // that started before one is not adopted over it (`AIConsent.writeMark`).
        let consentMark = AIConsent.shared.writeMark
        let task = Task<CurrentUser?, Never> {
            let resolution = await fetchCacheFirst()
            let resolved = resolution.user
            // `clear()` already let go of this task; touching `inFlight` now
            // could release a NEWER session's request instead.
            guard SessionEpoch.isCurrent(epoch) else { return nil }
            inFlight = nil
            if resolved == nil {
                Log.auth.error("could not resolve current user, cached or live")
            }
            commit(resolved, freshFlags: resolution.freshFlags, consentMark: consentMark)
            return resolved
        }
        inFlight = task
        return here(await task.value)
    }

    /// Re-read `/me` from the NETWORK, past the session memo, every time the
    /// app returns to the foreground (owner decision 2026-10-02) — so a flag
    /// flip, a role change or a bar saved on the web reaches a running app
    /// the next time it is opened, not at its next cold launch. Never on a
    /// timer while open: the owner chose that over a request every 30 s from
    /// a phone in a field.
    ///
    /// ── Coalesced with whatever `/me` is already in flight ──
    ///
    /// A `load()` in flight reads the network too (cache first, THEN the
    /// network), so its answer is as fresh as this one would be and a second
    /// request would only race it to `user`. Its result is returned as is.
    ///
    /// ── A failure changes NOTHING — unlike a cold offline launch ──
    ///
    /// A launch with no signal runs with every flag off: it has no fresh
    /// answer at all, and the cached one may predate a kill switch. Here the
    /// session already HOLDS a fresh answer (from launch or an earlier
    /// foreground), and a refresh that cannot reach the server has learned
    /// nothing that contradicts it — an already-fresh value beats an unknown.
    /// Flipping flags off on failure would make a surface vanish whenever a
    /// farmer opens the app at the edge of a field and come back when they
    /// walk in. If the session never had a fresh answer its flags are still
    /// all off, so keeping them keeps that too.
    ///
    /// The user is kept for the same reason, and because the spray sheet
    /// needs an identity to record offline.
    @discardableResult
    func refresh() async -> CurrentUser? {
        if let inFlight { return here(await inFlight.value) }

        // The same guard as `load()`: an answer for A that lands after Изход
        // is dropped, flags and all — B must not open on A's cohort.
        let epoch = SessionEpoch.current
        let consentMark = AIConsent.shared.writeMark
        let task = Task<CurrentUser?, Never> {
            let answer = await fetchFresh()
            guard SessionEpoch.isCurrent(epoch) else { return nil }
            inFlight = nil
            // `.fresh` only. `CachedResource.load` gives nothing else for a
            // 200; a `.stale` here would be a disk copy, and flags are never
            // adopted from one.
            guard case .loaded(let fresh, .fresh) = answer else {
                Log.auth.info("foreground /me refresh failed; keeping the session's user and flags")
                return answered
            }
            commit(fresh, freshFlags: .some(fresh.featureFlags), consentMark: consentMark)
            return fresh
        }
        inFlight = task
        return here(await task.value)
    }

    /// Who is signed in, as far as a `/me` ALREADY ASKED will say — never a
    /// request of its own. For `OfflinePrefetch`, and for nothing that needs
    /// an answer when there is none.
    ///
    /// ── Why the prefetch must not ask ──
    ///
    /// It used to: `CachedResource.load(MeAPI.path)` straight, past this
    /// store. It runs at the two moments this store is ALREADY asking — the
    /// launch task's `load()` and the foreground handler's `refresh()`, in
    /// the same handler — so every foreground sent `/me` twice, and every
    /// cold launch too. Two answers, only one of which reached `user` and the
    /// flags; the other wrote the cache and was thrown away.
    ///
    /// What the prefetch wanted from it was the CACHE ENTRY, so a cold launch
    /// in a field has an identity. Both of this store's producers write
    /// `ResponseCache` on a 200 (`CachedResource.load` does, under both), so
    /// the entry is written by the request that is happening anyway.
    ///
    /// ── Why not `load()` ──
    ///
    /// `load()` starts a request when there is no user and none in flight —
    /// which is exactly the offline launch, where it would send a second
    /// `/me` into the same dead link. This one waits for a request in flight
    /// (so the prefetch's own writes land under the identity that answer
    /// adopts) and otherwise returns what is held, nil included.
    func settled() async -> CurrentUser? {
        if let inFlight { return here(await inFlight.value) }
        return user
    }

    /// The open farm's role for this person: `FarmStore`'s to say, as it
    /// opens a farm or reads the farm list. nil when nothing knows it.
    ///
    /// The bar is the one consumer that HOLDS the operator flag rather than
    /// reading it from `user`, so it is told — the flag alone. Re-adopting the
    /// whole `/me` would put back a bar order saved since `/me` answered. And
    /// told even before `/me` has answered: a remembered MECHANISATOR's
    /// offline launch then draws their own tabs, not tabs that 403.
    func adoptRoleHere(_ role: String?, permissions: CurrentUser.Permissions? = nil) {
        guard role != roleHere || permissions != tierHere else { return }
        roleHere = role
        tierHere = permissions
        adoptOperator(CurrentUser.isOperator(role: user?.role ?? role))
    }

    /// `/me`'s answer as it stands in the open farm.
    private func here(_ answer: CurrentUser?) -> CurrentUser? {
        answer?.inFarm(role: roleHere, permissions: tierHere)
    }

    /// The server cancelled this person's deletion (`AuthClient.restoreAccount`)
    /// and no fresh `/me` has said so yet — the refresh after it failed, or
    /// coalesced onto one that predates it. Dropped from the session's answer
    /// AND from the disk copy, because either would send a restored person
    /// back to the recovery screen: an offline launch reads the copy, and
    /// offline the restore cannot be sent again. Losing the copy costs an
    /// offline cold launch its identity until the next `/me`; being shut out
    /// of the farm would cost more.
    func deletionCancelled() {
        guard let held = answered, held.deletion != nil else { return }
        answered = CurrentUser(id: held.id, name: held.name, email: held.email, role: held.role,
                               bottomTabOrder: held.bottomTabOrder, featureFlags: held.featureFlags,
                               avatarUrl: held.avatarUrl, tenant: held.tenant, deletion: nil,
                               permissions: held.permissions, channelDigestOptIn: held.channelDigestOptIn,
                               epordReminder: held.epordReminder,
                               ageConfirmed: held.ageConfirmed, aiConsent: held.aiConsent,
                               readReceipts: held.readReceipts)
        guard let scope = CacheScope.current(for: MeAPI.path, identity: identity) else { return }
        let key = ResponseCache.key(scope: scope, pathAndQuery: MeAPI.path)
        Task { await ResponseCache.shared.remove(key) }
    }

    /// The picture this person just set or removed on Профил (#333).
    ///
    /// The server answers an upload with the new `avatarUrl` and a removal
    /// clears it to null, which is exactly what the next `/me` would say. So
    /// it's adopted from that answer rather than by asking `/me` again. The
    /// disk copy keeps the old value until the next `/me`, which only an
    /// offline cold launch reads, and a picture can't be fetched offline
    /// anyway.
    func adoptAvatarURL(_ avatarURL: String?) {
        guard let held = answered, held.avatarUrl != avatarURL else { return }
        answered = CurrentUser(id: held.id, name: held.name, email: held.email, role: held.role,
                               bottomTabOrder: held.bottomTabOrder, featureFlags: held.featureFlags,
                               avatarUrl: avatarURL, tenant: held.tenant, deletion: held.deletion,
                               permissions: held.permissions, channelDigestOptIn: held.channelDigestOptIn,
                               epordReminder: held.epordReminder,
                               ageConfirmed: held.ageConfirmed, aiConsent: held.aiConsent,
                               readReceipts: held.readReceipts)
    }

    /// The «Видяно» choice the server has just stored: Профил opened again
    /// before the next `/me` must not show the old one.
    func adoptReadReceipts(_ on: Bool) {
        guard let held = answered, held.readReceipts != on else { return }
        answered = CurrentUser(id: held.id, name: held.name, email: held.email, role: held.role,
                               bottomTabOrder: held.bottomTabOrder, featureFlags: held.featureFlags,
                               avatarUrl: held.avatarUrl, tenant: held.tenant, deletion: held.deletion,
                               permissions: held.permissions, channelDigestOptIn: held.channelDigestOptIn,
                               epordReminder: held.epordReminder,
                               ageConfirmed: held.ageConfirmed, aiConsent: held.aiConsent, readReceipts: on)
    }

    /// The one place a resolved `/me` is adopted, by both paths, and only
    /// AFTER each has checked the epoch.
    ///
    /// `freshFlags` — outer nil: no fresh answer, keep what the session has
    /// (all off at launch). Inner nil: a fresh answer from a server with no
    /// `featureFlags` key, which `adopt` reads as all off.
    private func commit(_ resolved: CurrentUser?, freshFlags: [String: Bool]??, consentMark: Int) {
        if let resolved {
            // The identity everything per-user is keyed on — the response
            // cache and the outbox's owner. Adopted from the SERVER's
            // answer, never from anything on disk that preceded it.
            identity.adopt(resolved.id)
            // The bar, HERE rather than after `load()` in `MainTabView.task`
            // where it used to be: a refresh needs it too, and so does a
            // `load()` another screen started that the launch coalesced
            // onto. Same answer, same moment, one place. As it stands in the
            // open farm: the operator's tab set is a farm's, not the oldest's.
            adoptTabs(resolved.inFarm(role: roleHere, permissions: tierHere))
        }
        answered = resolved
        if let freshFlags { flags.adopt(freshFlags) }
        // Only a FRESH answer's AI consent (#852), by the same test: a cached
        // `/me` may be from before the person agreed, and would ask again.
        if freshFlags != nil { AIConsent.shared.adopt(resolved?.aiConsent, readAt: consentMark) }
        // The server's «Напомняне за ЕПОРД» (#831) is the truth; the device
        // setting the card reads is its cache.
        EpordReminder.adoptServer(resolved?.epordReminder)
    }

    /// Back to a fresh launch's state — part of `SessionReset`. The request
    /// in flight is let go rather than cancelled: it may be the same one a
    /// caller is awaiting, and the epoch guard above already discards it.
    func clear() {
        answered = nil
        roleHere = nil
        tierHere = nil
        inFlight = nil
    }

    #if DEBUG
    /// For `SignOutHygieneTests`, which needs A signed in without a network.
    func adoptForTesting(_ user: CurrentUser) { answered = user }
    #endif
}
