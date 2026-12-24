import Foundation
import Observation

/// «Вход с Google и Apple» behind «Профил» (agri-saas #3872).
@MainActor
@Observable
final class SignInMethodsStore {
    typealias Provider = SignInMethodsAPI.Provider

    struct Notice: Equatable, Sendable {
        let text: String
        let good: Bool
    }

    /// The identity opens another account, which is empty: moved here only if
    /// the person agrees, with the same code.
    struct Moving: Equatable, Sendable {
        let provider: Provider
        let code: String
    }

    private(set) var methods: LoadState<SignInMethodsAPI.Methods> = .loading
    /// The one being connected or removed; the rest wait for it.
    private(set) var busy: Provider?
    private(set) var notice: Notice?
    private(set) var mustSignIn = false
    /// The question on screen. Closing it without a yes sends nothing: the
    /// code is left to expire.
    var moving: Moving?

    @ObservationIgnored private let read: @MainActor () async throws -> SignInMethodsAPI.Methods
    @ObservationIgnored private let begin: @MainActor (Provider) async throws -> String
    @ObservationIgnored private let complete: @MainActor (String, Bool) async throws -> SignInMethodsAPI.Completed
    @ObservationIgnored private let delete: @MainActor (Provider) async throws -> Void

    init(
        read: @escaping @MainActor () async throws -> SignInMethodsAPI.Methods = { try await SignInMethodsAPI.list() },
        begin: @escaping @MainActor (Provider) async throws -> String = { try await SignInConnect.code(from: $0) },
        complete: @escaping @MainActor (String, Bool) async throws -> SignInMethodsAPI.Completed = {
            try await SignInMethodsAPI.complete($0, move: $1)
        },
        delete: @escaping @MainActor (Provider) async throws -> Void = { try await SignInMethodsAPI.remove($0) }
    ) {
        self.read = read
        self.begin = begin
        self.complete = complete
        self.delete = delete
    }

    func load() async {
        do {
            let answer = try await read()
            methods = .loaded(answer, .fresh)
            mustSignIn = !answer.signedInRecently
        } catch {
            methods = .failed(UserMessage.text(for: error))
        }
    }

    func connect(_ provider: Provider) async {
        guard busy == nil, !mustSignIn else { return }
        busy = provider
        notice = nil
        defer { busy = nil }
        do {
            let code = try await begin(provider)
            await finish(provider, code: code, move: false)
        } catch SignInConnect.Failure.cancelled {
            return
        } catch SignInConnect.Failure.said(let text) {
            notice = Notice(text: text, good: false)
        } catch {
            refused(error)
        }
    }

    /// The person's yes to moving the sign-in from the empty account.
    func move(_ asked: Moving) async {
        guard busy == nil else { return }
        busy = asked.provider
        notice = nil
        defer { busy = nil }
        await finish(asked.provider, code: asked.code, move: true)
    }

    func remove(_ provider: Provider) async {
        guard busy == nil, !mustSignIn else { return }
        busy = provider
        notice = nil
        defer { busy = nil }
        do {
            try await delete(provider)
            notice = Notice(text: SignInMethodsText.removed(provider), good: true)
        } catch {
            refused(error)
        }
        await load()
    }

    /// Spend the code, then read the list again whatever came back: it is the
    /// server's word on what is connected now.
    private func finish(_ provider: Provider, code: String, move: Bool) async {
        do {
            let done = try await completing(code, move: move)
            notice = Notice(text: SignInMethodsText.done(done, provider), good: true)
        } catch APIClient.APIError.http(409, "IDENTITY_ON_EMPTY_ACCOUNT"?, _, _, _) where !move {
            moving = Moving(provider: provider, code: code)
            return
        } catch {
            refused(error)
        }
        await load()
    }

    /// Once more after a lost connection. The server may have done it and only
    /// the answer been lost; the same code then answers `already_connected`,
    /// where giving up would say it failed about a change that was made.
    private func completing(_ code: String, move: Bool) async throws -> SignInMethodsAPI.Completed {
        do {
            return try await complete(code, move)
        } catch is URLError {
            return try await complete(code, move)
        }
    }

    private func refused(_ error: Error) {
        switch SignInChangeRefusal(error) {
        case .signInAgain: mustSignIn = true
        case .said(let text): notice = Notice(text: text, good: false)
        }
    }
}
