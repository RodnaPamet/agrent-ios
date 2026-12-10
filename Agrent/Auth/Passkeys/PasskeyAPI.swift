import AuthenticationServices
import Foundation

/// The server half of passkeys (agri-saas #3478): where to ask, what comes
/// back, and the WebAuthn JSON the server's SimpleWebAuthn reads.
///
/// Owner rulings 2026-12-10: phone and web; existing accounts only (a passkey
/// is added from «Профил» after signing in the usual way); a passkey sign-in
/// counts as the second factor. The word is «passkey» — «ключ за достъп» is
/// the AGR license key.
enum PasskeyAPI {
    static let signInOptionsPath = "/api/auth/passkey/options"
    static let signInPath = "/api/auth/native/passkey"
    static let listPath = "/api/account/passkeys"
    static let addOptionsPath = "/api/account/passkeys/options"
    static func removePath(_ id: String) -> String { "/api/account/passkeys/\(URLEscape.segment(id))" }

    // MARK: Options

    struct SignInOptions: Decodable, Equatable, Sendable {
        let challengeId: String
        let options: Request

        struct Request: Decodable, Equatable, Sendable {
            let challenge: String
            let rpId: String
        }
    }

    struct AddOptions: Decodable, Equatable, Sendable {
        let challengeId: String
        let options: Creation

        struct Creation: Decodable, Equatable, Sendable {
            let challenge: String
            let rp: RelyingParty
            let user: User

            struct RelyingParty: Decodable, Equatable, Sendable { let id: String }
            struct User: Decodable, Equatable, Sendable { let id: String; let name: String }
        }
    }

    // MARK: What the server reads back

    /// `AuthenticationResponseJSON` / `RegistrationResponseJSON`, base64url
    /// throughout, as `@simplewebauthn/browser` would send it.
    struct Credential: Encodable, Equatable, Sendable {
        let id: String
        let rawId: String
        var type = "public-key"
        let response: [String: Field]
        var clientExtensionResults: [String: String] = [:]
        var authenticatorAttachment = "platform"

        enum Field: Encodable, Equatable, Sendable {
            case text(String)
            case list([String])

            func encode(to encoder: Encoder) throws {
                var c = encoder.singleValueContainer()
                switch self {
                case .text(let s): try c.encode(s)
                case .list(let l): try c.encode(l)
                }
            }
        }

        /// A sign-in: what iOS signed with the passkey.
        static func assertion(credentialID: Data, clientDataJSON: Data, authenticatorData: Data,
                              signature: Data, userID: Data?) -> Credential {
            let id = credentialID.base64URLEncodedString()
            var response: [String: Field] = [
                "clientDataJSON": .text(clientDataJSON.base64URLEncodedString()),
                "authenticatorData": .text(authenticatorData.base64URLEncodedString()),
                "signature": .text(signature.base64URLEncodedString()),
            ]
            if let userID { response["userHandle"] = .text(userID.base64URLEncodedString()) }
            return Credential(id: id, rawId: id, response: response)
        }

        /// A new passkey: what iOS made.
        static func registration(credentialID: Data, clientDataJSON: Data, attestationObject: Data) -> Credential {
            let id = credentialID.base64URLEncodedString()
            return Credential(id: id, rawId: id, response: [
                "clientDataJSON": .text(clientDataJSON.base64URLEncodedString()),
                "attestationObject": .text(attestationObject.base64URLEncodedString()),
                "transports": .list(["internal", "hybrid"]),
            ])
        }
    }

    struct SignIn: Encodable, Equatable, Sendable {
        let challengeId: String
        let response: Credential
    }

    struct Add: Encodable, Equatable, Sendable {
        let challengeId: String
        let response: Credential
        let name: String
    }

    // MARK: Listing

    struct Passkey: Decodable, Equatable, Sendable, Identifiable {
        let id: String
        let name: String?
        let createdAt: Date
        let lastUsedAt: Date?
    }

    struct List: Decodable, Sendable { let passkeys: [Passkey] }

    /// base64url → bytes, padding restored. Nil for anything else.
    static func bytes(base64URL text: String) -> Data? {
        var s = text.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        while s.count % 4 != 0 { s.append("=") }
        return Data(base64Encoded: s)
    }
}
