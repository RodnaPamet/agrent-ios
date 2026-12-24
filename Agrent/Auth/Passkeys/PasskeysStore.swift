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
    /// What the server asks for before a new passkey.
    private(set) var addProof = PasskeyAPI.AddProof.nothing
    /// The server refused a change for want of a recent sign-in (agri-saas
    /// #3872 asks one for removing as well as for adding). Stays until they
    /// have signed in again, which builds this store anew.
    private(set) var mustSignIn = false
    /// «Добави passkey» was tapped and the password is being asked for.
    private(set) var askingForPassword = false

    @ObservationIgnored private let read: @MainActor () async throws -> PasskeyAPI.List
    @ObservationIgnored private let create: @MainActor (String?) async throws -> Void
    @ObservationIgnored private let delete: @MainActor (String) async throws -> Void

    init(
        read: @escaping @MainActor () async throws -> PasskeyAPI.List = { try await PasskeysStore.list() },
        create: @escaping @MainActor (String?) async throws -> Void = {
            try await PasskeysStore.makeOne(currentPassword: $0)
        },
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
            let list = try await read()
            addProof = list.addProof ?? .nothing
            passkeys = .loaded(list.passkeys, .fresh)
        } catch {
            passkeys = .failed(UserMessage.text(for: error))
        }
    }

    /// «Добави passkey»: the password first when the account has one, else
    /// straight to the server.
    func startAdding() async {
        guard !busy else { return }
        failure = nil
        if addProof == .password {
            askingForPassword = true
        } else {
            await add(password: nil)
        }
    }

    func stopAskingForPassword() {
        askingForPassword = false
        failure = nil
    }

    /// Closing the system sheet is the person changing their mind: no word.
    ///
    /// `password` is passed through and never kept: not in this object, not
    /// on disk, not in a log.
    func add(password: String?) async {
        guard !busy else { return }
        busy = true
        failure = nil
        defer { busy = false }
        do {
            try await create(password)
            askingForPassword = false
            AccessibilityNotification.Announcement(PasskeyText.added).post()
            await load()
        } catch PasskeyCeremony.Failure.cancelled {
            askingForPassword = false
        } catch {
            refused(error)
        }
    }

    /// The server's own refusals of the first step say what to do, and lead
    /// there even when the list was read before the account changed. Anything
    /// else is «не беше добавен», and the step starts again.
    private func refused(_ error: Error) {
        var said = PasskeyText.addFailed
        var stillAsking = false
        // «Влезте отново» stands on the page itself, where the button was, so
        // it is not said a second time as a failure.
        var onThePage = false
        if case APIClient.APIError.http(let status, let code, _, _, _) = error {
            switch code {
            case PasskeyAPI.Refusal.passwordRequired, PasskeyAPI.Refusal.passwordIncorrect:
                addProof = .password
                stillAsking = true
                said = UserMessage.text(for: error)
            case PasskeyAPI.Refusal.recentSignInRequired:
                addProof = .signInAgain
                mustSignIn = true
                said = UserMessage.text(for: error)
                onThePage = true
            default:
                // Too many tries: the password step stays, for later.
                if status == 429 {
                    stillAsking = askingForPassword
                    said = UserMessage.text(for: error)
                } else if case .said(let reason) = SignInChangeRefusal(error, fallback: said) {
                    said = reason
                }
            }
        }
        askingForPassword = stillAsking
        failure = onThePage ? nil : said
        AccessibilityNotification.Announcement(said).post()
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
            // The server's reason where it names one: the last way in, or a
            // sign-in that is no longer recent, which «Опитайте отново» would
            // never get past.
            switch SignInChangeRefusal(error, fallback: PasskeyText.removeFailed) {
            case .signInAgain:
                mustSignIn = true
                AccessibilityNotification.Announcement(SignInMethodsText.recentNeeded).post()
            case .said(let text):
                failure = text
                AccessibilityNotification.Announcement(text).post()
            }
        }
    }

    // MARK: The server and iOS

    static func list() async throws -> PasskeyAPI.List {
        let data = try await APIClient.shared.data(for: PasskeyAPI.listPath)
        return try await APIClient.shared.decode(data, as: PasskeyAPI.List.self)
    }

    /// The challenge, iOS's sheet, and the new passkey sent back to be kept.
    static func makeOne(currentPassword: String?) async throws {
        let data = try await APIClient.shared.postReturningData(
            PasskeyAPI.addOptionsPath, body: PasskeyAPI.AddStart(currentPassword: currentPassword),
            idempotencyKey: nil)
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
