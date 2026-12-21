import Foundation
import Observation
import SwiftUI

/// The minimum age is 18, by DECLARATION (agri-saas OD33, 2026-12-21).
///
/// No date of birth is asked. A person ticks «Потвърждавам, че съм навършил
/// 18 години», and the server records WHEN (`User.ageConfirmedAt`). Three
/// places ask:
///
/// - the terms screen, which every first sign-in meets — the acceptance
///   carries the declaration (`TermsAPI.Accept.ageConfirmed`);
/// - the farm wizard, for a person who has not declared yet;
/// - the age screen (`AgeConfirmationView`), for an account made before the
///   rule, which the server holds with `403 AGE_CONFIRMATION_REQUIRED` while
///   its runtime flag `auth.age-confirmation` asks. Off by default, so most
///   sessions never see it.
enum AgeConfirmationAPI {
    /// Under `/api/auth/`, which every hold lets through.
    static let path = "/api/auth/confirm-age"

    /// Literally `true`: the server checks identity, not truthiness.
    struct Confirm: Encodable, Equatable, Sendable {
        let ageConfirmed: Bool

        init() { ageConfirmed = true }
    }

    struct Confirmed: Decodable, Equatable, Sendable {
        let ok: Bool
    }

    /// RECORDS A DECLARATION — a write. Nothing in development, CI or
    /// A11yShots sends it: under the UI-test seam every write is a 501 that
    /// never leaves the process, and the first real one is the person's tap.
    /// Idempotent on the server: a second declaration keeps the first date.
    static func confirm() async throws -> Confirmed {
        try await APIClient.shared.post(path, body: Confirm(), as: Confirmed.self)
    }
}

/// The age screen's state.
@Observable
@MainActor
final class AgeConfirmationStore {
    var declared = false
    private(set) var sending = false
    /// Why the last «Продължи» did not land, said under the button.
    private(set) var failure: String?

    @ObservationIgnored private let send: @MainActor () async throws -> AgeConfirmationAPI.Confirmed

    init(send: @escaping @MainActor () async throws -> AgeConfirmationAPI.Confirmed = {
        try await AgeConfirmationAPI.confirm()
    }) {
        self.send = send
    }

    var canSend: Bool { declared && !sending }

    /// Send the declaration. Returns whether it landed; `sending` stays true
    /// on success, as the terms screen's does, while the app moves on.
    @discardableResult
    func confirm() async -> Bool {
        guard canSend else { return false }
        sending = true
        failure = nil
        do {
            _ = try await send()
            return true
        } catch {
            sending = false
            failure = UserMessage.text(for: error)
            return false
        }
    }
}

enum AgeText {
    /// The web's own sentence (agri-saas `common.ageDeclarationLabel`).
    static let declaration = "Потвърждавам, че съм навършил 18 години"
    static let title = "Потвърждение на възрастта"
    static let lead = "Agrent е за пълнолетни. Потвърдете, че сте навършили 18 години, за да продължите."
    static let send = "Продължи"
    static let sending = "Записване на потвърждението"
}

/// The one way the declaration is drawn, wherever it is asked.
struct AgeDeclarationToggle: View {
    @Binding var isOn: Bool

    var body: some View {
        Toggle(isOn: $isOn) {
            Text(AgeText.declaration)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityInputLabels(A11y.spokenNames("Навършил съм 18 години", "I am 18 or older"))
    }
}
