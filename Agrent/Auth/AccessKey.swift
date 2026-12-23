import Foundation
import Observation

/// Spending an access key IN THE APP (agri-saas #3463, owner 2026-12-08).
///
/// A new account nobody has let in — no key, no farm invitation — is refused
/// by every farm and person route (`403 ACCESS_KEY_REQUIRED`) until a key is
/// spent. Google, Microsoft and Apple accounts all meet it on the phone, and
/// none of them has a browser session to spend it in, so the app asks.
enum AccessKeyAPI {
    /// Under `/api/auth/`, which the hold lets through.
    static let path = "/api/auth/access-key"

    /// The key as typed: the server forgives case, spaces, dashes, a missing
    /// «AGR» and Cyrillic look-alike letters, so nothing is tidied here.
    struct Redeem: Encodable, Equatable, Sendable {
        let key: String
    }

    struct Redeemed: Decodable, Equatable, Sendable {
        let ok: Bool
        let granted: Bool
    }

    /// SPENDS A KEY — a write. Nothing in development, CI or A11yShots sends
    /// it: under the UI-test seam every write is a 501 that never leaves the
    /// process, and the first real one is the person's own tap.
    static func redeem(_ key: String) async throws -> Redeemed {
        // The person pressed «Продължи»: if the token has lapsed, a refresh
        // the server put off earlier is tried once more for it.
        await APIClient.shared.tryRefreshAgain()
        return try await APIClient.shared.post(path, body: Redeem(key: key), as: Redeemed.self)
    }

    /// Ask whether the hold still stands (#898). A read, and never a key.
    ///
    /// ── Not `/me` ──
    ///
    /// The hold lets every `/api/auth/` route through, `/me` included, so
    /// `/me` answers 200 to a held account and says nothing about it. This
    /// asks the person's farms: a route the hold does refuse, with no flag of
    /// its own, and an empty list for somebody with no farm.
    ///
    /// ── A new token first ──
    ///
    /// The hold is read out of the bearer, so the token minted while the
    /// person was held is refused until it lapses, whatever has opened since.
    /// Refreshed outright, never expired first: when the refresh gets no
    /// answer the token in hand must still be good for spending a key.
    static func askWhetherHeld() async throws {
        try await APIClient.shared.renewToken()
        _ = try await APIClient.shared.data(for: FarmsAPI.farmsPath)
    }

    /// Unknown, used and revoked keys are one answer on the server.
    static func isInvalid(_ error: Error) -> Bool {
        guard case APIClient.APIError.http(_, let code, _, _, _) = error else { return false }
        return code == "ACCESS_KEY_INVALID"
    }
}

/// The key screen's state.
@Observable
@MainActor
final class AccessKeyStore {
    var key = ""
    private(set) var sending = false
    /// Why the last «Продължи» did not land, said under the field.
    private(set) var failure: String?

    @ObservationIgnored private let send: @MainActor (String) async throws -> AccessKeyAPI.Redeemed

    init(send: @escaping @MainActor (String) async throws -> AccessKeyAPI.Redeemed = {
        try await AccessKeyAPI.redeem($0)
    }) {
        self.send = send
    }

    /// Something that could be a key has been typed.
    var canSend: Bool {
        !sending && key.contains { $0.isLetter || $0.isNumber }
    }

    /// Spend the key typed. Returns whether it landed; `sending` stays true
    /// on success, as the terms screen's does, while the app moves on.
    @discardableResult
    func redeem() async -> Bool {
        guard canSend else { return false }
        sending = true
        failure = nil
        do {
            _ = try await send(key.trimmingCharacters(in: .whitespacesAndNewlines))
            return true
        } catch where AccessKeyAPI.isInvalid(error) {
            sending = false
            failure = AccessKeyText.invalid
            return false
        } catch {
            sending = false
            failure = UserMessage.text(for: error)
            return false
        }
    }
}

/// Whether the key screen is still needed (#898).
///
/// The hold used to be left only by spending a key, so a person held before
/// registration opened to everybody kept reading that Agrent is by invitation
/// until they happened to sign out. The screen now asks as it appears and on
/// every return to the app.
///
/// Kept by `AuthClient`, not by the screen: the wait between two asks must
/// outlive the view, or a screen that left and came back would ask at once,
/// every time.
@Observable
@MainActor
final class AccessRecheck {
    enum Answer: Equatable, Sendable {
        /// The hold is gone. The terms or the age may be owed next; the
        /// server checks those only after it.
        case open
        case held
        /// The session ended or the question was dropped: nothing to say.
        case dropped
        /// Nobody answered it, and the sentence that says why.
        case unanswered(String)
    }

    private struct Outcome: Sendable {
        let answer: Answer
        /// Whether the server was asked at all.
        let reached: Bool
    }

    /// The least time between two asks the server answered. Each one spends a
    /// token refresh, and the server allows ten of those per quarter of an
    /// hour before it stops answering for the next one: at two minutes, going
    /// in and out of the app all the time stays under it.
    static let interval: Duration = .seconds(120)

    private(set) var checking = false
    /// Why the last ask got no answer; nil once one does.
    private(set) var failure: String?

    @ObservationIgnored private var asking: Task<Outcome, Never>?
    @ObservationIgnored private var lastAnswered: ContinuousClock.Instant?
    /// Whose wait and failure these are: the next person's sign-in must not
    /// inherit them (`SessionEpoch`).
    @ObservationIgnored private var epoch: Int?
    @ObservationIgnored private let ask: @MainActor () async throws -> Void
    @ObservationIgnored private let tokenIsFresh: @MainActor () -> Bool
    @ObservationIgnored private let now: @MainActor () -> ContinuousClock.Instant

    init(ask: @escaping @MainActor () async throws -> Void = { try await AccessKeyAPI.askWhetherHeld() },
         tokenIsFresh: @escaping @MainActor () -> Bool = { TokenStore.load()?.isFresh() ?? false },
         now: @escaping @MainActor () -> ContinuousClock.Instant = { ContinuousClock.now }) {
        self.ask = ask
        self.tokenIsFresh = tokenIsFresh
        self.now = now
    }

    /// Ask once. True only when the server no longer holds the account.
    ///
    /// One at a time: a second caller gets false, and the first acts on the
    /// answer. Inside `interval` of an answer it asks nothing, unless the
    /// person pressed the button; nor while the token is fresh. An ask that never reached the server does
    /// not count, so the next return to the app tries again.
    func check(byHand: Bool = false) async -> Bool {
        if epoch != SessionEpoch.current {
            epoch = SessionEpoch.current
            lastAnswered = nil
            failure = nil
            // Theirs, if one is still out: it answers to nobody now.
            asking?.cancel()
            asking = nil
        }
        guard asking == nil else { return false }
        if !byHand, let lastAnswered, lastAnswered.duration(to: now()) < Self.interval { return false }

        // Everybody new meets this screen seconds after signing in, with a
        // token that has just said they are held.
        if !byHand, tokenIsFresh() { return false }

        checking = true
        let mine = epoch
        let task = Task { [ask] () -> Outcome in
            do {
                try await ask()
                return Outcome(answer: .open, reached: true)
            } catch {
                return Outcome(answer: Self.answer(to: error), reached: !(error is URLError))
            }
        }
        asking = task
        let outcome = await task.value
        // Another session's ask may have taken the place meanwhile.
        guard mine == epoch else { return false }
        asking = nil
        checking = false
        guard mine == SessionEpoch.current else { return false }
        if outcome.reached { lastAnswered = now() }
        if case .unanswered(let text) = outcome.answer { failure = text } else { failure = nil }
        return outcome.answer == .open
    }

    /// Drop the ask in flight and wait until it is gone. For a key just spent
    /// (`AuthClient.accessGranted`): an ask sent before the key could answer
    /// "held" after it, and the token refresh it began could bring back a
    /// token minted before it.
    func stop() async {
        asking?.cancel()
        _ = await asking?.value
    }

    /// What a refusal of the ask means.
    nonisolated static func answer(to error: any Error) -> Answer {
        if error is CancellationError || (error as? URLError)?.code == .cancelled { return .dropped }
        if case APIClient.APIError.notSignedIn = error { return .dropped }
        if case APIClient.APIError.http(let status, let code, _, _, _) = error, status == 403 {
            switch code {
            case "ACCESS_KEY_REQUIRED": return .held
            case "TERMS_ACCEPTANCE_REQUIRED", "AGE_CONFIRMATION_REQUIRED": return .open
            // Its own screen takes over (`AuthClient.suspensionSeen`).
            case "ACCOUNT_SUSPENDED": return .dropped
            default: break
            }
        }
        return .unanswered(AccessKeyText.unchecked + " " + UserMessage.text(for: error))
    }
}

enum AccessKeyText {
    static let unchecked = "Не успяхме да проверим дали достъпът вече е отворен."
    static let checkAgain = "Провери отново"
    static let checking = "Проверка на достъпа"
    static let title = "Ключ за достъп"
    static let lead = "Agrent засега е само с покана. Въведете ключа, който сте получили."
    static let field = "Ключ"
    static let prompt = "AGR-XXXX-XXXX"
    static let send = "Продължи"
    static let sending = "Проверка на ключа"
    static let invalid = "Този ключ не е валиден. Проверете го или поискайте нов."
}
