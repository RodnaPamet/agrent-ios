import Foundation

/// Google and Apple on an account that already exists (agri-saas #3872):
/// which are connected, connecting one, and removing one.
///
/// ── Why it exists ──
///
/// «Вход с Apple» with «Hide My Email» gives the server an address that
/// matches nobody, so a farmer who already had an account got a second, empty
/// one. Connected here first, Apple opens the account they have.
///
/// ── The answer attaches nothing by itself ──
///
/// Google's or Apple's answer becomes a one-time code, and only the session
/// that started the attempt can spend it (`completePath`). So nothing that
/// arrives at the callback address is a credential for anybody else.
enum SignInMethodsAPI {
    static let listPath = "/api/account/sign-in-methods"
    static let connectPath = "/api/account/sign-in-methods/connect"
    static let answerApplePath = "/api/account/sign-in-methods/connect/apple"
    static let completePath = "/api/account/sign-in-methods/connect/complete"
    static func removePath(_ provider: String) -> String {
        "/api/account/sign-in-methods/\(URLEscape.segment(provider))"
    }

    enum Provider: String, Equatable, Sendable, Encodable {
        case google
        case apple
        /// Has no button any more (owner, 2026-12-21). Listed only for an
        /// older account that still has it, and only to be removed.
        case microsoft = "microsoft-entra-id"

        var name: String {
            switch self {
            case .google: "Google"
            case .apple: "Apple"
            case .microsoft: "Microsoft"
            }
        }
    }

    // MARK: The list

    struct Method: Equatable, Sendable, Identifiable {
        let provider: Provider
        let connected: Bool
        /// False for the last way in, and for one that is not connected.
        let canDisconnect: Bool
        let connectableInApp: Bool

        var id: String { provider.rawValue }
    }

    struct Methods: Decodable, Equatable, Sendable {
        let methods: [Method]
        /// How many passkeys the account has.
        let passkeys: Int
        /// False means every change below is refused until a new sign-in.
        let signedInRecently: Bool

        /// Whether a person who leaves could sign in again. Microsoft has no
        /// button any more, so alone it lets nobody back in.
        var hasWayBack: Bool {
            func connected(_ provider: Provider) -> Bool {
                methods.contains { $0.provider == provider && $0.connected }
            }
            return !connected(.microsoft) || connected(.google) || connected(.apple) || passkeys > 0
        }

        init(methods: [Method], passkeys: Int = 0, signedInRecently: Bool) {
            self.methods = methods
            self.passkeys = passkeys
            self.signedInRecently = signedInRecently
        }

        /// A provider this build has no name for is left out: there is no
        /// button the app could draw for it, and it must not hide the others.
        init(from decoder: any Decoder) throws {
            struct Row: Decodable {
                let provider: String
                let connected: Bool
                let canDisconnect: Bool
                let connectableInApp: Bool
            }
            let c = try decoder.container(keyedBy: CodingKeys.self)
            methods = try c.decode([Row].self, forKey: .methods).compactMap { row in
                Provider(rawValue: row.provider).map {
                    Method(provider: $0, connected: row.connected, canDisconnect: row.canDisconnect,
                           connectableInApp: row.connectableInApp)
                }
            }
            passkeys = try c.decode(Int.self, forKey: .passkeys)
            signedInRecently = try c.decode(Bool.self, forKey: .signedInRecently)
        }

        private enum CodingKeys: String, CodingKey { case methods, passkeys, signedInRecently }
    }

    // MARK: Connecting

    struct Start: Encodable, Equatable, Sendable {
        let provider: Provider
        var client = "app"
        /// Google only: where its browser sheet returns to. Left out for
        /// Apple, whose sheet returns to the app by itself.
        let redirectUri: String?

        init(_ provider: Provider) {
            self.provider = provider
            redirectUri = provider == .google ? Config.redirectURI : nil
        }
    }

    /// What the phone does next. The nonce is the SERVER's, unlike a
    /// sign-in's (`AppleSignIn.makeNonce`): it is what ties Apple's answer to
    /// this attempt.
    enum Started: Decodable, Equatable, Sendable {
        case appleSheet(attemptId: String, nonce: String)
        case browser(URL)

        private enum CodingKeys: String, CodingKey { case kind, attemptId, nonce, launchUrl }

        init(from decoder: any Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            switch try c.decode(String.self, forKey: .kind) {
            case "app_apple":
                self = .appleSheet(attemptId: try c.decode(String.self, forKey: .attemptId),
                                   nonce: try c.decode(String.self, forKey: .nonce))
            case "app_browser":
                let url = try c.decode(URL.self, forKey: .launchUrl)
                guard url.scheme == "https" else {
                    throw DecodingError.dataCorruptedError(forKey: .launchUrl, in: c, debugDescription: "not https")
                }
                self = .browser(url)
            default:
                throw DecodingError.dataCorruptedError(forKey: .kind, in: c, debugDescription: "not for this app")
            }
        }
    }

    struct AppleAnswer: Encodable, Equatable, Sendable {
        let attemptId: String
        /// RAW, as the server gave it; Apple was given its hash.
        let nonce: String
        let identityToken: String
    }

    struct Code: Decodable, Equatable, Sendable { let code: String }

    struct Completion: Encodable, Equatable, Sendable {
        let code: String
        /// The person's own yes to taking the sign-in from their empty other
        /// account, sent with the SAME code.
        let move: Bool
    }

    struct Completed: Decodable, Equatable, Sendable {
        enum Outcome: String, Decodable, Sendable {
            case connected, moved
            case alreadyConnected = "already_connected"
        }
        let outcome: Outcome
        /// With `moved`: when the emptied account is erased.
        let otherAccountErasesAt: Date?
    }

    /// What Google's sheet came back with. `connect_*`, so it can never be
    /// taken for the `code` of a sign-in, which returns to the same address.
    enum Callback: Equatable, Sendable {
        case code(String)
        case refused(String)

        init(_ url: URL) {
            let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
            func value(_ name: String) -> String? { items.first { $0.name == name }?.value }
            if let code = value("connect_code"), !code.isEmpty {
                self = .code(code)
                return
            }
            switch value("connect_error") {
            case "cancelled": self = .refused(SignInMethodsText.cancelled)
            case "expired": self = .refused(SignInMethodsText.expired)
            default: self = .refused(SignInMethodsText.failed)
            }
        }
    }

    // MARK: Requests

    static func list() async throws -> Methods {
        let data = try await APIClient.shared.data(for: listPath)
        return try await APIClient.shared.decode(data, as: Methods.self)
    }

    /// The person's own acts from here on: never from tests, CI or A11yShots.
    static func start(_ provider: Provider) async throws -> Started {
        let data = try await APIClient.shared.postReturningData(connectPath, body: Start(provider), idempotencyKey: nil)
        return try await APIClient.shared.decode(data, as: Started.self)
    }

    static func answer(_ answer: AppleAnswer) async throws -> String {
        let data = try await APIClient.shared.postReturningData(answerApplePath, body: answer, idempotencyKey: nil)
        return try await APIClient.shared.decode(data, as: Code.self).code
    }

    static func complete(_ code: String, move: Bool) async throws -> Completed {
        let data = try await APIClient.shared.postReturningData(
            completePath, body: Completion(code: code, move: move), idempotencyKey: nil)
        return try await APIClient.shared.decode(data, as: Completed.self)
    }

    static func remove(_ provider: Provider) async throws {
        _ = try await APIClient.shared.deleteReturningData(removePath(provider.rawValue))
    }
}
