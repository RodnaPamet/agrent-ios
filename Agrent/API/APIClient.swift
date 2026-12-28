import Foundation
import Network

/// One place that knows about bearer tokens, refresh and idempotency.
///
/// TWO THINGS THIS DOES THAT A NAIVE CLIENT WOULD NOT:
///
/// 1. Refresh ONCE on a 401, then retry. Without the single-flight guard a
///    screen firing three requests at once refreshes three times and races.
/// 2. Carry the CALLER's `Idempotency-Key`. Where a route honours one the
///    server dedupes on it (`clientMutationId`, unique per tenant), so a
///    request whose RESPONSE was lost — the ordinary case on a tractor —
///    replays without writing a second row. A regulatory diary must not
///    double-record.
///
///    It used to say "on every create", which was never true: honouring is
///    per ROUTE (ROADMAP.md, "Writes: the rule is per-usecase"). The ones
///    that pass a key kept across retries today: journal create, field
///    operation (the outbox replays with the operation's own id), task
///    status, the grain cost create, the insurance lead, and the exchange
///    message send (#114, from `MessageSendKeys`). `post` still DEFAULTS to
///    a fresh key per call, which protects nothing — a caller that needs
///    dedupe must pass its own.
actor APIClient {
    static let shared = APIClient()

    /// The refresh in flight, and whose: another session's callers do not
    /// join it (`Tokens.sessionID`).
    private struct Refreshing {
        let sessionID: String?
        let task: Task<Tokens, Error>
    }

    private var refreshing: Refreshing?
    /// The server's «not yet» to a refresh, and whose session met it.
    private var refreshPause: RefreshPause?
    /// Watches for another network while `refreshPause` holds.
    private var networkWatch: Task<Void, Never>?
    /// Which farms a refresh was already spent on after the edge refused them.
    private var farmAsks = FarmTokenAsks()
    /// Cancels of the account's deletion that succeeded (#283). A `/me`
    /// refusal sent before one and answered after it may still carry the
    /// date the cancel just removed, so its word on the deletion is taken
    /// only when no cancel landed while it was out.
    private var deletionCancels = 0

    /// Prisma serialises through Next as `2026-09-12T10:00:00.000Z` — ISO 8601
    /// WITH fractional seconds. Foundation's `.iso8601` strategy rejects those
    /// outright, so every entry fails to decode and the list comes back empty
    /// with a decoding error rather than anything that names the cause. Accept
    /// both spellings.
    ///
    /// Through `BgDate.parseInstant`, a `Sendable` format style: the strategy
    /// is a `@Sendable` closure, and the two `ISO8601DateFormatter`s it used to
    /// capture were this app's only standing concurrency warnings (#195).
    private let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .custom { decoder in
            let text = try decoder.singleValueContainer().decode(String.self)
            if let date = BgDate.parseInstant(text) {
                return date
            }
            throw DecodingError.dataCorrupted(.init(
                codingPath: decoder.codingPath,
                debugDescription: "Not an ISO 8601 date: \(text)"
            ))
        }
        return d
    }()
    /// NOT `URLSession.shared`, and the difference is a minute of spinner.
    ///
    /// ── Measured on a real phone, in a field's worth of signal ──
    ///
    /// The shared session's `timeoutIntervalForRequest` is 60 seconds. Put
    /// an iPhone into airplane mode and iOS commonly leaves Wi-Fi ON — so
    /// the device still has a link to a router and believes it has
    /// connectivity. The request does not fail fast; it waits the full
    /// sixty seconds before `CachedResource` is ever allowed to fall back.
    ///
    /// The owner saw exactly this: Локации stuck on a loading spinner
    /// after turning airplane mode on, having loaded instantly from cache
    /// moments earlier. Nothing was broken — the cache was populated and
    /// correct. The app simply refused to look at it for a minute.
    ///
    /// ── Why fifteen ──
    ///
    /// Long enough for a 17 KB payload over a poor rural connection, and
    /// short enough that a farmer holding a phone concludes "no signal"
    /// rather than "broken app". A spinner that resolves in fifteen
    /// seconds is a slow network; one that resolves in sixty is neither
    /// believed nor waited for.
    ///
    /// `waitsForConnectivity` is false by default for a non-background
    /// session and is set explicitly, because the failure it produces when
    /// true — waiting indefinitely rather than erroring — is precisely the
    /// behaviour this file exists to avoid.
    ///
    /// ── And no URL cache (#134) ──
    ///
    /// Built from `NoURLCache.configuration()`, so `urlCache` is nil: no
    /// response this session receives — the staff directory and ЕГН/ЕИК/УРН
    /// included — reaches Cache.db. `ResponseCache` is the app's only disk
    /// cache. A static function rather than an inline closure so
    /// `NoURLCacheTests` can assert on the configuration itself.
    private let session = URLSession(configuration: APIClient.sessionConfiguration())

    /// The session for a GENERATED DOCUMENT (#246) — `session` in every way
    /// but one. agri-saas builds the БАБХ ДНЕВНИК before it sends a byte, on
    /// a 60-second budget, so fifteen seconds of silence there is the work
    /// being done, not a dead line. Its own session rather than a request
    /// timeout: the session's idle limit is what governs, and a document is
    /// the one request in this app that is allowed to think.
    private let documentSession = URLSession(configuration: APIClient.documentSessionConfiguration())

    /// The session for the assistant's STREAM (#483): `session` in every way
    /// but its idle limit. The server sends a heartbeat every 25 seconds
    /// (agri-saas `HEARTBEAT_INTERVAL_MS`) while the model and its tools
    /// work, and nothing else between events, so fifteen seconds of quiet
    /// is a question being thought about, not a dead line. With fifteen, the
    /// owner's second question ended in «Сървърът не отговори навреме.»
    /// while the server was still answering (2026-11-01). Sixty: two
    /// heartbeats, so one late beat does not end the turn.
    private let streamSession = URLSession(configuration: APIClient.streamSessionConfiguration())

    static func streamSessionConfiguration() -> URLSessionConfiguration {
        let configuration = sessionConfiguration()
        configuration.timeoutIntervalForRequest = 60
        return configuration
    }

    static func documentSessionConfiguration() -> URLSessionConfiguration {
        let configuration = sessionConfiguration()
        configuration.timeoutIntervalForRequest = 90
        return configuration
    }

    static func sessionConfiguration() -> URLSessionConfiguration {
        let configuration = NoURLCache.configuration()
        configuration.timeoutIntervalForRequest = 15
        configuration.waitsForConnectivity = false
        #if DEBUG
        // THE UI TEST SEAM, and the only place in the networking layer that
        // knows it exists.
        //
        // `URLProtocol.registerClass` is the usual incantation and does NOT
        // work here: it registers into the global list that `URLSession.shared`
        // consults, and this session is built from its own configuration, which
        // carries its own `protocolClasses`. It would not catch
        // `AuthClient.exchange` either, which since #134 uses
        // `NoURLCache.session` — and that path is unreachable under the seam
        // anyway, because the app never shows the sign-in screen that starts it.
        //
        // PREPENDED rather than replacing the list: the default protocols still
        // handle anything `FixtureURLProtocol.canInit` declines, and `canInit`
        // re-reads `UITestSeam.isActive` so the ordering cannot matter on a
        // normal run. On a normal run this `if` is false and the configuration
        // is byte-for-byte what it has always been.
        if UITestSeam.isActive {
            configuration.protocolClasses =
                [FixtureURLProtocol.self] + (configuration.protocolClasses ?? [])
        }
        #endif
        return configuration
    }

    private let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        return e
    }()

    enum APIError: LocalizedError {
        case notSignedIn
        /// A farm path built while no farm was open (`FarmPath`, #192):
        /// refused before a request leaves, because the only farm it could
        /// have gone to is one the person did not choose. No screen asks in
        /// that state — `FarmGate` shows nothing farm-scoped without a farm —
        /// so this is a read that outlived its farm, or a bug, never a
        /// person's mistake.
        case noFarmOpen
        /// 409 STALE_DATA, or a 409 with no code — never another code, which
        /// is an `.http` (`conflict(from:)`, #240). `currentVersion` is what
        /// the server holds now —
        /// resend with `If-Match: currentVersion` to take-server, or show the
        /// operator both. NEVER treat this as a save: the web modal closed
        /// like a success on 409 and parked the write where nothing could
        /// resolve it (#921/#922).
        case conflict(currentVersion: Int?, expectedVersion: Int?)
        /// 426 from middleware means THIS CLIENT IS TOO OLD, not that the
        /// write was refused. Both web drains used to mistake it for a
        /// terminal payload rejection and park the whole queue; they now keep
        /// every item untouched and stop (agri-saas#938). So does this app's
        /// outbox, which also stops asking for the rest of the process
        /// (`OutboxStore.isClientTooOld`, agrent-ios#168).
        ///
        /// The gate reads `x-agrent-client-version`, which this app declares
        /// on every request since #169 (`ClientHeader.contractVersion`). It
        /// is 1, and so is the server's floor, so nothing answers this app
        /// with a 426 yet: the day the floor passes this build's contract,
        /// every gated route does. «Нов запис» then keeps a record for the
        /// updated app (`TreatmentAttempt.mayWait`, #169).
        case clientTooOld
        /// 304 Not Modified — the server confirms the cached copy is current.
        ///
        /// Asked for since agrent-ios#329: `CachedResource` revalidates its
        /// entry with `If-None-Match` (`conditionalData`). URLSession has had
        /// no HTTP cache since #134, so this is only ever the app's own
        /// question being answered.
        /// But `default:` used to catch it and render "Грешка от сървъра
        /// (304)" on a screen whose data is perfectly fine, so the one path
        /// where it CAN surface produced an error for a success.
        case notModified
        /// An HTTP failure, with the envelope already taken apart.
        ///
        /// It used to be `http(Int, String)` where the String was up to 300
        /// characters of RAW JSON, interpolated whole into the sentence an
        /// operator reads:
        ///
        ///     Грешка от сървъра (404): {"error":{"code":"NOT_FOUND",
        ///     "message":"Access review not found"}}
        ///
        /// Braces, quotes, an English sentence and a Bulgarian prefix, on a
        /// screen where the only actionable thing is whether to try again.
        /// The server's own `code` was sitting inside that string, already
        /// decodable, already the thing worth having.
        /// `params` carries the refusal's own values — the product that
        /// was rejected, the fields that were missing. Optional with a
        /// default so every existing construction still compiles and only
        /// the routes that send them have to care.
        ///
        /// `retryAfterSeconds` is the server's `Retry-After`, read off the
        /// HEADER of a 429 or a 503 by `retryAfterSeconds(for:)` and nil
        /// everywhere else. CARRIED, NOT ACTED ON: blocking a request inside
        /// the networking layer for up to an hour is the caller's decision,
        /// and the rule for what a wait means lives in `RateLimitGate`.
        ///
        /// ── A fifth value, not a `.rateLimited` case ──
        ///
        /// A new case would make every `.http(let status …)` match in the
        /// app silently stop seeing 429s. `PendingOperations.isWorthRetrying`
        /// reads `status == 429` as "try later"; behind a new case it would
        /// call a rate-limited spray REFUSED. That is the guard that cannot
        /// fire, which this repo has already paid for twice — `.http(409)`
        /// matched against a client that only ever threw `.conflict`.
        ///
        /// Defaulted for the reason `params` gives, so constructions compile
        /// unchanged. Four-element PATTERNS do not, and that is wanted. A
        /// REBUILD still would: one that omits the label compiles and drops
        /// the wait. Nothing rebuilds an `.http` today (the last,
        /// `SpatialImportAPI.humanised`, went with agri-saas #1633); one that
        /// does must forward `retryAfterSeconds`.
        case http(status: Int, code: String?, message: String?,
                  params: [String: String]? = nil,
                  retryAfterSeconds: Int? = nil)

        /// The wait the server asked for, whichever case this is.
        var retryAfterSeconds: Int? {
            if case .http(_, _, _, _, let seconds) = self { return seconds }
            return nil
        }

        /// DELIBERATELY NOT the operator-facing text.
        ///
        /// `LocalizedError` is Foundation's channel and it has no idea which
        /// codes this app can name in Bulgarian. `UserMessage.text(for:)` is
        /// the one that decides what a person sees; this stays a developer
        /// description so the two cannot silently diverge, and so nothing
        /// reaches a screen by accidentally reading `localizedDescription`.
        var errorDescription: String? {
            switch self {
            case .notSignedIn:
                "Не сте влезли в профила си."
            case .noFarmOpen:
                "Няма отворено стопанство."
            case .conflict:
                "Записът е променен на сървъра, докато го редактирахте."
            case .clientTooOld:
                "Тази версия на приложението е твърде стара. Обновете я."
            case .notModified:
                "Данните не са променени."
            case .http(let status, let code, _, _, _):
                code.map { "HTTP \(status) \($0)" } ?? "HTTP \(status)"
            }
        }
    }

    /// The 409 body is NESTED: { error: { code, message, details: { … } } }.
    /// Reading `currentVersion` off the top level silently yields nil, and a
    /// keep-mine retry then sends no If-Match at all. The web client did
    /// exactly that for months (#922).
    struct ErrorEnvelope: Decodable {
        struct Err: Decodable {
            struct Details: Decodable {
                let currentVersion: Int?
                let expectedVersion: Int?
                /// A taken web address's alternatives (`FARM_HANDLE_TAKEN`,
                /// agri-saas #1865): a list of strings, which `params` can't
                /// hold. Each field is read on its own, so none of them can
                /// cost the others.
                var suggestions: [String]? = nil
                /// The tasks that stopped an all-or-nothing bulk delete
                /// (agri-saas #3081's sibling, 09d4bb4; agrent-ios #625), so
                /// the phone can untick exactly those.
                var refusedTaskIds: [String]? = nil

                private enum CodingKeys: String, CodingKey { case currentVersion, expectedVersion, suggestions, refusedTaskIds }

                init(currentVersion: Int?, expectedVersion: Int?, suggestions: [String]? = nil) {
                    self.currentVersion = currentVersion
                    self.expectedVersion = expectedVersion
                    self.suggestions = suggestions
                }

                init(from decoder: any Decoder) throws {
                    let c = try decoder.container(keyedBy: CodingKeys.self)
                    currentVersion = (try? c.decodeIfPresent(Int.self, forKey: .currentVersion)) ?? nil
                    expectedVersion = (try? c.decodeIfPresent(Int.self, forKey: .expectedVersion)) ?? nil
                    suggestions = (try? c.decodeIfPresent([String].self, forKey: .suggestions)) ?? nil
                    refusedTaskIds = (try? c.decodeIfPresent([String].self, forKey: .refusedTaskIds)) ?? nil
                }
            }

            /// Where `details.suggestions` travels in `params`, one per line.
            ///
            /// ── Why in `params` ──
            ///
            /// `APIError.http` carries `params` and nothing else of the
            /// envelope, and twenty-two places match on its five values, so
            /// a sixth is a change to all of them for one route's list. A
            /// handle is `[a-z0-9-]` once normalised, so a newline can't be
            /// part of one. An empty string is an empty list, which the
            /// server sends when it has nothing to suggest. That is still an
            /// answer, unlike a missing key.
            static let suggestionsKey = "suggestions"
            /// Where `details.refusedTaskIds` travels in `params`, one per
            /// line, for the reason `suggestionsKey` gives. A task id is a
            /// cuid, so a newline can't be part of one.
            static let refusedTaskIdsKey = "refusedTaskIds"
            let code: String?
            let message: String?
            let details: Details?

            /// The refusal's own values, for building a sentence about
            /// THIS failure rather than about its category.
            ///
            /// Each a string OR A NUMBER, read as text: the spec's
            /// `ErrorResponse.error.params` is `string | number` since
            /// agri-saas #1388, and `FARM_NAME_TOO_LONG` sends `max: 120`, a
            /// number, where `INVALID_TAB_ORDER` sends `"12"`. Read as strings
            /// only, that number failed the WHOLE envelope — the code with it
            /// — and a too-long farm name met the generic 400. Anything else
            /// costs that one value, never the code: decoding an arbitrary
            /// JSON value on the error path is how a 404 became a blank
            /// screen once already.
            let params: [String: String]?

            init(code: String?, message: String?, details: Details?,
                 params: [String: String]? = nil) {
                self.code = code
                self.message = message
                self.details = details
                self.params = params
            }

            /// TWO SHAPES under the same key, and the diagnostic that found
            /// it was the one added to chase the sign-out bug:
            ///
            ///     tenant API  {"error": {"code": "...", "message": "..."}}
            ///     auth API    {"error": "invalid_grant"}
            ///
            /// The auth routes put a bare STRING where everything else puts
            /// an object. Decoding only the object form made the refresh
            /// failure log `(401 no code)` — which read as "the server sent
            /// no code" when the server had sent one, in the other shape.
            /// A diagnostic that under-reports is worse than none, because
            /// it is believed.
            init(from decoder: Decoder) throws {
                let container = try decoder.singleValueContainer()
                if let text = try? container.decode(String.self) {
                    self.init(code: text, message: nil, details: nil)
                    return
                }
                struct Object: Decodable {
                    let code: String?
                    let message: String?
                    let details: Details?
                    let params: Params?

                    private enum CodingKeys: String, CodingKey { case code, message, details, params }

                    init(from decoder: Decoder) throws {
                        let c = try decoder.container(keyedBy: CodingKeys.self)
                        code = try c.decodeIfPresent(String.self, forKey: .code)
                        message = try c.decodeIfPresent(String.self, forKey: .message)
                        // Neither of these may cost the code: `details` or
                        // `params` this build cannot read cost themselves.
                        details = (try? c.decodeIfPresent(Details.self, forKey: .details)) ?? nil
                        params = (try? c.decodeIfPresent(Params.self, forKey: .params)) ?? nil
                    }
                }
                let object = try container.decode(Object.self)
                var params = object.params?.values
                if let suggestions = object.details?.suggestions {
                    params = (params ?? [:]).merging([Self.suggestionsKey: suggestions.joined(separator: "\n")]) { own, _ in own }
                }
                if let refused = object.details?.refusedTaskIds {
                    params = (params ?? [:]).merging([Self.refusedTaskIdsKey: refused.joined(separator: "\n")]) { own, _ in own }
                }
                self.init(code: object.code, message: object.message,
                          details: object.details, params: params)
            }

            /// `params`, each value a string or a number, as text. `120`
            /// reads as "120", `1.5` as "1.5"; a value that is neither is
            /// left out.
            struct Params: Decodable {
                let values: [String: String]

                private struct Key: CodingKey {
                    let stringValue: String
                    var intValue: Int? { nil }
                    init(stringValue: String) { self.stringValue = stringValue }
                    init?(intValue: Int) { nil }
                }

                init(from decoder: Decoder) throws {
                    let c = try decoder.container(keyedBy: Key.self)
                    var values: [String: String] = [:]
                    for key in c.allKeys {
                        if let text = try? c.decode(String.self, forKey: key) {
                            values[key.stringValue] = text
                        } else if let whole = try? c.decode(Int.self, forKey: key) {
                            values[key.stringValue] = String(whole)
                        } else if let number = try? c.decode(Double.self, forKey: key) {
                            values[key.stringValue] = String(number)
                        }
                    }
                    self.values = values
                }
            }
        }
        let error: Err?
    }

    /// Read the envelope off ANY failing status, not just 409.
    ///
    /// The 409 path has parsed this shape against real responses since the
    /// optimistic-locking work, so the structure is proven rather than
    /// guessed — it was simply never used anywhere else, and every other
    /// status fell back to printing the bytes.
    ///
    /// Returns nil rather than throwing: an error path that can itself fail
    /// is how a 404 became a blank screen once already. A server that
    /// answers a failure with an HTML page is the ordinary case, not an
    /// exceptional one.
    ///
    /// Taken AS SENT. Until 2026-10-08 two refusals were translated here: the
    /// terms gate's bare-string 403 and the farm-creation codes the server put
    /// in `message`. agri-saas #1405 (the middleware's coded 403s) and #1388
    /// (`codedBadRequest` for farm creation) are live, read in the deployed
    /// code, so both arrive coded and the translation went.
    static func envelope(from data: Data) -> ErrorEnvelope.Err? {
        (try? JSONDecoder().decode(ErrorEnvelope.self, from: data))?.error
    }

    /// What a 409 becomes. Out of `send` so the mapping is a unit test: there
    /// is no URLProtocol seam in `Tests/`, and "the versions come from
    /// `error.details`, not the body root" is exactly the rule that silently
    /// broke on the web (#922).
    ///
    /// ── A 409 is a stale edit only when it says so (#240) ──
    ///
    /// `.conflict` means one thing to every consumer — the outbox's keep-mine
    /// or take-server, the profile editor's re-read, «Записът е променен на
    /// сървъра» — and that thing is `STALE_DATA`. Every locked route raises
    /// exactly that (agri-saas `staleData`). A 409 with any OTHER code is a
    /// collision with something that exists: a taken product name
    /// (`ITEM_NAME_ALREADY_EXISTS`), an enquiry already sent
    /// (`LISTING_INTEREST_ALREADY_SENT`), a unique index (`CONFLICT`). Told as
    /// someone else's edit, the farmer re-reads and finds nothing changed. So
    /// those keep their code as an ordinary `.http`, said by `UserMessage`
    /// like any other refusal. A 409 with NO code is a server from before the
    /// codes, and was always a stale edit.
    static func conflict(from data: Data) -> APIError {
        let env = envelope(from: data)
        if let code = env?.code, code != staleCode {
            return .http(status: 409, code: code, message: env?.message, params: env?.params)
        }
        return .conflict(
            currentVersion: env?.details?.currentVersion,
            expectedVersion: env?.details?.expectedVersion
        )
    }

    /// The optimistic lock's code, and the only one `.conflict` stands for.
    static let staleCode = "STALE_DATA"

    /// The `If-Match` value for a version: the BARE integer, `5`.
    ///
    /// One spelling for every locked route. Until agri-saas#1182 the journal
    /// and field-operations routes read only this and fell through to "no
    /// precondition" on anything else, a quoted tag included, while the farm
    /// profile took a strong tag (`"5"`) and refused a weak one (`W/"5"`).
    /// Since #1255 (2026-10-02) all three share one strict parser
    /// (`src/lib/http/if-match.ts`): bare and strong both read as 5, and a
    /// weak, empty or malformed header is a 400 `IF_MATCH_*` rather than a
    /// silent fall-through. The bare integer stays the spelling here — it is
    /// what both clients' outboxes send, the house convention the parser
    /// documents, and the one form every server version reads the same way.
    static func ifMatch(_ version: Int) -> String { String(version) }

    // MARK: - Retry-After

    /// The longest wait this client will honour, in seconds.
    ///
    /// An hour: the longest window or lockout among the server's presets
    /// that this app can reach — `FarmRiskAPI.createLead` draws on an hourly
    /// budget. A server asking for more than that is misconfigured, and
    /// honouring it would park a farmer's field records for a day. At worst
    /// the app asks again after an hour, is told to wait again, and does.
    static let retryAfterCeiling = 3600

    /// `Retry-After` off a 429 or a 503, in whole seconds — nil for any other
    /// status, for a missing header, and for one this cannot read.
    ///
    /// ── The HEADER, never the body ──
    ///
    /// The middleware's 429 also puts `retryAfterSeconds` in the envelope, and
    /// it is a NUMBER. A typed field on `ErrorEnvelope`'s object that ever
    /// arrived mistyped would fail the whole decode and lose `code` and
    /// `message` with it — the error path failing, which is how a 404 became
    /// a blank screen once already. The header is the contract (RFC 9110,
    /// and the spec's own 429 description); the body is an echo of it.
    ///
    /// ── Only 429 and 503 ──
    ///
    /// The statuses the header means something on, and the same pair the
    /// web's `parseRetryAfterSeconds` reads. A 503's wait is carried
    /// truthfully and then ignored by the outbox — see `RateLimitGate`.
    ///
    /// `value(forHTTPHeaderField:)` is case-insensitive, so the lowercase
    /// `retry-after` an HTTP/2 response carries is found too. Tested rather
    /// than assumed.
    /// A 429's wait from its BODY, for the one limiter that sends no header:
    /// a farm's code check (`…/security/mfa/challenge/verify`) answers
    /// `{ success: false, error, retryAfterMs }`. Rounded up to whole seconds
    /// as the server's own message does; the header wins where both exist.
    static func bodyRetryAfter(status: Int, data: Data) -> Int? {
        struct Wait: Decodable { let retryAfterMs: Double? }
        guard status == 429,
              let ms = (try? JSONDecoder().decode(Wait.self, from: data))?.retryAfterMs,
              ms.isFinite, ms > 0, ms < 1e12 else { return nil }
        return Int((ms / 1000).rounded(.up))
    }

    static func retryAfterSeconds(for response: HTTPURLResponse, now: Date = Date()) -> Int? {
        guard response.statusCode == 429 || response.statusCode == 503 else { return nil }
        return retryAfterSeconds(
            header: response.value(forHTTPHeaderField: "Retry-After"),
            responseDate: response.value(forHTTPHeaderField: "Date"),
            now: now
        )
    }

    /// The parse itself, PURE — every input passed in, so a test can hold the
    /// server's clock and the device's apart.
    ///
    /// Two forms, per RFC 9110:
    ///
    ///     Retry-After: 12                              delay-seconds
    ///     Retry-After: Tue, 29 Sep 2026 10:01:30 GMT   IMF-fixdate
    ///
    /// This server only ever sends the first, and at least 1 — except the
    /// auth limiter, which does not clamp and can send "0". "0" is carried as
    /// 0; flooring it is policy, and policy is `RateLimitGate`'s.
    ///
    /// DELAY-SECONDS IS DIGITS AND NOTHING ELSE. "-1", "1.5" and "12abc" are
    /// not delay-seconds and read as nil, which is stricter than the web's
    /// `parseInt` (that takes "12abc" as 12). A value too long for `Int` makes
    /// `Int(_:)` answer nil rather than trap, and anything that long is
    /// certainly past the ceiling, so it reads as the ceiling.
    ///
    /// AN HTTP-DATE IS MEASURED AGAINST THE RESPONSE'S OWN `Date`, not the
    /// phone's clock. The two moments come from one clock, so the difference
    /// is the wait the server meant whatever the device thinks the time is —
    /// with the phone ten minutes fast, the device clock would have read a
    /// 90-second wait as none at all. The device clock is the fallback for a
    /// response with no `Date`. The obsolete RFC 850 and asctime forms read
    /// as nil, and a caller then waits its own default.
    static func retryAfterSeconds(header: String?, responseDate: String?, now: Date) -> Int? {
        guard let text = header?.trimmingCharacters(in: .whitespaces), !text.isEmpty
        else { return nil }

        let digits = UInt8(ascii: "0")...UInt8(ascii: "9")
        if text.utf8.allSatisfy({ digits.contains($0) }) {
            guard let seconds = Int(text) else { return retryAfterCeiling }
            return min(seconds, retryAfterCeiling)
        }

        guard let moment = imfFixdate(text) else { return nil }
        let base = responseDate.flatMap { imfFixdate($0) } ?? now
        let delta = moment.timeIntervalSince(base).rounded(.up)
        // Clamped as a Double, BEFORE the conversion: `Int(_:)` traps on a
        // value out of range, and a date is exactly where one comes from.
        guard delta.isFinite else { return nil }
        return Int(min(max(delta, 0), Double(retryAfterCeiling)))
    }

    /// `Tue, 29 Sep 2026 10:01:30 GMT` and only that.
    ///
    /// A formatter per call, not a shared one: this path runs roughly never,
    /// and a `DateFormatter` is a mutable object that would be shared between
    /// this actor and every test that calls the parser. `en_US_POSIX` so the
    /// day and month names are read as the protocol spells them whatever the
    /// device's language, and a Gregorian calendar so a phone set to another
    /// one does not read 2026 as a different year.
    private static func imfFixdate(_ text: String) -> Date? {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = TimeZone(identifier: "GMT")
        formatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss 'GMT'"
        return formatter.date(from: text.trimmingCharacters(in: .whitespaces))
    }

    func get<T: Decodable>(_ path: String, as _: T.Type) async throws -> T {
        let data = try await send(path: path, method: "GET", body: nil, idempotencyKey: nil)
        return try decoder.decode(T.self, from: data)
    }

    /// The raw bytes of a GET, for callers that cache the payload before
    /// deciding how to read it. `ResponseCache` stores `Data` rather than
    /// decoded models on purpose — see its header.
    func data(for path: String) async throws -> Data {
        try await send(path: path, method: "GET", body: nil, idempotencyKey: nil)
    }

    /// A GET the response cache can revalidate (agrent-ios#329). It sends
    /// `If-None-Match` with the ETag the cached entry came with, and returns
    /// the response's own ETag to keep with the new body. An unchanged list
    /// is then a 304 (`APIError.notModified`) instead of the whole body again,
    /// which for a crop's parcels is up to 5000 geometries.
    func conditionalData(for path: String, ifNoneMatch: String?) async throws -> (data: Data, etag: String?) {
        let (data, http) = try await sendWithResponse(
            path: path, method: "GET", body: nil, idempotencyKey: nil,
            ifNoneMatch: ifNoneMatch, session: session)
        return (data, http.value(forHTTPHeaderField: "ETag"))
    }

    /// Decode with THIS client's decoder — the one that accepts ISO 8601 both
    /// with and without fractional seconds. A caller reaching for a fresh
    /// `JSONDecoder()` reintroduces the bug documented above it.
    ///
    /// On the actor, so a large payload — a farm's parcel geometry — is
    /// decoded off the main actor; and therefore `Sendable`, because the
    /// value crosses back to the caller (Swift 6, #195).
    func decode<T: Decodable & Sendable>(_ data: Data, as _: T.Type) throws -> T {
        try decoder.decode(T.self, from: data)
    }

    /// EDITS (when they land) MUST send `If-Match: <version>` — digits only.
    /// The version increment sits INSIDE the If-Match guard on the server, so
    /// an unguarded PATCH changes content WITHOUT moving version, and every
    /// later optimistic lock is then wrong. Treat If-Match as mandatory, not
    /// as an optimisation.
    func patch<B: Encodable, T: Decodable>(
        _ path: String, body: B, ifMatch version: Int, as _: T.Type,
        idempotencyKey: String
    ) async throws -> T {
        let payload = try encoder.encode(body)
        let data = try await send(
            path: path, method: "PATCH", body: payload,
            idempotencyKey: idempotencyKey, ifMatch: Self.ifMatch(version)
        )
        return try decoder.decode(T.self, from: data)
    }

    /// A POST whose RAW response the caller decodes itself.
    ///
    /// For routes whose response shape is not yet known. `POST
    /// /tasks/:id/status` returns the whole task row with no relations,
    /// which is a third shape on that model — not the list's projection and
    /// not the detail's expansion. Handing back bytes lets a caller probe
    /// before it models, which is the order that has been right every time
    /// today and wrong every time it was reversed.
    /// `idempotencyKey` is OPTIONAL, and nil is a statement rather than an
    /// omission.
    ///
    /// It used to say "the grain routes ignore the header entirely", which is
    /// wrong: `POST /grain/costs` and `POST /grain/yield-records` honour it,
    /// `POST /grain/contracts` does not (traced in agri-saas source
    /// 2026-09-25 — see `CostsAPI.create` for the chain). The rule is
    /// per-ROUTE, not per-area, and a comment that generalises to an area is
    /// how this one came to be wrong twice.
    ///
    /// nil still means something, and it is no longer "the server would
    /// ignore it": it means THIS CALLER HAS NO KEY WORTH SENDING. Two
    /// different reasons, and both are live:
    ///
    ///   - the route reads no header — parcel crop-seasons, weed
    ///     observations, the exchange listing create, admin, and every
    ///     messaging write but the send (open a thread, read, close, block;
    ///     each is idempotent in its domain instead); or
    ///   - it reads one but nothing here would ever send the same value
    ///     twice, so a key would read as protection that is not there.
    ///
    /// The grain cost create left this second group on 2026-09-25 and now
    /// passes a key derived from the draft's content — see
    /// `CostIdempotencyKey` and `CostsAPI.create`. So nil no longer means
    /// "nothing here reuses a key"; one write does.
    func postReturningData<B: Encodable>(
        _ path: String, body: B, idempotencyKey: String?
    ) async throws -> Data {
        let payload = try encoder.encode(body)
        return try await send(
            path: path, method: "POST", body: payload, idempotencyKey: idempotencyKey
        )
    }

    /// A PATCH whose raw response the caller decodes itself, and with no
    /// `If-Match`. The parcel route takes no version — unlike the
    /// journal's PATCH, where the version increment sits INSIDE the
    /// If-Match guard and an unguarded write breaks every later lock.
    /// Asymmetry noted rather than assumed away.
    /// A PUT whose answer the caller reads, or ignores: «Известия»'s mark
    /// read (#471) sends an empty body and needs only the status.
    func putReturningData<B: Encodable>(_ path: String, body: B) async throws -> Data {
        let payload = try encoder.encode(body)
        return try await send(path: path, method: "PUT", body: payload, idempotencyKey: nil)
    }

    func patchReturningData<B: Encodable>(_ path: String, body: B) async throws -> Data {
        let payload = try encoder.encode(body)
        return try await send(
            path: path, method: "PATCH", body: payload, idempotencyKey: nil
        )
    }

    func post<B: Encodable, T: Decodable>(
        _ path: String, body: B, as _: T.Type, idempotencyKey: String = UUID().uuidString
    ) async throws -> T {
        let payload = try encoder.encode(body)
        let data = try await send(
            path: path, method: "POST", body: payload, idempotencyKey: idempotencyKey
        )
        return try decoder.decode(T.self, from: data)
    }

    /// PUT, with NO idempotency key.
    ///
    /// The key is for creates, where a retry must not make a second row.
    /// A PUT that replaces a whole value is idempotent by construction —
    /// sending it twice leaves the same state — so a key would be
    /// ceremony. Same reasoning `setTaskStatus` records for comparing
    /// state rather than replaying a request.
    ///
    /// `ifMatch` is OPTIONAL here, unlike `patch`, because the one locked PUT
    /// (`/admin/farm-profile`, agri-saas#1184) documents an absent header as
    /// a supported unguarded write — and the caller only has a version to send
    /// when the server reported one. nil sends no header at all.
    func put<B: Encodable, T: Decodable>(
        _ path: String, body: B, ifMatch version: Int? = nil, as _: T.Type
    ) async throws -> T {
        let payload = try encoder.encode(body)
        let data = try await send(
            path: path, method: "PUT", body: payload, idempotencyKey: nil,
            ifMatch: version.map(Self.ifMatch)
        )
        // A 204 carries no body. `EmptyResponse` decodes nothing, but
        // JSONDecoder still refuses zero bytes, so an empty body becomes
        // an empty object first.
        return try decoder.decode(T.self, from: data.isEmpty ? Data("{}".utf8) : data)
    }

    /// Encode with THIS client's encoder.
    ///
    /// The outbox needs bytes identical to what a live send would have
    /// produced — same date strategy, same decimal handling. A caller
    /// reaching for a fresh `JSONEncoder()` would queue a payload the
    /// server might read differently from the one it would have received,
    /// which is the same class of bug as `decode` documents one line up.
    func encodeBody<B: Encodable>(_ body: B) throws -> Data {
        try encoder.encode(body)
    }

    /// POST a JSON body whose answer is a DOCUMENT, not JSON — the БАБХ
    /// ДНЕВНИК as PDF bytes (#246). Returned as received, with the file name
    /// the server gave in `Content-Disposition`, if it gave one; on the
    /// document session, which waits for the server to build it.
    func postForDocument<B: Encodable>(_ path: String, body: B) async throws -> (data: Data, fileName: String?) {
        let (data, http) = try await sendWithResponse(
            path: path, method: "POST", body: try encoder.encode(body),
            idempotencyKey: nil, session: documentSession)
        return (data, Self.fileName(contentDisposition: http.value(forHTTPHeaderField: "Content-Disposition")))
    }

    /// POST whose ANSWER IS WORK the server does before replying — on the
    /// document session's 90 seconds rather than the ordinary fifteen.
    ///
    /// For a request the server spends its time THINKING about, not one that
    /// is merely slow on the wire: МЗХ key points read the whole document
    /// and ask a model (agri-saas #3471). Measured on production 2026-12-09
    /// at 16.9 s, so the ordinary session gave up a second and a half before
    /// the answer — «Сървърът не отговори навреме.» over a summary that was
    /// in fact made and stored. Keep this list short: every caller here is a
    /// spinner a farmer may wait a minute and a half for.
    func postAllowedToThink<B: Encodable, T: Decodable>(
        _ path: String, body: B, as _: T.Type
    ) async throws -> T {
        let (data, _) = try await sendWithResponse(
            path: path, method: "POST", body: try encoder.encode(body),
            idempotencyKey: nil, session: documentSession)
        return try decoder.decode(T.self, from: data)
    }

    /// GET a DOCUMENT — the ДНЕВНИК for one treatment (#293), whose only
    /// input is the handle in its path. As `postForDocument` answers, on the
    /// same session.
    func getForDocument(_ path: String) async throws -> (data: Data, fileName: String?) {
        let (data, http) = try await sendWithResponse(
            path: path, method: "GET", body: nil, idempotencyKey: nil, session: documentSession)
        return (data, Self.fileName(contentDisposition: http.value(forHTTPHeaderField: "Content-Disposition")))
    }

    /// The file name out of a `Content-Disposition` header: RFC 6266's
    /// `filename*=UTF-8''…` first (a Cyrillic name can only travel that way),
    /// then a plain `filename=`, quoted or not. Only the last path component
    /// survives — a name is a name, never a place to write to.
    static func fileName(contentDisposition header: String?) -> String? {
        guard let header else { return nil }
        let parameters = header.split(separator: ";").map { $0.trimmingCharacters(in: .whitespaces) }
        func value(_ key: String) -> String? {
            parameters.first { $0.lowercased().hasPrefix(key + "=") }
                .map { String($0.dropFirst(key.count + 1)) }
        }
        var name: String?
        if let extended = value("filename*"), let quote = extended.range(of: "''") {
            name = extended[quote.upperBound...].removingPercentEncoding
        }
        if name == nil, let plain = value("filename") {
            name = plain.trimmingCharacters(in: CharacterSet(charactersIn: "\""))
        }
        guard let last = name.map({ ($0 as NSString).lastPathComponent }),
              !last.isEmpty, last != ".", last != ".." else { return nil }
        return last
    }

    /// POST a body that is ALREADY ENCODED.
    ///
    /// For the outbox. A queued operation stores the bytes it was recorded
    /// as, not a model to re-encode — so an app update that renames a
    /// field or changes a default cannot alter what the farmer actually
    /// wrote down before sending it. The recorded intent goes out as
    /// recorded.
    func postRaw(_ path: String, body: Data, idempotencyKey: String) async throws -> Data {
        try await send(path: path, method: "POST", body: body,
                       idempotencyKey: idempotencyKey)
    }

    /// A recording as the body itself (#912): the route reads the bytes, not a
    /// form. No idempotency key: it writes nothing.
    func postSound(_ path: String, body: Data) async throws -> Data {
        try await send(path: path, method: "POST", body: body, idempotencyKey: nil, contentType: "audio/mp4")
    }

    /// PATCH a body that is ALREADY ENCODED, under the optimistic lock.
    ///
    /// The parcel-line mark (agrent-ios#138), live and replayed: the outbox
    /// stores the bytes the operator's tap produced and the version the line
    /// had when they saw it, and both attempts go out through here so the
    /// two cannot drift apart.
    ///
    /// `version` is NOT optional, unlike `put`'s. The route treats an absent
    /// `If-Match` as "no precondition", so a mark without one is a silent
    /// last-write-wins — the overwrite #138 exists to stop. Making the
    /// unguarded call unspellable is cheaper than remembering not to make it.
    ///
    /// No `Idempotency-Key`: the route reads none, and a replay is already
    /// safe by the lock (`FieldOperationAPI`).
    func patchRaw(_ path: String, body: Data, ifMatch version: Int) async throws -> Data {
        try await send(path: path, method: "PATCH", body: body, idempotencyKey: nil,
                       ifMatch: Self.ifMatch(version))
    }

    /// A DELETE, with its response bytes handed back.
    ///
    /// ── The 404 is NOT swallowed here ──
    ///
    /// A delete whose row is already gone has achieved what the caller
    /// wanted, and several routes want that treated as success. It is still
    /// not this verb's decision: the server's 404 means "not found, OR not
    /// visible to this tenant", and those are the same status with different
    /// meanings. A route where the id came out of a list this client just
    /// fetched can read it as already-deleted; a route where the id was
    /// constructed cannot.
    ///
    /// So the status arrives as `APIError.http(status: 404, …)` like any
    /// other, and the API layer that knows where its ids came from decides —
    /// see `ParcelHistoryAPI.deleteCropSeason`.
    ///
    /// No `Idempotency-Key`: nothing documents the header on a DELETE, and
    /// sending one that is ignored reads as protection that is not there.
    func deleteReturningData(_ path: String) async throws -> Data {
        try await send(path: path, method: "DELETE", body: nil, idempotencyKey: nil)
    }

    /// A DELETE that names what it removes in a BODY — the push route's,
    /// whose row is addressed by the device token rather than by a path id
    /// (agri-saas #1789). The token in a path would also reach every log line.
    func deleteReturningData<B: Encodable>(_ path: String, body: B) async throws -> Data {
        let payload = try encoder.encode(body)
        return try await send(path: path, method: "DELETE", body: payload, idempotencyKey: nil)
    }

    /// A `multipart/form-data` POST — the only one in this app.
    ///
    /// ── Why bytes and not a file URL ──
    ///
    /// The caller has already read the file: it has to, because the byte cap
    /// is per-format and is checked BEFORE anything is sent (see
    /// `SpatialImportFormat`). Taking `Data` keeps document-picker scope,
    /// security-scoped URLs and `NSFileCoordinator` out of the networking
    /// layer, where none of them belong.
    ///
    /// ── The boundary ──
    ///
    /// A UUID, so it cannot occur in the payload by accident. A shapefile zip
    /// is arbitrary binary and a boundary collision would truncate the body at
    /// whatever byte happened to match — silently, with a 400 that says
    /// nothing useful. 122 bits of randomness is the cheap way not to think
    /// about it again.
    ///
    /// No `Idempotency-Key` by default: the import routes document none, and the upload
    /// stages bytes and queues a job rather than writing a row, so a replay
    /// makes a second job rather than a duplicate record.
    func postMultipart(
        _ path: String,
        file: Data,
        fileName: String,
        mimeType: String,
        fields: [String: String] = [:],
        repeated: [(name: String, value: String)] = [],
        fileField: String = "file",
        idempotencyKey: String? = nil
    ) async throws -> Data {
        let boundary = "Boundary-\(UUID().uuidString)"
        let body = Self.multipartBody(
            boundary: boundary, file: file, fileName: fileName,
            mimeType: mimeType, fields: fields, repeated: repeated, fileField: fileField)

        // A key only where the route dedupes on it: «Документи»'s upload
        // (agri-saas #2495) does, so a retry of the same bytes after a lost
        // answer makes one document, not two. The imports above don't.
        return try await send(
            path: path, method: "POST", body: body, idempotencyKey: idempotencyKey,
            contentType: "multipart/form-data; boundary=\(boundary)"
        )
    }

    /// Fields only, no file: a route that takes an id in place of bytes
    /// (#482's `documentId`).
    func postMultipart(_ path: String, fields: [String: String]) async throws -> Data {
        let boundary = "Boundary-\(UUID().uuidString)"
        return try await send(
            path: path, method: "POST", body: Self.multipartFieldsBody(boundary: boundary, fields: fields),
            idempotencyKey: nil, contentType: "multipart/form-data; boundary=\(boundary)"
        )
    }

    static func multipartFieldsBody(boundary: String, fields: [String: String]) -> Data {
        var body = Data()
        func append(_ text: String) { body.append(Data(text.utf8)) }
        for (name, value) in fields.sorted(by: { $0.key < $1.key }) {
            append("--\(boundary)\r\n")
            append("Content-Disposition: form-data; name=\"\(name)\"\r\n\r\n")
            append("\(value)\r\n")
        }
        append("--\(boundary)--\r\n")
        return body
    }

    /// The body bytes, PURE so the framing can be tested.
    ///
    /// Multipart fails silently when it fails: a missing CRLF or a mis-spelled
    /// disposition gives a 400 that names nothing, and there is no seam in
    /// this suite to observe an outgoing request. Building the bytes in a
    /// function that takes its boundary as an argument makes the one part that
    /// can be wrong checkable without a network.
    ///
    /// TEXT FIELDS FIRST, and sorted. First because the server validates the
    /// extension and the declared size before buffering, so a streaming parser
    /// reaches the cheap fields without waiting for the file. Sorted because
    /// dictionary order is not stable across runs, and a body that differs
    /// between two identical calls is untestable and unreviewable.
    static func multipartBody(
        boundary: String,
        file: Data,
        fileName: String,
        mimeType: String,
        fields: [String: String],
        repeated: [(name: String, value: String)] = [],
        fileField: String = "file"
    ) -> Data {
        var body = Data()
        func append(_ text: String) { body.append(Data(text.utf8)) }

        // `repeated` after them, in its own order: a field sent once for each
        // value, which a dictionary cannot hold (a channel post's mentions).
        for (name, value) in fields.sorted(by: { $0.key < $1.key }).map({ ($0.key, $0.value) })
            + repeated.map({ ($0.name, $0.value) }) {
            append("--\(boundary)\r\n")
            append("Content-Disposition: form-data; name=\"\(name)\"\r\n\r\n")
            append("\(value)\r\n")
        }

        append("--\(boundary)\r\n")
        // `file` everywhere but a channel post's media, where the FIELD NAME
        // says which kind it is — `photo` or `voice` (agri-saas #3045).
        append("Content-Disposition: form-data; name=\"\(fileField)\"; filename=\"\(fileName)\"\r\n")
        append("Content-Type: \(mimeType)\r\n\r\n")
        body.append(file)
        append("\r\n--\(boundary)--\r\n")
        return body
    }

    // MARK: - internals

    /// `contentType` OVERRIDES the `application/json` default.
    ///
    /// Every other body in this app is JSON, so `perform` has always set that
    /// header whenever a body existed. A multipart body must declare its
    /// boundary in the header or the server cannot split the parts at all —
    /// so the one route that is not JSON has to be able to say so.
    private func send(
        path: String, method: String, body: Data?, idempotencyKey: String?,
        ifMatch: String? = nil, contentType: String? = nil
    ) async throws -> Data {
        try await sendWithResponse(
            path: path, method: method, body: body, idempotencyKey: idempotencyKey,
            ifMatch: ifMatch, contentType: contentType, session: session
        ).data
    }

    /// `send`, keeping the response — a document's name is in its headers.
    ///
    /// A GET that meets a server restarting is asked ONCE more, after
    /// `getRetryDelay` (#858). Every agri-saas merge restarts the app
    /// container, and a screen loaded in those seconds showed «Неуспешно
    /// зареждане» while the same request a second later answered at once
    /// (owner screenshot, 2026-12-21 21:37). Only a GET: a write is not
    /// repeated here — the outbox owns retrying those, under its idempotency
    /// key. Once, so a server that is really down is still said to be.
    private func sendWithResponse(
        path: String, method: String, body: Data?, idempotencyKey: String?,
        ifMatch: String? = nil, ifNoneMatch: String? = nil, contentType: String? = nil,
        session: URLSession
    ) async throws -> (data: Data, http: HTTPURLResponse) {
        let asking = try? currentTokens().sessionID
        do {
            return try await sendWithResponseOnce(
                path: path, method: method, body: body, idempotencyKey: idempotencyKey,
                ifMatch: ifMatch, ifNoneMatch: ifNoneMatch, contentType: contentType, session: session)
        } catch where Self.retriesOnce(method: method, after: error) {
            try await Task.sleep(for: Self.getRetryDelay)
            // Asked again only by the session that asked: somebody else may
            // have signed in during the wait.
            guard try currentTokens().sessionID == asking else { throw APIError.notSignedIn }
            return try await sendWithResponseOnce(
                path: path, method: method, body: body, idempotencyKey: idempotencyKey,
                ifMatch: ifMatch, ifNoneMatch: ifNoneMatch, contentType: contentType, session: session)
        }
    }

    static let getRetryDelay: Duration = .seconds(2)

    /// What a restart looks like from the phone: the gateway's 502/503/504
    /// while the app container is replaced, or a connection dropped or
    /// refused mid-swap. Not a 500 (the app answered, and was wrong), not a
    /// timeout (the wait has already been long), not «no network» (asking
    /// again in two seconds changes nothing).
    nonisolated static func retriesOnce(method: String, after error: any Error) -> Bool {
        guard method == "GET" else { return false }
        if case APIError.http(let status, _, _, _, _) = error { return [502, 503, 504].contains(status) }
        if let url = error as? URLError {
            return [.networkConnectionLost, .cannotConnectToHost, .badServerResponse].contains(url.code)
        }
        return false
    }

    private func sendWithResponseOnce(
        path: String, method: String, body: Data?, idempotencyKey: String?,
        ifMatch: String? = nil, ifNoneMatch: String? = nil, contentType: String? = nil,
        session: URLSession
    ) async throws -> (data: Data, http: HTTPURLResponse) {
        // Before the tokens: a refresh is a request too, and nothing goes
        // out for a farm path with no farm in it (`FarmPath`, #192).
        guard !FarmPath.isUnscoped(path) else { throw APIError.noFarmOpen }
        var tokens = try await usableTokens()
        let cancelsBefore = deletionCancels

        var (data, http) = try await perform(
            path, method, body, idempotencyKey, ifMatch, tokens, contentType,
            ifNoneMatch: ifNoneMatch, session: session)
        if http.statusCode == 401 {
            tokens = try await refresh(tokens)
            (data, http) = try await perform(
                path, method, body, idempotencyKey, ifMatch, tokens, contentType,
                ifNoneMatch: ifNoneMatch, session: session)
        } else if let farm = FarmPath.slug(in: path),
                  Self.tokenMayPredateFarm(status: http.statusCode, code: Self.envelope(from: data)?.code),
                  let renewed = try await pair(knowing: farm, after: tokens) {
            // Once, and a write too: the edge refused it before any route ran,
            // so nothing was written, and it goes again under the same key.
            tokens = renewed
            (data, http) = try await perform(
                path, method, body, idempotencyKey, ifMatch, tokens, contentType,
                ifNoneMatch: ifNoneMatch, session: session)
        }

        switch http.statusCode {
        case 200..<300:
            // `/me` answered: whatever suspended this session has been lifted
            // (agrent-ios#283). `/me` alone, because it is the read the
            // server refuses a suspended account first and on purpose.
            if path == MeAPI.path { liftSuspension(for: tokens) }
            // The deletion cancelled: a suspended pair loses its date here,
            // with the request's own final pair — a refresh this cancel made
            // on the way has already rotated the one its caller saw.
            if method == "DELETE", path == AccountDeletionAPI.path { deletionCancelled(for: tokens) }
            return (data, http)
        case 409:
            throw Self.conflict(from: data)
        case 304:
            throw APIError.notModified
        case 426:
            throw APIError.clientTooOld
        default:
            let env = Self.envelope(from: data)
            // THE TERMS GATE, from ANY route (agrent-ios#193): the session's
            // account has not accepted the terms. Since agri-saas #1404 the
            // server carries that in the bearer, for every provider — a Google
            // or Microsoft account included, mid-session after a refresh — and
            // only `/api/auth/` gets past it. So it is not one screen's error:
            // the session is marked and `AuthClient` shows the terms screen.
            if http.statusCode == 403, env?.code == "TERMS_ACCEPTANCE_REQUIRED" {
                markTermsPending(for: tokens)
            }
            // THE AGE HOLD, the same way (agri-saas OD33): an account that
            // has not declared it is 18 or older is refused everywhere but
            // `/api/auth/` while the server's flag asks it to, so
            // `AuthClient` shows the age screen.
            if http.statusCode == 403, env?.code == "AGE_CONFIRMATION_REQUIRED" {
                markAgePending(for: tokens)
            }
            // THE ACCESS HOLD, the same way (agri-saas #3463): a new account
            // nobody has let in is refused everywhere but `/api/auth/` until
            // it spends a key, so `AuthClient` shows the key screen.
            if http.statusCode == 403, env?.code == "ACCESS_KEY_REQUIRED" {
                markAccessPending(for: tokens)
            }
            // THE SUSPENSION, the same way (agrent-ios#283): every route of a
            // suspended account answers it, `/me` first, and signing in again
            // only meets it again. So it is the session's state, not a
            // screen's error — marked, and `AuthClient` shows the suspended
            // screen in place of the farm.
            if http.statusCode == 403, env?.code == "ACCOUNT_SUSPENDED" {
                markSuspended(for: tokens,
                              saysDeletion: path == MeAPI.path && cancelsBefore == deletionCancels,
                              erasesAt: env?.params?["erasesAt"].flatMap(BgDate.parseInstant))
            }
            // AI CONSENT (#852, agri-saas #3728): the person has not agreed
            // to send AI requests to the provider. Not the session's state —
            // the rest of the app works — so nothing is marked; `AIConsent`
            // learns of it and the next AI feature asks.
            Self.noteAIConsent(status: http.statusCode, code: env?.code, params: env?.params)
            // A FARM owes its second factor (#689, agri-saas #3221): the
            // session is held per farm, so this is one farm's state, not the
            // session's. `FarmSecondFactor` asks for that farm's code when it
            // is the open one. Never from the verify route itself, whose own
            // refusals are the prompt's to show.
            if http.statusCode == 403, env?.code == "MFA_REQUIRED",
               let farm = FarmPath.slug(in: path), path != FarmSecondFactorAPI.verifyPath(in: farm) {
                NotificationCenter.default.post(
                    name: Self.farmSecondFactorNotification, object: nil, userInfo: ["farm": farm])
            }
            // `http` is the FINAL response — after the 401 → refresh → retry
            // above — so the wait read here belongs to the answer being
            // reported, not to the request it replaced.
            throw APIError.http(
                status: http.statusCode, code: env?.code, message: env?.message,
                params: env?.params,
                retryAfterSeconds: Self.retryAfterSeconds(for: http)
                    ?? Self.bodyRetryAfter(status: http.statusCode, data: data)
            )
        }
    }

    // `readableBody` used to live here. It bounded an error body to 300
    // characters of raw JSON and handed it to the view, which was the right
    // fix for the bug it was written for — a 404 returned Next.js's
    // 102,151-byte HTML error page, the layout blew up, and the "Опитай пак"
    // button was pushed off screen, making the failure illegible AND
    // inescapable.
    //
    // Bounding the blast radius was never the same as reading the message.
    // `envelope(from:)` takes the response apart instead, so a non-JSON body
    // yields nil rather than a truncated fragment of HTML, and the HTML page
    // cannot reach a screen at all — which is a stronger guarantee than a
    // length cap.

    /// Build a request URL from a path that MAY carry a query string.
    ///
    /// NOT `URL.appending(path:)`. That percent-encodes its whole argument, so
    /// `?` becomes `%3F` and "/api/t/agrent/journal?limit=50" turns into a PATH
    /// segment literally named `journal?limit=50`. No route matches it, the
    /// server answers with its 404 HTML page, and `limit` never arrives.
    ///
    /// Measured 2026-09-21: this 404'd every journal load while sign-in worked
    /// perfectly — `AuthClient` builds its URL with `URLComponents` and this did
    /// not. Same codebase, two idioms, one of them wrong.
    ///
    /// The trap that hides it: `url.path` prints the DECODED form and looks
    /// exactly right in a debugger. Only `absoluteString` or `.query` shows the
    /// damage, and `.query` is nil.
    ///
    /// BOTH halves are taken VERBATIM, so a caller interpolating a value into
    /// either owns percent-encoding it — through `URLEscape`, once.
    ///
    /// The path used to go through `comps.path`, the ENCODING setter, while
    /// the query went through the verbatim one. A builder that escaped its id
    /// (as it must, or a `/` in the id is a new segment and a `?` is the split
    /// below) was therefore escaped twice: `par_holes` reached the server as
    /// `par%255Fholes` (agrent-ios#122). `url.path` decodes it back to the
    /// builder's own string, which is why neither the debugger nor the
    /// fixture seam ever showed it. `PathEncodingTests` reads the wire form.
    ///
    /// Validated first because the verbatim setters TRAP on a malformed
    /// string rather than returning nil — see `URLEscape.isPercentEncoded`.
    /// Before this, a raw space in a query was a crash; now it is `badURL`.
    static func url(for pathAndQuery: String) throws -> URL {
        guard var comps = URLComponents(url: Config.baseURL, resolvingAgainstBaseURL: false)
        else { throw URLError(.badURL) }
        let parts = pathAndQuery.split(separator: "?", maxSplits: 1, omittingEmptySubsequences: false)
        let path = String(parts[0])
        let query = parts.count > 1 && !parts[1].isEmpty ? String(parts[1]) : nil
        guard URLEscape.isPercentEncoded(path, allowed: .urlPathAllowed),
              query.map({ URLEscape.isPercentEncoded($0, allowed: .urlQueryAllowed) }) ?? true
        else { throw URLError(.badURL) }
        // A farm path with no farm in it goes nowhere — see `FarmPath`.
        guard !FarmPath.isUnscoped(path) else { throw APIError.noFarmOpen }
        comps.percentEncodedPath = path
        comps.percentEncodedQuery = query
        guard let url = comps.url else { throw URLError(.badURL) }
        return url
    }

    /// A server-sent event stream (`text/event-stream`): each `data:` line's
    /// payload, as the server wrote it, for as long as the connection is open.
    /// The assistant's turn (#483, agri-saas #2578) is the first consumer.
    ///
    /// ── The status before a byte of the body ──
    ///
    /// A refusal before the stream opens — a 401 after the one refresh, 403,
    /// 426, 429 — is the same `APIError` any other request throws, read from
    /// the body in full. Only a 2xx is streamed.
    ///
    /// ── Only `data:` ──
    ///
    /// A comment line (`:` — the heartbeat), `event:` and `id:` are skipped:
    /// the payload's own `type` names the event, so an event this build does
    /// not know arrives as data and is ignored by its decoder rather than by
    /// a subscription it never made.
    ///
    /// `headers` are the call's own, over the ones every request carries.
    func eventStream<B: Encodable>(
        _ path: String, body: B, headers: [String: String] = [:]
    ) async throws -> AsyncThrowingStream<Data, Error> {
        guard !FarmPath.isUnscoped(path) else { throw APIError.noFarmOpen }
        return try await eventStream(path, payload: try encoder.encode(body), headers: headers)
    }

    /// A GET stream — the person's live updates (`/api/me/stream`, #605).
    func eventStream(_ path: String) async throws -> AsyncThrowingStream<Data, Error> {
        try await eventStream(path, payload: nil, headers: [:])
    }

    private func eventStream(
        _ path: String, payload: Data?, headers: [String: String]
    ) async throws -> AsyncThrowingStream<Data, Error> {
        var tokens = try await usableTokens()
        var (bytes, http) = try await openEventStream(path, payload, headers, tokens)
        if http.statusCode == 401 {
            tokens = try await refresh(tokens)
            (bytes, http) = try await openEventStream(path, payload, headers, tokens)
        }
        // 204: the route is switched off for this person (agri-saas #2578
        // answers it rather than a 403, so nothing reconnects). A status,
        // not a stream with nothing in it.
        if http.statusCode == 204 { throw APIError.http(status: 204, code: nil, message: nil) }
        guard (200..<300).contains(http.statusCode) else {
            var data = Data()
            for try await byte in bytes { data.append(byte) }
            if http.statusCode == 426 { throw APIError.clientTooOld }
            let env = Self.envelope(from: data)
            // The assistant's stream is an AI route too (#852).
            Self.noteAIConsent(status: http.statusCode, code: env?.code, params: env?.params)
            throw APIError.http(
                status: http.statusCode, code: env?.code, message: env?.message,
                params: env?.params, retryAfterSeconds: Self.retryAfterSeconds(for: http)
            )
        }
        let body = bytes
        return AsyncThrowingStream { continuation in
            let reading = Task {
                do {
                    for try await line in body.lines {
                        if let event = Self.eventPayload(line) { continuation.yield(event) }
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in reading.cancel() }
        }
    }

    /// The payload of one `data:` line, or nil for anything else.
    nonisolated static func eventPayload(_ line: String) -> Data? {
        guard line.hasPrefix("data:") else { return nil }
        let value = line.dropFirst(5).drop(while: { $0 == " " })
        return value.isEmpty ? nil : Data(value.utf8)
    }

    private func openEventStream(
        _ path: String, _ body: Data?, _ headers: [String: String], _ tokens: Tokens
    ) async throws -> (URLSession.AsyncBytes, HTTPURLResponse) {
        let method = body == nil ? "GET" : "POST"
        let req = try Self.streamRequest(for: path, body: body, headers: headers, accessToken: tokens.accessToken)
        let loggable = LoggablePath(path)
        Log.request(method, loggable)
        let (bytes, response) = try await streamSession.bytes(for: req)
        guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        Log.response(method, loggable, status: http.statusCode, bytes: 0, ms: 0)
        return (bytes, http)
    }

    /// A stream's request. Pure, so a test can see what the assistant's
    /// question carries.
    static func streamRequest(
        for path: String, body: Data?, headers: [String: String], accessToken: String
    ) throws -> URLRequest {
        var req = try request(for: path, method: body == nil ? "GET" : "POST", accessToken: accessToken)
        if let body {
            req.httpBody = body
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        req.setValue("text/event-stream", forHTTPHeaderField: "Accept")
        for (field, value) in headers { req.setValue(value, forHTTPHeaderField: field) }
        return req
    }

    /// The request every `APIClient` call starts from: the API host, the
    /// client header and THIS APP'S BEARER. Pure, so a test can see which
    /// requests carry the token — the account card's picture sends it for a
    /// root-relative `avatarUrl` (this path) and never for an absolute one
    /// (`AccountAvatarAPI.externalRequest`, a different host).
    static func request(for path: String, method: String, accessToken: String) throws -> URLRequest {
        var req = URLRequest(url: try url(for: path))
        ClientHeader.stamp(&req)
        req.httpMethod = method
        req.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        return req
    }

    /// The first request of a web page shown in the app (#910): the token goes
    /// once, to our own server, which answers with the page's own session. The
    /// web view sends it, not this client, and drops the header at the redirect.
    func webSessionRequest(for path: String) async throws -> URLRequest {
        try Self.request(for: path, method: "GET", accessToken: await usableTokens().accessToken)
    }

    private func perform(
        _ path: String, _ method: String, _ body: Data?, _ key: String?,
        _ ifMatch: String?, _ tokens: Tokens, _ contentType: String? = nil,
        ifNoneMatch: String? = nil, session: URLSession? = nil
    ) async throws -> (Data, HTTPURLResponse) {
        let session = session ?? self.session
        var req = try Self.request(for: path, method: method, accessToken: tokens.accessToken)
        if let body {
            req.httpBody = body
            req.setValue(contentType ?? "application/json",
                         forHTTPHeaderField: "Content-Type")
        }
        if let key { req.setValue(key, forHTTPHeaderField: "Idempotency-Key") }
        if let ifMatch { req.setValue(ifMatch, forHTTPHeaderField: "If-Match") }
        if let ifNoneMatch { req.setValue(ifNoneMatch, forHTTPHeaderField: "If-None-Match") }

        let loggable = LoggablePath(path)
        Log.request(method, loggable)
        let started = Date()
        do {
            let (data, response) = try await session.data(for: req)
            guard let http = response as? HTTPURLResponse else {
                throw URLError(.badServerResponse)
            }
            Log.response(
                method, loggable, status: http.statusCode, bytes: data.count,
                ms: Int(Date().timeIntervalSince(started) * 1000)
            )
            return (data, http)
        } catch {
            Log.failure(method, loggable, error)
            throw error
        }
    }

    /// The pair a request goes out with: refreshed first when it has expired,
    /// or when the account gained a farm since it was minted.
    ///
    /// For the farm alone, a refresh the server did not answer is no reason to
    /// stop: the token in hand still opens everything it did before, and only
    /// the new farm needs the next one. A refused refresh (`notSignedIn`) and
    /// no network are still thrown.
    private func usableTokens() async throws -> Tokens {
        let tokens = try currentTokens()
        if tokens.isExpired { return try await refresh(tokens) }
        guard tokens.farmsStale == true else { return tokens }
        do {
            return try await refresh(tokens)
        } catch APIError.http(let status, _, _, _, _) {
            Log.auth.info("refresh for a new farm put off (\(status, privacy: .public)); going on with the token in hand")
            return tokens
        }
    }

    /// The edge's two answers for a farm that is not in the token's
    /// `memberships` claim (agri-saas `checkTenantAccess`): not among the
    /// farms it lists, or it lists none at all — a person whose first farm
    /// came by invitation. The claim is as old as the token, so a farm joined
    /// since is refused until a refresh, up to fifteen minutes.
    static func tokenMayPredateFarm(status: Int, code: String?) -> Bool {
        status == 403 && (code == "cross_tenant_access_denied" || code == "no_tenant_access")
    }

    /// A pair minted after `seen` was refused `farm`, or nil when a refresh
    /// was already spent on this farm lately and the refusal stands.
    ///
    /// Several requests of one screen are refused together: the first
    /// refreshes, and the others join it or take the pair it stored, which
    /// costs the server nothing. Everything up to `refresh` marking itself in
    /// flight runs without a suspension, so two cannot both be the first.
    private func pair(knowing farm: String, after seen: Tokens) async throws -> Tokens? {
        let underWay = refreshing.map { $0.sessionID == seen.sessionID } ?? false
        if !underWay, Self.refreshDecision(seen: seen, stored: TokenStore.load()) == .perform,
           !farmAsks.allow(farm, session: seen.sessionID, at: .now) {
            return nil
        }
        return try await refresh(seen)
    }

    private func currentTokens() throws -> Tokens {
        #if DEBUG
        // THE KEYCHAIN IS NOT TOUCHED UNDER THE SEAM, and that is the whole
        // reason this branch exists rather than a `TokenStore.save` at launch.
        //
        // Planting a token would have been fewer lines and would have written
        // into the Keychain of whatever simulator the seam was pointed at —
        // including, one mistake later, the owner's signed-in one, replacing a
        // real session with a value no server issued. Reading past the
        // Keychain instead leaves it exactly as it was found.
        //
        // The token is never presented to anything: `FixtureURLProtocol`
        // answers before URLSession opens a socket.
        if UITestSeam.isActive { return UITestSeam.stubTokens }
        #endif
        guard let t = TokenStore.load() else { throw APIError.notSignedIn }
        return t
    }

    /// What to do when a caller asks to refresh.
    ///
    /// Pure, and separate from the network, because the rule it encodes is
    /// the whole bug — see `refresh(_:)`.
    enum RefreshDecision: Equatable {
        /// Somebody else already rotated past the token this caller saw.
        /// Their result is in the keychain; use it and send nothing.
        case alreadyRotated(Tokens)
        case perform
        case signedOut
    }

    /// Does this refresh response mean the token is DEAD, or merely that
    /// the server did not answer?
    ///
    /// Pure, and separate, because the distinction is the whole bug: the
    /// old code had no such concept and treated a 502 from a deploying
    /// server exactly like a rejected credential.
    static func invalidatesToken(status: Int) -> Bool { status == 401 }

    /// May a refresh that has just ANSWERED write its outcome to the Keychain?
    ///
    /// Only if the Keychain still holds the pair it started from. A refresh
    /// is a network round trip, and Изход can happen inside it (agri-saas#1191
    /// P0.9). Before this, a refresh that landed after a sign-out SAVED the
    /// departing user's new pair back into an emptied Keychain — the next
    /// launch opened signed in as them — and one refused after a NEW sign-in
    /// cleared the new user's tokens. Pure, so the rule is held by a test
    /// rather than by the timing of one.
    static func mayCommitRefresh(seen: Tokens, stored: Tokens?) -> Bool {
        stored?.refreshToken == seen.refreshToken
    }

    // MARK: - The access hold (agri-saas #3463)

    /// Posted when a route answered `403 ACCESS_KEY_REQUIRED`; `AuthClient`
    /// turns the session into the key screen.
    static let accessPendingNotification = Notification.Name("bg.agrent.app.accessPending")

    /// As `markTermsPending`: kept with the pair, for the session the refused
    /// request was made under only.
    private func markAccessPending(for seen: Tokens) {
        guard TokenStore.update(ifRefreshToken: seen.refreshToken, { $0.accessPending = true }) != nil
        else { return }
        NotificationCenter.default.post(name: Self.accessPendingNotification, object: nil)
    }

    /// A key was spent: the flag off and the access token expired in one
    /// step, as `termsAccepted` does — the bearer carries the hold, so the next
    /// request must refresh into a token minted after the key.
    func accessGranted() {
        tryRefreshAgain()
        TokenStore.updateCurrent {
            $0.accessPending = nil
            $0.expiresAt = .distantPast
        }
    }

    /// A pair minted now, for asking whether the hold still stands (#898).
    /// Nothing is marked first: when no answer comes, the pair in hand is as
    /// good as it was.
    func renewToken() async throws {
        _ = try await refresh(currentTokens())
    }

    /// The server no longer holds the account, though no key was spent here:
    /// only the mark goes. The token is the one that was just let through.
    func accessReleased() {
        TokenStore.updateCurrent { $0.accessPending = nil }
    }

    // MARK: - The age declaration (agri-saas OD33)

    /// Posted when a route answered `403 AGE_CONFIRMATION_REQUIRED`;
    /// `AuthClient` turns the session into the age screen.
    static let agePendingNotification = Notification.Name("bg.agrent.app.agePending")

    /// As `markTermsPending`: kept with the pair, for the session the refused
    /// request was made under only.
    private func markAgePending(for seen: Tokens) {
        guard TokenStore.update(ifRefreshToken: seen.refreshToken, { $0.agePending = true }) != nil
        else { return }
        NotificationCenter.default.post(name: Self.agePendingNotification, object: nil)
    }

    /// The declaration was recorded: the flag off and the access token expired
    /// in one step, as `termsAccepted` does — the server's gate reads
    /// `agePending` out of the bearer, so the next request must refresh into a
    /// token minted after the declaration.
    func ageConfirmed() {
        tryRefreshAgain()
        TokenStore.updateCurrent {
            $0.agePending = nil
            $0.expiresAt = .distantPast
        }
    }

    // MARK: - The terms gate (agrent-ios#193)

    /// Posted when a route answered the terms gate's 403; `AuthClient` turns
    /// a signed-in session into the terms screen.
    static let termsPendingNotification = Notification.Name("bg.agrent.app.termsPending")

    /// The session's account must accept the terms: kept WITH the pair, so a
    /// relaunch opens on the terms screen too. On this actor, like every other
    /// write of the pair, so it cannot interleave with a refresh's commit.
    ///
    /// Only for the session the refused request was made under — the same
    /// check a refresh commits by. After an Изход, or another person's
    /// sign-in, a 403 that answers late is nobody's, and must not send the
    /// next person to the terms.
    private func markTermsPending(for seen: Tokens) {
        // Compared and written under one lock (#289): an Изход between the
        // check and the write cannot be undone by it.
        guard TokenStore.update(ifRefreshToken: seen.refreshToken, { $0.termsPending = true }) != nil
        else { return }
        NotificationCenter.default.post(name: Self.termsPendingNotification, object: nil)
    }

    /// The terms are accepted: the flag off, and the access token treated as
    /// EXPIRED, in one step on this actor.
    ///
    /// The server's gate reads `termsPending` out of the bearer, so the token
    /// minted before the acceptance keeps every farm and person route a 403
    /// until it lapses — up to fifteen minutes. Expired here, the very next
    /// request refreshes first and carries a token minted after it.
    func termsAccepted() {
        tryRefreshAgain()
        TokenStore.updateCurrent {
            $0.termsPending = nil
            // The acceptance carries the age declaration (agri-saas OD33),
            // so a session held for both is released from both.
            $0.agePending = nil
            $0.expiresAt = .distantPast
        }
    }

    /// The account gained a farm: created here (`FarmsAPI.create`, #297), or
    /// found on the farm list after an invitation accepted in the browser
    /// (`FarmStore.refreshFarms`). The server's gate reads the farms out of the
    /// bearer's `memberships` claim, so the token minted before refuses the new
    /// farm until it lapses. Marked here, the next request refreshes first and
    /// carries it. Marked rather than expired, as `termsAccepted` does: this
    /// token still opens every other farm (`Tokens.farmsStale`).
    func membershipsChanged() {
        TokenStore.updateCurrent { $0.gainedFarm() }
    }

    // MARK: - The suspension (agrent-ios#283)

    /// Posted when the server refused this session's refresh and its tokens
    /// were cleared; `AuthClient` takes a signed-in session to the sign-in
    /// screen.
    static let sessionRefusedNotification = Notification.Name("bg.agrent.app.sessionRefused")

    /// Posted when an AI route answered `403 AI_CONSENT_REQUIRED` (#852), with
    /// the server's `provider` and `currentVersion` in `userInfo` when it sent
    /// them; `AIConsent` asks the person before the next AI request.
    static let aiConsentNotification = Notification.Name("bg.agrent.app.aiConsent")

    /// Posted when an AI route answered `403 AI_EXTRA_DATA_CONSENT_REQUIRED`:
    /// the second answer is off, and `AIConsent` records it so.
    static let aiExtraDataNotification = Notification.Name("bg.agrent.app.aiExtraData")

    nonisolated static func noteAIConsent(status: Int, code: String?, params: [String: String]?) {
        if status == 403, code == "AI_EXTRA_DATA_CONSENT_REQUIRED" {
            NotificationCenter.default.post(name: aiExtraDataNotification, object: nil)
            return
        }
        guard status == 403, code == "AI_CONSENT_REQUIRED" else { return }
        var info: [String: String] = [:]
        if let provider = params?["provider"] { info["provider"] = provider }
        if let version = params?["currentVersion"] { info["currentVersion"] = version }
        NotificationCenter.default.post(name: aiConsentNotification, object: nil, userInfo: info)
    }

    /// Posted when a farm route answered `403 MFA_REQUIRED`, with the farm's
    /// slug as `userInfo["farm"]`; `FarmSecondFactor` asks for its code (#689).
    static let farmSecondFactorNotification = Notification.Name("bg.agrent.app.farmSecondFactor")

    /// Posted when a route answered `403 ACCOUNT_SUSPENDED`; `AuthClient`
    /// turns a signed-in session into the suspended screen.
    static let suspendedNotification = Notification.Name("bg.agrent.app.accountSuspended")

    /// What a suspension refusal makes of the stored pair.
    ///
    /// Only `/me`'s refusal says whether the person's own deletion is pending
    /// (`params.erasesAt`, agri-saas #1670), and only if no cancel landed
    /// while it was out (`deletionCancels`); any other refusal is the same
    /// suspension saying nothing about it, so `/me`'s last word is kept.
    /// Pure, for `AccountSuspensionTests`.
    static func suspending(_ tokens: Tokens, saysDeletion: Bool, erasesAt: Date?) -> Tokens {
        var marked = tokens
        marked.suspended = true
        if saysDeletion { marked.suspendedErasesAt = erasesAt }
        return marked
    }

    /// The suspension lifted: both marks off. Pure, like `suspending`.
    static func lifting(_ tokens: Tokens) -> Tokens {
        var lifted = tokens
        lifted.suspended = nil
        lifted.suspendedErasesAt = nil
        return lifted
    }

    /// Kept WITH the pair, on this actor, for the session the refused
    /// request was made under — `markTermsPending`'s rule, for its reason: a
    /// refusal that answers after an Изход is nobody's.
    private func markSuspended(for seen: Tokens, saysDeletion: Bool, erasesAt: Date?) {
        guard TokenStore.update(ifRefreshToken: seen.refreshToken, {
            $0 = Self.suspending($0, saysDeletion: saysDeletion, erasesAt: erasesAt)
        }) != nil else { return }
        NotificationCenter.default.post(name: Self.suspendedNotification, object: nil)
    }

    private func liftSuspension(for seen: Tokens) {
        TokenStore.update(ifRefreshToken: seen.refreshToken) {
            if $0.suspended == true { $0 = Self.lifting($0) }
        }
    }

    /// The account's deletion was cancelled (`DELETE /api/account/deletion`,
    /// from either screen): a suspended pair's date is gone, its suspension
    /// is not. For the session that sent the cancel only, as every other
    /// late write of the pair.
    private func deletionCancelled(for seen: Tokens) {
        deletionCancels &+= 1
        TokenStore.update(ifRefreshToken: seen.refreshToken) {
            if $0.suspended == true { $0.suspendedErasesAt = nil }
        }
    }

    /// The new pair a refresh brought, carrying the stored pair's session
    /// marks — the terms and the suspension — and its session: a rotation is
    /// the same session. Pure, for the tests.
    static func rotated(_ stored: Tokens, to fresh: Tokens) -> Tokens {
        var next = fresh
        next.termsPending = stored.termsPending
        next.accessPending = stored.accessPending
        next.agePending = stored.agePending
        next.suspended = stored.suspended
        next.suspendedErasesAt = stored.suspendedErasesAt
        next.sessionID = stored.sessionID
        next.newRelayAccount = stored.newRelayAccount
        next.appleUser = stored.appleUser
        return next
    }

    /// A different stored refresh token means "rotated" only WITHIN a session.
    /// The pair stored may be another person's, who signed in while this
    /// request was out; taking it would send this caller's body again as them.
    /// So another session's pair is a sign-out to this caller.
    static func refreshDecision(seen: Tokens, stored: Tokens?) -> RefreshDecision {
        guard let stored, stored.sessionID == seen.sessionID else { return .signedOut }
        return stored.refreshToken == seen.refreshToken
            ? .perform
            : .alreadyRotated(stored)
    }

    /// Let the next refresh go out although the server's wait is not over:
    /// the person asked (a pull, a press, a step that needs a new token), or
    /// the phone is on another network, whose address the limit never saw.
    /// Once: another 429 closes it again.
    func tryRefreshAgain() {
        refreshPause = nil
        networkWatch?.cancel()
        networkWatch = nil
    }

    /// Close refreshes for `pause`, and open them early on another network.
    private func pauseRefreshes(_ pause: RefreshPause) {
        networkWatch?.cancel()
        refreshPause = pause
        let watch = Task {
            // The first path is the network the refusal came on.
            var refusedOn: NetworkInUse?
            for await path in NWPathMonitor() {
                if Task.isCancelled { return }
                // Between two networks there is none: wait for the next.
                guard path.status == .satisfied else { continue }
                let network = NetworkInUse(path)
                if let refusedOn, refusedOn != network {
                    Log.auth.info("another network; the token refresh may be tried again")
                    tryRefreshAgain()
                    return
                }
                refusedOn = network
            }
        }
        networkWatch = watch
        Task {
            try? await Task.sleep(for: RefreshPause.longest)
            watch.cancel()
        }
    }

    /// Single-flight, and single-flight was NOT enough.
    ///
    /// ── The bug this fixes, measured in production ──
    ///
    /// Refresh tokens rotate and are single-use. Presenting one that has
    /// already been consumed is treated as THEFT: the server burns the whole
    /// rotation lineage and the session, immediately and irreversibly. The
    /// owner was signed out twice in one afternoon, 34 minutes into a
    /// session, and the database recorded both as
    /// `security:refresh-replayed`.
    ///
    /// The app was the thief. Two requests race:
    ///
    ///   1. A and B both go out carrying the same expired access token.
    ///   2. Both come back 401.
    ///   3. A refreshes, rotates, stores the new pair, clears `refreshing`.
    ///   4. B now calls refresh — and `refreshing` is already nil, so the
    ///      guard does nothing. B sends the refresh token IT captured in
    ///      step 1, which A consumed 1.02 seconds ago.
    ///
    /// The old guard covered concurrency only while a refresh was IN FLIGHT.
    /// The dangerous window is longer than that: it lasts as long as any
    /// caller is still holding a `Tokens` value it read before the rotation.
    /// A single-flight promise cannot see that, because the second caller
    /// never overlapped the first — it arrived just after.
    ///
    /// So the keychain, not the promise, is the source of truth. If the
    /// stored refresh token is not the one this caller saw, the rotation
    /// already happened and its result is sitting there: take it and send
    /// nothing. The promise still exists, for genuine overlap.
    ///
    /// ── What this does NOT fix ──
    ///
    /// The owner's FIRST sign-out had a 522-second gap, not 1.02, and that
    /// is a different animal: the server rotated and committed, the response
    /// never arrived, and the app kept a token the server had already spent.
    /// From then on the stored token is poisoned and the next refresh —
    /// however well behaved — is indistinguishable from a replay. No client
    /// can fix that alone. The server is adding a bounded grace window that
    /// re-issues the live successor instead of burning the family, which is
    /// the same idea as the `Idempotency-Key` on writes: a lost response
    /// must not be punished as a second attempt.
    private func refresh(_ seen: Tokens) async throws -> Tokens {
        switch Self.refreshDecision(seen: seen, stored: TokenStore.load()) {
        case .signedOut:
            throw APIError.notSignedIn
        case .alreadyRotated(let fresh):
            Log.auth.info("refresh skipped, another caller already rotated")
            return fresh
        case .perform:
            break
        }

        // Only this session's: a sign-in's first refresh must not come back
        // with the last person's pair because theirs was still out.
        if let refreshing, refreshing.sessionID == seen.sessionID {
            return try await refreshing.task.value
        }
        // The server put refreshes off, and an ask right after is a sure 429
        // which some of its limiters count again. Every request of every
        // screen comes through here once the token has lapsed, so without this
        // each of them asked. The tokens stay, and so does the person.
        if let refusal = refreshPause?.refusal(for: seen.sessionID, at: .now) { throw refusal }
        let task = Task<Tokens, Error> {
            // Its own marker only: a newer session's refresh may have taken
            // the place meanwhile, and clearing that one would let its token
            // be sent twice.
            defer { if refreshing?.sessionID == seen.sessionID { refreshing = nil } }
            Log.auth.info("token refresh starting")
            var req = URLRequest(url: Config.baseURL.appending(path: "/api/auth/token/refresh"))
            ClientHeader.stamp(&req)
            req.httpMethod = "POST"
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try JSONEncoder().encode(["refreshToken": seen.refreshToken])

            let (data, response) = try await session.data(for: req)
            guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
                // The status and code are logged, but DO NOT expect them
                // to name the cause, and this correction matters because the
                // commit that added this line claimed they would.
                //
                // The server returns 401 `invalid_grant` for EVERY refresh
                // failure — unparseable body, missing field, unknown token,
                // revoked, expired, replayed — deliberately and identically,
                // so a caller cannot enumerate the difference. Telling a
                // thief that their replay was the thing that was noticed is
                // exactly what that uniformity prevents.
                //
                // So this cannot discriminate, and only the server's own
                // logs can. It is still worth recording: it confirms the
                // response really was 401 rather than a 404 from a moved
                // route or a proxy page, which is a different failure
                // wearing the same words.
                //
                // Both values are safe to persist: a status is a number and a
                // code is a fixed identifier chosen by the server's authors.
                // The body is NOT logged — it is the one response in the app
                // guaranteed to contain tokens.
                let code = Self.envelope(from: data)?.code
                let status = (response as? HTTPURLResponse)?.statusCode ?? -1

                // ── ONLY A 401 INVALIDATES THE TOKEN ──
                //
                // This used to clear on ANY non-200, and that signed the
                // owner out of a working session. Measured: at 18:18 the
                // refresh returned **502** — the server restarting for a
                // deploy — and the app destroyed a refresh token that was
                // perfectly valid, because a gateway error and a rejected
                // credential took the same branch.
                //
                // It is invisible from the server side too: no session was
                // revoked, so the query that finds replayed-token burns
                // correctly reports zero while the operator is sitting on
                // a sign-in screen. Two true statements, one signed-out
                // farmer.
                //
                // The server returns 401 `invalid_grant` for every genuine
                // refusal — unparseable, expired, revoked, replayed — so a
                // 401 is the whole set of "this token is dead". Anything
                // else means the server did not answer the question, and a
                // question that was not answered is not a no.
                // A SUSPENSION ARRIVES HERE AS A 401 TOO, not as its own code:
                // it revokes every live session, and this route answers every
                // refusal identically by design. The suspended screen comes
                // from the next sign-in's `/me`, which can say why (#283).
                guard status == 401 else {
                    Log.auth.error(
                        "token refresh failed but NOT rejected (\(status, privacy: .public) \(code ?? "no code", privacy: .public)), keeping tokens"
                    )
                    // A CODE, so the sentence can say what happened.
                    //
                    // Without one this threw a bare 400 and `UserMessage`
                    // rendered the generic «Заявката съдържа невалидни данни.»
                    // — on every screen, for a session that could not be
                    // renewed. The owner met it as "the satellite data does
                    // not render", which is what it looks like from the
                    // outside: the request that failed is invisible and the
                    // sentence blames the data.
                    //
                    // Keeping the tokens is still right — see above, a
                    // question that was not answered is not a no — and the
                    // episode that prompted this PROVED the rule rather than
                    // breaking it. The 400 came from a different application
                    // answering on the same hostname, not from this server;
                    // clearing tokens on it would have signed a farmer out
                    // because of a proxy. The premise above was true of the
                    // server and false only of what reached us.
                    //
                    // What was wrong was saying nothing true about it. Silence
                    // plus a generic sentence blaming the DATA is the worst of
                    // both, so the failure now names itself.
                    //
                    // AND IT CARRIES ITS WAIT. The token refresh is the auth
                    // limiter's 10-a-minute tier, and its 429 surfaces from
                    // `send` as the failure of the request that needed the
                    // refresh — so the outbox pauses on it as it would on the
                    // route's own 429. Right, not incidental: the next attempt
                    // needs a refresh too. That limiter does not clamp, so "0"
                    // is a real answer here and the floor is `RateLimitGate`'s.
                    //
                    // AND A 429 IS NOT GIVEN THE INVENTED CODE. A code is
                    // looked up before `UserMessage`'s 429 rule, and this one
                    // says to choose «Изход» and sign in again — advice that
                    // signs a farmer out, and signing back in goes through the
                    // same auth limiter that just refused. The limiter's own
                    // body carries `RATE_LIMITED`; only a 429 with no code — a
                    // proxy's, or the other application on this hostname —
                    // reached this, and without a code it now says what every
                    // other 429 says.
                    let refusal = APIError.http(status: status,
                                                code: code ?? (status == 429 ? nil : "TOKEN_REFRESH_FAILED"),
                                                message: nil,
                                                retryAfterSeconds: (response as? HTTPURLResponse)
                                                    .flatMap { Self.retryAfterSeconds(for: $0) })
                    // A 429 is waited out by every later refresh of this
                    // session, not only by the request that met it. That one
                    // is told the same wait, or the outbox would sit out the
                    // server's quarter of an hour on its own.
                    if let wait = RateLimitGate.wait(for: refusal) {
                        let pause = RefreshPause(sessionID: seen.sessionID, code: code, wait: wait, at: .now)
                        pauseRefreshes(pause)
                        throw pause.refusal(for: seen.sessionID, at: .now) ?? refusal
                    }
                    throw refusal
                }

                Log.auth.error(
                    "token refresh rejected (\(status, privacy: .public) \(code ?? "no code", privacy: .public)), clearing tokens"
                )
                // Only the pair this refresh was FOR. If the Keychain moved on
                // meanwhile — Изход, or somebody else signed in — the dead token
                // is not the one stored, and clearing would sign out the wrong
                // session.
                // And the app leaves the session it can no longer reach.
                // Clearing alone left the owner inside the app for days over
                // its cache, every flag off and every request failing before
                // it left the phone (2026-11-12: a 14-day session had
                // expired). Only when THIS pair was the one cleared.
                if TokenStore.clear(ifRefreshToken: seen.refreshToken) {
                    NotificationCenter.default.post(name: Self.sessionRefusedNotification, object: nil)
                }
                throw APIError.notSignedIn
            }
            struct R: Decodable { let accessToken: String; let refreshToken: String; let expiresIn: Int }
            let r = try JSONDecoder().decode(R.self, from: data)
            let fresh = Tokens(
                accessToken: r.accessToken,
                refreshToken: r.refreshToken,
                expiresAt: Date().addingTimeInterval(TimeInterval(r.expiresIn)),
                sessionID: seen.sessionID,
                mintedAt: Date()
            )
            // NOT saved if the session ended while this was in flight: that
            // would resurrect a signed-out user's tokens. The pair is still
            // returned to this caller, whose request was made under it.
            //
            // A refresh is the same session, so the terms flag carries over —
            // as STORED NOW, not as it was when this began: an acceptance
            // recorded while the request was out must not be undone by its
            // answer. The suspension's marks likewise. Compared and written
            // under one lock (#289).
            guard let committed = TokenStore.update(ifRefreshToken: seen.refreshToken, {
                $0 = Self.rotated($0, to: fresh)
            }) else {
                Log.auth.info("refresh answered after the session changed, not saved")
                return fresh
            }
            return committed
        }
        refreshing = Refreshing(sessionID: seen.sessionID, task: task)
        return try await task.value
    }
}

/// A refresh the server refused with a 429, and until when.
///
/// Never longer than a minute, whatever `Retry-After` says. The server can say
/// a quarter of an hour, and it says it to an ADDRESS: the phone may be on
/// another one long before, and a person must not be kept out of the app that
/// long for what their neighbours on the same carrier did. One try a minute
/// costs the server little.
///
/// Held for the session that met it. The limiter counts by address, so another
/// person signing in on this phone may meet the same wait, but they are told so
/// by their own first ask rather than by somebody else's refusal.
struct RefreshPause {
    static let longest: Duration = .seconds(60)

    private let sessionID: String?
    private let code: String?
    private var gate = RateLimitGate()

    init(sessionID: String?, code: String?, wait: Duration, at now: ContinuousClock.Instant) {
        self.sessionID = sessionID
        self.code = code
        gate.close(for: min(wait, Self.longest), at: now)
    }

    /// The same 429 the server gave, with the seconds LEFT of this pause: the
    /// outbox pauses on it as on the original. nil once the moment has come.
    func refusal(for session: String?, at now: ContinuousClock.Instant) -> APIClient.APIError? {
        guard session == sessionID, let left = gate.remaining(at: now) else { return nil }
        // Rounded up, or the last part of a second would read as «now».
        let seconds = Int(left.components.seconds) + (left.components.attoseconds > 0 ? 1 : 0)
        return .http(status: 429, code: code, message: nil, retryAfterSeconds: seconds)
    }
}

/// Which network the phone is on, as far as a limit kept by address goes: the
/// interface in use and its gateways, so another Wi-Fi counts and a change of
/// signal does not.
struct NetworkInUse: Equatable, Sendable {
    let interface: NWInterface.InterfaceType?
    let gateways: [NWEndpoint]

    init(interface: NWInterface.InterfaceType?, gateways: [NWEndpoint]) {
        self.interface = interface
        self.gateways = gateways
    }

    init(_ path: NWPath) {
        let kinds: [NWInterface.InterfaceType] = [.wifi, .wiredEthernet, .cellular, .other]
        self.init(interface: kinds.first { path.usesInterfaceType($0) }, gateways: path.gateways)
    }
}

/// Which farms a refresh was spent on after the edge refused them.
///
/// A farm the person has LEFT is refused with the same code as one just
/// joined, and with every token. So one refresh per farm and session, then
/// none for `interval`: the server allows few of them, for a whole address.
struct FarmTokenAsks {
    static let interval: Duration = .seconds(300)

    private struct Key: Hashable {
        let session: String?
        let farm: String
    }

    private var spent: [Key: ContinuousClock.Instant] = [:]

    /// Whether to spend one now; true records it.
    mutating func allow(_ farm: String, session: String?, at now: ContinuousClock.Instant) -> Bool {
        spent = spent.filter { $0.value.duration(to: now) < Self.interval }
        let key = Key(session: session, farm: farm)
        guard spent[key] == nil else { return false }
        spent[key] = now
        return true
    }
}
