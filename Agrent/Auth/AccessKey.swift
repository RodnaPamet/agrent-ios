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
        try await APIClient.shared.post(path, body: Redeem(key: key), as: Redeemed.self)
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

enum AccessKeyText {
    static let title = "Ключ за достъп"
    static let lead = "Agrent засега е само с покана. Въведете ключа, който сте получили."
    static let field = "Ключ"
    static let prompt = "AGR-XXXX-XXXX"
    static let send = "Продължи"
    static let sending = "Проверка на ключа"
    static let invalid = "Този ключ не е валиден. Проверете го или поискайте нов."
}
