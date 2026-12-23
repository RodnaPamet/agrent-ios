import Foundation

/// Why the server refused to change HOW a person signs in, sorted by what the
/// person can do about it (agri-saas #3872). One sorting for a passkey and for
/// Google and Apple, so the same refusal reads the same on both pages.
///
/// The one that needs more than a sentence is `RECENT_SIGN_IN_REQUIRED`: the
/// server takes such a change only from a session opened in the last 15
/// minutes. A token refresh keeps the session, so nothing the app can do on
/// its own helps, and «Опитайте отново» would be wrong every time. The page
/// offers the way out instead (`SignInAgainSection`).
enum SignInChangeRefusal: Equatable {
    case signInAgain
    case said(String)

    /// `fallback` is the page's own sentence, for a refusal nobody has named.
    init(_ error: Error, fallback: String? = nil) {
        guard case APIClient.APIError.http(let status, let code, _, _, _) = error else {
            self = .said(fallback ?? UserMessage.text(for: error))
            return
        }
        switch (status, code) {
        case (403, "RECENT_SIGN_IN_REQUIRED"):
            self = .signInAgain
        case (403, "MFA_REQUIRED"):
            // These routes belong to no farm and the server does not say which
            // one is waiting, so the table's «въведете кода» would ask for a
            // code nobody is prompting for. Opening the farm does prompt.
            self = .said(SignInMethodsText.farmWantsCode)
        default:
            self = .said(UserMessage.named(error) ?? fallback ?? UserMessage.text(for: error))
        }
    }
}
