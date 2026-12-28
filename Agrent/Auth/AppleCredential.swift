import AuthenticationServices
import SwiftUI

/// Agrent's «Вход с Apple» link, apart from the sign-in itself: ended with the
/// account (`deletionCode`), and noticed when somebody ended it.
///
/// The person ended Agrent's «Вход с Apple» in their Apple account — in iOS
/// Settings, on Apple's page, or because a deletion ended it — and the phone
/// signs out (agri-saas #3881).
///
/// ── Only a session this phone made WITH Apple ──
///
/// Apple answers for a user id, and the phone keeps one only when «Вход с
/// Apple» made the session (`Tokens.appleUser`). A Google or passkey session
/// has none, so nothing here can end it, although its account may have Apple
/// connected as well. A pair stored by a build from before this has none
/// either: it is left alone until the next sign-in.
///
/// ── Only «revoked» ──
///
/// Apple also answers «not found», which is what a phone with no Apple
/// account of its own says too, and an error, which says nothing. A person is
/// not signed out in a field on either.
///
/// ── Asked twice ──
///
/// Apple's notification reaches only an app that is running, and names nobody,
/// so it is a reason to ask and not an answer. The other reason is the app
/// coming to the front, which covers a link ended while the phone was in a
/// pocket. The question goes to iOS, never to our server.
enum AppleCredential {
    /// Whether Apple says the link for `user` was ended. False for every other
    /// answer, and for none.
    ///
    /// The completion is `@Sendable` because iOS calls it on a queue of its
    /// own: a closure that took the main actor from its surroundings would
    /// stop the app there.
    @MainActor
    static func isRevoked(_ user: String) async -> Bool {
        await withCheckedContinuation { continuation in
            ASAuthorizationAppleIDProvider().getCredentialState(forUserID: user) { @Sendable state, _ in
                continuation.resume(returning: state == .revoked)
            }
        }
    }

    /// Apple's sheet once more, for the one-use code the server ends the link
    /// with (agri-saas #3881). No scopes: nothing about the person is asked for.
    ///
    /// Nil when the person closes the sheet, when Apple refuses, and for an
    /// answer without a code. The deletion goes on in every case, so none of
    /// them is an error to show.
    @MainActor
    static func deletionCode() async -> String? {
        do {
            let authorization = try await PasskeyCeremony().run(ASAuthorizationAppleIDProvider().createRequest())
            guard let credential = authorization.credential as? ASAuthorizationAppleIDCredential,
                  let data = credential.authorizationCode else { return nil }
            return String(data: data, encoding: .utf8)
        } catch {
            Log.auth.info("no apple code for the deletion; it goes on without one")
            return nil
        }
    }

    /// Whose link to ask Apple about, or nil for nobody: a session made with
    /// Apple, in a state that has one. While the person's own deletion is on
    /// its way nobody is asked — the deletion may be what ends the link, and
    /// its own answer says so on the sign-in screen.
    static func asked(_ tokens: Tokens?, state: AuthClient.State, deleting: Bool) -> String? {
        guard !deleting else { return nil }
        switch state {
        case .signedIn, .termsPending, .accessKeyRequired, .ageConfirmationRequired, .deletionPending, .suspended:
            return tokens?.appleUser
        case .signedOut, .signingIn, .codeRequired, .failed:
            return nil
        }
    }

    /// On the sign-in screen: why the phone signed out. `codeSent` is a
    /// deletion of this session that went out with Apple's code and had no
    /// answer: then the server probably ended the link with it, and saying that
    /// the person did would hide that the account is on its way out.
    static func notice(codeSent: Bool) -> String {
        codeSent ? AccountDeletionText.sessionEnded : ended
    }

    static let ended = "Излязохте от профила си, защото «Вход с Apple» за Agrent е спрян във Вашия Apple акаунт. "
        + "Влезте отново."
}

/// Asks as the app opens and every time it comes back to the front.
struct AppleCredentialWatch: ViewModifier {
    let auth: AuthClient
    @Environment(\.scenePhase) private var scenePhase

    func body(content: Content) -> some View {
        content.onChange(of: scenePhase, initial: true) { _, phase in
            if phase == .active { Task { await auth.checkAppleCredential() } }
        }
    }
}
