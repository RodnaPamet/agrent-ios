import Foundation

/// Deleting one's own account, in the app (agrent-ios#281; agri-saas #1597
/// P5.6, #1598 P5.7).
///
/// ── Why it is here at all ──
///
/// App Store guideline 5.1.1(v): an app in which an account can be created
/// must let the person delete it in the app. A link to the web is a
/// rejection, so this ships in the same release as the server side (owner,
/// recorded on agri-saas #1598).
///
/// ── What a request does ──
///
/// `POST` starts a grace period and FREEZES the account: every live session
/// is revoked at once, this phone's included, so the caller goes signed-out
/// locally and never retries. Asking twice does not restart the clock —
/// `alreadyRequested` says so and the original `erasesAt` stands. The date is
/// shown as the server sent it and never computed here: two places deriving
/// one deadline is two places to get it wrong.
///
/// At the end of the grace period the account is pseudonymised, not erased
/// whole — the privacy notice says what survives, and `DeleteAccountView`
/// says no more than it does.
///
/// ── Recovery is explicit (owner, 2026-10-11) ──
///
/// Signing in does not cancel. A person whose deletion is pending signs in
/// and sees only the recovery screen, whose «Възстанови профила» is `cancel`.
/// Revoked sessions are not restored by it; the ability to sign in is.
///
/// ── The export is not here ──
///
/// `GET /api/account/export` stays on the web (owner, 2026-10-11).
///
/// ── The Apple link goes with the account (agri-saas #3881) ──
///
/// Apple asks an app to end its «Вход с Apple» link when the account is
/// deleted, and only a fresh code from Apple's own sheet lets the server do
/// it. `appleLink` says whether the sheet is worth showing, and `request`
/// carries the code. Neither ever holds the deletion back: with no answer, no
/// sheet or no code it is sent as it always was, and the person is told how to
/// end the link by hand.
///
/// Never fired from development, CI or the screenshot harness: the owner
/// makes the first real request.
enum AccountDeletionAPI {
    static let path = "/api/account/deletion"

    /// Whether Apple can be asked to end this account's link.
    struct AppleLink: Decodable, Equatable, Sendable {
        /// The account has «Вход с Apple».
        let connected: Bool
        /// The server can end the link with a code from this phone.
        let canEndInApp: Bool

        /// Whether Apple's sheet is worth showing.
        var asksApple: Bool { connected && canEndInApp }
    }

    private struct Status: Decodable, Sendable { let appleLink: AppleLink }

    /// What became of the link when the deletion was recorded.
    enum AppleOutcome: String, Equatable, Sendable {
        /// Apple confirmed: it is gone.
        case ended
        /// Apple did not answer; the server asks again by itself for days.
        case retrying
        /// Nobody ended it, so the person does.
        case byHand = "by_hand"
        /// The account has no Apple sign-in.
        case notConnected = "not_connected"
    }

    /// `AccountDeletionRequested`.
    struct Requested: Decodable, Equatable, Sendable {
        /// A request was already outstanding; `erasesAt` is ITS date.
        let alreadyRequested: Bool
        /// When the erasure runs. Nullable in the spec, so a sentence
        /// without a date exists for it.
        let erasesAt: Date?
        /// The server's grace period, said when there is no date.
        let graceDays: Int?
        /// Nil from a server older than #3881. A word this build does not
        /// know is `byHand`: the instructions are right whatever it meant.
        let appleLink: AppleOutcome?

        private enum CodingKeys: String, CodingKey { case alreadyRequested, erasesAt, graceDays, appleLink }

        init(alreadyRequested: Bool, erasesAt: Date?, graceDays: Int? = nil, appleLink: AppleOutcome? = nil) {
            self.appleLink = appleLink
            self.alreadyRequested = alreadyRequested
            self.erasesAt = erasesAt
            self.graceDays = graceDays
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            alreadyRequested = try c.decodeIfPresent(Bool.self, forKey: .alreadyRequested) ?? false
            // Through `BgDate`, the one instant parser: with or without
            // fractional seconds. A date this build cannot read costs the
            // date, never the answer that the request was recorded.
            erasesAt = (try? c.decodeIfPresent(String.self, forKey: .erasesAt)).flatMap { $0 }
                .flatMap(BgDate.parseInstant)
            graceDays = (try? c.decodeIfPresent(Int.self, forKey: .graceDays)) ?? nil
            appleLink = ((try? c.decodeIfPresent(String.self, forKey: .appleLink)) ?? nil)
                .map { AppleOutcome(rawValue: $0) ?? .byHand }
        }
    }

    /// `AccountDeletionCancelled`. `wasRequested: false` means nothing was
    /// pending — success, not an error.
    struct Cancelled: Decodable, Equatable, Sendable {
        let wasRequested: Bool
    }

    /// What the page asks as it opens. Throws from a server older than #3881,
    /// which has no `GET` here; the caller reads that as not known.
    static func appleLink() async throws -> AppleLink {
        let data = try await APIClient.shared.data(for: path)
        return try await APIClient.shared.decode(data, as: Status.self).appleLink
    }

    /// The same, for a deletion that is about to be sent and cannot wait for
    /// it: nil when no answer came in `limit`, or none came at all.
    static func appleLink(
        within limit: Duration,
        ask: @escaping @Sendable () async throws -> AppleLink = { try await appleLink() }
    ) async -> AppleLink? {
        await withTaskGroup(of: AppleLink?.self) { group in
            group.addTask { try? await ask() }
            group.addTask {
                try? await Task.sleep(for: limit)
                return nil
            }
            let first = await group.next() ?? nil
            group.cancelAll()
            return first
        }
    }

    /// Only the code is sent, and only when there is one: without it the body
    /// is `{}`, as it was before #3881.
    struct Request: Encodable, Equatable, Sendable {
        let appleAuthorizationCode: String?
    }

    /// Ask for the account to be deleted. Not retried by anything here: if it
    /// landed, this phone's session is already gone, and Apple's code is
    /// good for one use.
    ///
    /// With a code the server speaks to Apple before it answers, for up to
    /// some fifteen seconds, so that request is on the session that waits.
    static func request(appleCode: String?) async throws -> Requested {
        let body = Request(appleAuthorizationCode: appleCode)
        guard appleCode == nil else {
            return try await APIClient.shared.postAllowedToThink(path, body: body, as: Requested.self)
        }
        let data = try await APIClient.shared.postReturningData(path, body: body, idempotencyKey: nil)
        return try await APIClient.shared.decode(data, as: Requested.self)
    }

    /// Cancel a pending deletion — the recovery screen's «Възстанови профила».
    static func cancel() async throws -> Cancelled {
        let data = try await APIClient.shared.deleteReturningData(path)
        return try await APIClient.shared.decode(data, as: Cancelled.self)
    }
}
