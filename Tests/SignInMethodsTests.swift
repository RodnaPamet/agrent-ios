import XCTest
@testable import Agrent

/// Google and Apple on an account that exists (agri-saas #3872): what is sent,
/// what is read, and what the page says. Nothing here opens a sheet or sends a
/// request; the store's four steps are handed in.
@MainActor
final class SignInMethodsTests: XCTestCase {
    private typealias API = SignInMethodsAPI

    // MARK: The wire

    func testTheListDecodesAndAnUnknownProviderHidesNothing() throws {
        let json = #"""
        {"methods":[
          {"provider":"google","connected":true,"canDisconnect":false,"connectableOnWeb":false,"connectableInApp":false},
          {"provider":"apple","connected":false,"canDisconnect":false,"connectableOnWeb":true,"connectableInApp":true},
          {"provider":"later","connected":true,"canDisconnect":true,"connectableOnWeb":false,"connectableInApp":false},
          {"provider":"microsoft-entra-id","connected":true,"canDisconnect":true,"connectableOnWeb":false,"connectableInApp":false}
        ],"passkeys":0,"signedInRecently":false}
        """#
        let list = try JSONDecoder().decode(API.Methods.self, from: Data(json.utf8))
        XCTAssertEqual(list.methods.map(\.provider), [.google, .apple, .microsoft])
        XCTAssertFalse(list.signedInRecently)
        XCTAssertEqual(list.passkeys, 0)
        XCTAssertEqual(list.methods.map(SignInMethodsText.standing),
                       ["Това е единственият Ви начин за вход.", "Не е свързан", "Свързан"])
    }

    /// Microsoft has no button any more, so «Изход» would lock such a person
    /// out of the account for good.
    func testAnAccountWithOnlyMicrosoftHasNoWayBack() throws {
        func way(_ connected: [API.Provider], passkeys: Int = 0) -> Bool {
            API.Methods(methods: [.google, .apple, .microsoft].map {
                .init(provider: $0, connected: connected.contains($0), canDisconnect: false, connectableInApp: false)
            }, passkeys: passkeys, signedInRecently: false).hasWayBack
        }
        XCTAssertFalse(way([.microsoft]))
        XCTAssertTrue(way([.microsoft], passkeys: 1))
        XCTAssertTrue(way([.microsoft, .google]))
        XCTAssertTrue(way([.microsoft, .apple]))
        XCTAssertTrue(way([.google]))
        XCTAssertTrue(way([]), "came in some other way, which this list does not name")

        let section = SignOutHygieneTests.code(try read("Agrent/Auth/SignInMethods/SignInAgainSection.swift"))
        XCTAssertNotNil(section.range(of: #"if hasWayBack \{\s*Button \{\s*confirmingSignOut = true"#,
                                      options: .regularExpression), "«Изход» is offered to somebody it locks out")
        XCTAssertEqual(section.components(separatedBy: "confirmingSignOut = true").count - 1, 1)
        for page in ["Agrent/Auth/SignInMethods/SignInMethodsView.swift", "Agrent/Auth/Passkeys/PasskeysView.swift"] {
            XCTAssertTrue(try read(page).contains("SignInAgainSection(hasWayBack: "), page)
        }
    }

    func testOnlyGoogleNamesAWayBack() throws {
        func sent(_ provider: API.Provider) throws -> [String: String]? {
            try JSONSerialization.jsonObject(with: JSONEncoder().encode(API.Start(provider))) as? [String: String]
        }
        XCTAssertEqual(try sent(.google), ["provider": "google", "client": "app", "redirectUri": Config.redirectURI])
        XCTAssertEqual(try sent(.apple), ["provider": "apple", "client": "app"])
    }

    func testTheNextStepIsReadByItsKind() throws {
        func started(_ json: String) throws -> API.Started {
            try JSONDecoder().decode(API.Started.self, from: Data(json.utf8))
        }
        XCTAssertEqual(try started(#"{"kind":"app_apple","attemptId":"a1","nonce":"n1","expiresAt":"2026-12-23T10:00:00.000Z"}"#),
                       .appleSheet(attemptId: "a1", nonce: "n1"))
        let launch = "https://app.agrent.bg/api/auth/connect/launch?ticket=synthetic"
        XCTAssertEqual(try started(#"{"kind":"app_browser","launchUrl":"\#(launch)","expiresAt":"2026-12-23T10:00:00.000Z"}"#),
                       .browser(try XCTUnwrap(URL(string: launch))))
        XCTAssertThrowsError(try started(#"{"kind":"web","authorizeUrl":"https://example.com"}"#), "the web's own step")
        XCTAssertThrowsError(try started(#"{"kind":"app_browser","launchUrl":"http://example.com"}"#), "not https")
    }

    /// Google comes back to the address a sign-in does, so a sign-in's `code`
    /// must not be read as this one's.
    func testGooglesReturnIsReadByItsOwnNames() throws {
        func back(_ query: String) throws -> API.Callback {
            API.Callback(try XCTUnwrap(URL(string: "\(Config.redirectURI)?\(query)")))
        }
        XCTAssertEqual(try back("connect_code=c1&connect_provider=google"), .code("c1"))
        XCTAssertEqual(try back("connect_error=cancelled"), .refused(SignInMethodsText.cancelled))
        XCTAssertEqual(try back("connect_error=expired"), .refused(SignInMethodsText.expired))
        XCTAssertEqual(try back("connect_error=failed"), .refused(SignInMethodsText.failed))
        XCTAssertEqual(try back("code=c1"), .refused(SignInMethodsText.failed))
        XCTAssertEqual(try back("connect_code="), .refused(SignInMethodsText.failed))
    }

    /// Apple gets the HASH of the server's nonce and the server gets the raw
    /// one. Read from the source: the sheet's answer has no public initialiser.
    func testAppleIsGivenTheHashOfTheServersNonce() throws {
        let source = SignOutHygieneTests.code(try read("Agrent/Auth/SignInMethods/SignInConnect.swift"))
        XCTAssertTrue(source.contains("ASAuthorizationAppleIDProvider().createRequest()"), "positive control")
        XCTAssertTrue(source.contains("request.nonce = AppleSignIn.hashed(nonce)"))
        XCTAssertTrue(source.contains("nonce: nonce, identityToken: token"))
        XCTAssertFalse(source.contains("makeNonce"), "the nonce is the server's here")
        XCTAssertFalse(source.contains("requestedScopes"), "no address is needed")
    }

    // MARK: The page

    /// What the store asked for, in order.
    private final class Asked { var calls: [String] = [] }

    private func list(recent: Bool = true) -> API.Methods {
        API.Methods(methods: [
            .init(provider: .google, connected: true, canDisconnect: false, connectableInApp: false),
            .init(provider: .apple, connected: false, canDisconnect: false, connectableInApp: true),
        ], signedInRecently: recent)
    }

    private func refusal(_ status: Int, _ code: String) -> Error {
        APIClient.APIError.http(status: status, code: code, message: nil)
    }

    private func store(
        _ asked: Asked, recent: Bool = true, begin: Error? = nil,
        complete: @escaping @MainActor (Bool, Int) throws -> API.Completed = { _, _ in
            .init(outcome: .connected, otherAccountErasesAt: nil)
        },
        delete: Error? = nil
    ) -> SignInMethodsStore {
        SignInMethodsStore(
            read: { [self] in asked.calls.append("read"); return list(recent: recent) },
            begin: { provider in
                asked.calls.append("begin \(provider.rawValue)")
                if let begin { throw begin }
                return "c1"
            },
            complete: { code, move in
                asked.calls.append("complete \(code)\(move ? " move" : "")")
                return try complete(move, asked.calls.filter { $0.hasPrefix("complete") }.count)
            },
            delete: { provider in
                asked.calls.append("delete \(provider.rawValue)")
                if let delete { throw delete }
            })
    }

    func testConnectingSpendsTheCodeAndReadsTheListAgain() async {
        let asked = Asked()
        let store = self.store(asked)
        await store.connect(.apple)
        XCTAssertEqual(asked.calls, ["begin apple", "complete c1", "read"])
        XCTAssertEqual(store.notice, SignInMethodsStore.Notice(text: "Apple е свързан. Вече можете да влизате и с него.", good: true))
        XCTAssertNil(store.busy)
    }

    func testClosingTheSheetSaysNothingAndSpendsNothing() async {
        let asked = Asked()
        let store = self.store(asked, begin: SignInConnect.Failure.cancelled)
        await store.connect(.google)
        XCTAssertEqual(asked.calls, ["begin google"])
        XCTAssertNil(store.notice)
    }

    /// An empty second account: asked first, moved with the SAME code, and
    /// only on a yes.
    func testAnEmptySecondAccountIsMovedOnlyOnAYes() async throws {
        let asked = Asked()
        let erases = Date(timeIntervalSince1970: 1_800_000_000)
        let empty = refusal(409, "IDENTITY_ON_EMPTY_ACCOUNT")
        let store = self.store(asked, complete: { move, _ in
            guard move else { throw empty }
            return .init(outcome: .moved, otherAccountErasesAt: erases)
        })
        await store.connect(.apple)
        XCTAssertEqual(asked.calls, ["begin apple", "complete c1"], "nothing moved unasked")
        XCTAssertNil(store.notice, "a question, not a failure")
        let question = try XCTUnwrap(store.moving)

        // The alert takes its own question down before its button's work runs.
        store.moving = nil
        await store.move(question)
        XCTAssertEqual(asked.calls, ["begin apple", "complete c1", "complete c1 move", "read"])
        XCTAssertEqual(store.notice?.good, true)
        XCTAssertEqual(store.notice?.text.hasSuffix(BgDate.fullEndingSentence(erases)), true, "says when the empty one goes")
        XCTAssertEqual(store.notice?.text.contains(".."), false, "the year's «г.» is the full stop")
    }

    func testAnAccountInUseOrAwaitedIsRefusedWithWhatToDo() async {
        for (code, says) in [("IDENTITY_ON_ACTIVE_ACCOUNT", "не можем да ги обединим"),
                             ("IDENTITY_HAS_INVITATION", "да я оттегли")] {
            let asked = Asked()
            let refused = refusal(409, code)
            let store = self.store(asked, complete: { _, _ in throw refused })
            await store.connect(.apple)
            XCTAssertNil(store.moving, code)
            XCTAssertEqual(store.notice?.good, false, code)
            XCTAssertEqual(store.notice?.text.contains(says), true, code)
        }
    }

    /// The server may have connected it and only the answer been lost: the
    /// same code is sent once more, and once only.
    func testALostAnswerIsAskedForOnceMore() async {
        let asked = Asked()
        let back = store(asked, complete: { _, attempt in
            if attempt == 1 { throw URLError(.networkConnectionLost) }
            return .init(outcome: .alreadyConnected, otherAccountErasesAt: nil)
        })
        await back.connect(.apple)
        XCTAssertEqual(asked.calls, ["begin apple", "complete c1", "complete c1", "read"])
        XCTAssertEqual(back.notice, SignInMethodsStore.Notice(text: "Apple вече е свързан с този профил.", good: true))

        let gone = Asked()
        let offline = store(gone, complete: { _, _ in throw URLError(.networkConnectionLost) })
        await offline.connect(.apple)
        XCTAssertEqual(gone.calls.filter { $0 == "complete c1" }.count, 2)
        XCTAssertEqual(offline.notice?.good, false)
        XCTAssertEqual(offline.notice?.text.contains("Нищо не е променено"), false, "a claim nobody can make here")
    }

    /// The list says it up front, and a refusal says it when the fifteen
    /// minutes ran out meanwhile. Either way nothing more is sent.
    func testAnOldSessionIsAskedToSignInAgain() async {
        let asked = Asked()
        let old = store(asked, recent: false)
        await old.load()
        XCTAssertTrue(old.mustSignIn)
        await old.connect(.apple)
        await old.remove(.google)
        XCTAssertEqual(asked.calls, ["read"])

        let late = store(Asked(), begin: refusal(403, "RECENT_SIGN_IN_REQUIRED"))
        await late.load()
        XCTAssertFalse(late.mustSignIn, "positive control")
        await late.connect(.apple)
        XCTAssertTrue(late.mustSignIn)
        XCTAssertNil(late.notice)
    }

    func testRemovingSaysTheOtherDevicesAreOut() async {
        let asked = Asked()
        let store = self.store(asked)
        await store.remove(.google)
        XCTAssertEqual(asked.calls, ["delete google", "read"])
        XCTAssertEqual(store.notice, SignInMethodsStore.Notice(text: "Google е премахнат. Другите Ви устройства излязоха от профила.", good: true))

        let last = self.store(Asked(), delete: refusal(409, "LAST_SIGN_IN_METHOD"))
        await last.remove(.google)
        XCTAssertEqual(last.notice, SignInMethodsStore.Notice(text: "Това е единственият Ви начин за вход. Първо добавете друг.", good: false))
    }

    /// Every refusal these routes document has a sentence of its own here.
    func testEveryDocumentedRefusalIsNamed() {
        for code in ["RECENT_SIGN_IN_REQUIRED", "ADDRESS_NOT_PROVEN", "SIGN_IN_METHOD_UNAVAILABLE",
                     "REDIRECT_URI_NOT_ALLOWED", "CONNECT_REQUEST_INVALID", "CONNECT_ATTEMPT_INVALID",
                     "PROVIDER_ANSWER_INVALID", "PROVIDER_ALREADY_CONNECTED", "CONNECT_CONFLICT",
                     "IDENTITY_NOT_MOVABLE", "IDENTITY_HAS_INVITATION", "IDENTITY_ON_ACTIVE_ACCOUNT",
                     "IDENTITY_ON_EMPTY_ACCOUNT", "LAST_SIGN_IN_METHOD", "SIGN_IN_METHOD_NOT_FOUND",
                     "SSO_SESSION_NOT_ALLOWED"] {
            XCTAssertNotNil(UserMessage.bulgarian[code], code)
        }
        XCTAssertNil(UserMessage.named(refusal(500, "INTERNAL")), "positive control: an unnamed one")
        XCTAssertNotNil(UserMessage.named(refusal(429, "RATE_LIMITED")))
    }

    private func read(_ path: String) throws -> String {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        return try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
    }
}
