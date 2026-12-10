import AuthenticationServices
import UIKit

/// The system passkey sheet as one `async` call (agri-saas #3478, owner
/// 2026-12-10): sign in with a passkey, or add one. Face ID or the device
/// PIN is asked by iOS itself; the server requires it (user verification),
/// which is why a passkey counts as the second factor.
///
/// One ceremony per object, kept alive by its own `await`.
@MainActor
final class PasskeyCeremony: NSObject {
    enum Failure: Error, Equatable {
        /// The person closed the sheet. Not an error to say anything about.
        case cancelled
        /// No passkey for this host on this device, or iOS refused.
        case refused
    }

    private var continuation: CheckedContinuation<ASAuthorization, Error>?
    /// Held until it answers: its delegate is weak, and a controller nothing
    /// holds can go away with the sheet still up.
    private var controller: ASAuthorizationController?

    /// Runs `request` and returns iOS's answer.
    func run(_ request: ASAuthorizationRequest) async throws -> ASAuthorization {
        try await withCheckedThrowingContinuation { continuation in
            self.continuation = continuation
            let controller = ASAuthorizationController(authorizationRequests: [request])
            controller.delegate = self
            controller.presentationContextProvider = self
            self.controller = controller
            controller.performRequests()
        }
    }

    private func finish(_ result: Result<ASAuthorization, Error>) {
        continuation?.resume(with: result)
        continuation = nil
        controller = nil
    }
}

extension PasskeyCeremony: ASAuthorizationControllerDelegate {
    nonisolated func authorizationController(controller _: ASAuthorizationController,
                                             didCompleteWithAuthorization authorization: ASAuthorization) {
        MainActor.assumeIsolated { finish(.success(authorization)) }
    }

    nonisolated func authorizationController(controller _: ASAuthorizationController,
                                             didCompleteWithError error: Error) {
        let cancelled = (error as? ASAuthorizationError)?.code == .canceled
        MainActor.assumeIsolated { finish(.failure(cancelled ? Failure.cancelled : Failure.refused)) }
    }
}

extension PasskeyCeremony: ASAuthorizationControllerPresentationContextProviding {
    nonisolated func presentationAnchor(for _: ASAuthorizationController) -> ASPresentationAnchor {
        MainActor.assumeIsolated {
            UIApplication.shared.connectedScenes
                .compactMap { $0 as? UIWindowScene }
                .flatMap(\.windows)
                .first { $0.isKeyWindow } ?? ASPresentationAnchor()
        }
    }
}
