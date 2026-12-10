import AuthenticationServices
import Observation
import SwiftUI

/// The person's passkeys behind «Профил» → «Passkey» (agri-saas #3478).
@MainActor
@Observable
final class PasskeysStore {
    private(set) var passkeys: LoadState<[PasskeyAPI.Passkey]> = .loading
    private(set) var busy = false
    private(set) var failure: String?

    @ObservationIgnored private let read: @MainActor () async throws -> [PasskeyAPI.Passkey]
    @ObservationIgnored private let create: @MainActor () async throws -> Void
    @ObservationIgnored private let delete: @MainActor (String) async throws -> Void

    init(
        read: @escaping @MainActor () async throws -> [PasskeyAPI.Passkey] = { try await PasskeysStore.list() },
        create: @escaping @MainActor () async throws -> Void = { try await PasskeysStore.makeOne() },
        delete: @escaping @MainActor (String) async throws -> Void = {
            _ = try await APIClient.shared.deleteReturningData(PasskeyAPI.removePath($0))
        }
    ) {
        self.read = read
        self.create = create
        self.delete = delete
    }

    func load() async {
        do {
            passkeys = .loaded(try await read(), .fresh)
        } catch {
            passkeys = .failed(UserMessage.text(for: error))
        }
    }

    /// Closing the system sheet is the person changing their mind: no word.
    func add() async {
        guard !busy else { return }
        busy = true
        failure = nil
        defer { busy = false }
        do {
            try await create()
            AccessibilityNotification.Announcement(PasskeyText.added).post()
            await load()
        } catch PasskeyCeremony.Failure.cancelled {
            return
        } catch {
            failure = PasskeyText.addFailed
        }
    }

    /// Gone from the list once the server agrees, never before.
    func remove(_ id: String) async {
        guard !busy else { return }
        busy = true
        failure = nil
        defer { busy = false }
        do {
            try await delete(id)
            if case .loaded(let rows, let freshness) = passkeys {
                passkeys = .loaded(rows.filter { $0.id != id }, freshness)
            }
            AccessibilityNotification.Announcement(PasskeyText.removed).post()
        } catch {
            failure = PasskeyText.removeFailed
        }
    }

    // MARK: The server and iOS

    static func list() async throws -> [PasskeyAPI.Passkey] {
        let data = try await APIClient.shared.data(for: PasskeyAPI.listPath)
        return try await APIClient.shared.decode(data, as: PasskeyAPI.List.self).passkeys
    }

    /// The challenge, iOS's sheet, and the new passkey sent back to be kept.
    static func makeOne() async throws {
        let data = try await APIClient.shared.postReturningData(
            PasskeyAPI.addOptionsPath, body: [String: String](), idempotencyKey: nil)
        let options = try await APIClient.shared.decode(data, as: PasskeyAPI.AddOptions.self)
        guard let challenge = PasskeyAPI.bytes(base64URL: options.options.challenge),
              let userID = PasskeyAPI.bytes(base64URL: options.options.user.id)
        else { throw PasskeyCeremony.Failure.refused }
        let provider = ASAuthorizationPlatformPublicKeyCredentialProvider(relyingPartyIdentifier: options.options.rp.id)
        let request = provider.createCredentialRegistrationRequest(
            challenge: challenge, name: options.options.user.name, userID: userID)
        let authorization = try await PasskeyCeremony().run(request)
        guard let made = authorization.credential as? ASAuthorizationPlatformPublicKeyCredentialRegistration,
              let attestation = made.rawAttestationObject
        else { throw PasskeyCeremony.Failure.refused }
        _ = try await APIClient.shared.postReturningData(
            PasskeyAPI.listPath,
            body: PasskeyAPI.Add(
                challengeId: options.challengeId,
                response: .registration(credentialID: made.credentialID, clientDataJSON: made.rawClientDataJSON,
                                        attestationObject: attestation),
                name: UIDevice.current.model),
            idempotencyKey: nil)
    }
}
