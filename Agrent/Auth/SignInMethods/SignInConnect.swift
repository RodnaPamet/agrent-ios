import AuthenticationServices
import UIKit

/// From «Свържете Google» or «Свържете Apple» to the one-time code: the
/// server's attempt, the provider's own sheet, and its answer (agri-saas
/// #3872). Attaches nothing; `SignInMethodsStore` spends the code.
@MainActor
enum SignInConnect {
    enum Failure: Error, Equatable {
        /// The person closed the sheet. Nothing to say about it.
        case cancelled
        /// The provider's half did not work, in words for the person.
        case said(String)
    }

    static func code(from provider: SignInMethodsAPI.Provider) async throws -> String {
        switch try await SignInMethodsAPI.start(provider) {
        case .browser(let url):
            let callback: URL
            do {
                callback = try await ConnectBrowser().open(url)
            } catch let error as ASWebAuthenticationSessionError where error.code == .canceledLogin {
                throw Failure.cancelled
            }
            switch SignInMethodsAPI.Callback(callback) {
            case .code(let code): return code
            case .refused(let text): throw Failure.said(text)
            }
        case .appleSheet(let attemptId, let nonce):
            let token = try await appleToken(nonce: nonce)
            return try await SignInMethodsAPI.answer(.init(attemptId: attemptId, nonce: nonce, identityToken: token))
        }
    }

    /// Apple's own sheet, with no scopes: the account has its address already.
    private static func appleToken(nonce: String) async throws -> String {
        let request = ASAuthorizationAppleIDProvider().createRequest()
        request.nonce = AppleSignIn.hashed(nonce)
        let authorization: ASAuthorization
        do {
            // The passkey's wrapper around the system sheet: it runs any
            // authorization request, and tells a closed sheet from a refusal.
            authorization = try await PasskeyCeremony().run(request)
        } catch PasskeyCeremony.Failure.cancelled {
            throw Failure.cancelled
        } catch {
            throw Failure.said(AppleSignIn.Text.unavailableHere)
        }
        guard let credential = authorization.credential as? ASAuthorizationAppleIDCredential,
              let data = credential.identityToken, let token = String(data: data, encoding: .utf8)
        else { throw Failure.said(SignInMethodsText.failed) }
        return token
    }
}

/// Google's page in the system browser sheet.
@MainActor
private final class ConnectBrowser: NSObject, ASWebAuthenticationPresentationContextProviding {
    /// Held until it answers, as sign-in's is.
    private var session: ASWebAuthenticationSession?

    func open(_ url: URL) async throws -> URL {
        try await withCheckedThrowingContinuation { cont in
            let s = ASWebAuthenticationSession(url: url, callbackURLScheme: Config.redirectScheme) { callback, error in
                if let error { cont.resume(throwing: error) }
                else if let callback { cont.resume(returning: callback) }
                else { cont.resume(throwing: URLError(.badServerResponse)) }
            }
            s.presentationContextProvider = self
            // Its own cookie jar, as sign-in's (#379): the Google account is
            // the one chosen here, not whichever one Safari has open.
            s.prefersEphemeralWebBrowserSession = true
            session = s
            s.start()
        }
    }

    nonisolated func presentationAnchor(for _: ASWebAuthenticationSession) -> ASPresentationAnchor {
        MainActor.assumeIsolated {
            UIApplication.shared.connectedScenes
                .compactMap { $0 as? UIWindowScene }
                .flatMap(\.windows)
                .first { $0.isKeyWindow } ?? ASPresentationAnchor()
        }
    }
}
