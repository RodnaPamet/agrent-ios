import XCTest
@testable import Agrent

// agri-saas #3478 (owner, 2026-12-10): passkeys on the phone. The JSON the
// server's SimpleWebAuthn reads, and the «Passkey» page's rules. Synthetic
// bytes only.

@MainActor
final class PasskeyTests: XCTestCase {

    private func json(_ value: some Encodable) throws -> [String: Any] {
        try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(value)) as? [String: Any])
    }

    func testAnAssertionIsTheWebAuthnShapeInUnpaddedBase64URL() throws {
        let credential = PasskeyAPI.Credential.assertion(
            credentialID: Data([0xfb, 0xff, 0x01]), clientDataJSON: Data("{}".utf8),
            authenticatorData: Data([1, 2, 3, 4]), signature: Data([0xff, 0xfe]), userID: Data("u1".utf8))
        let body = try json(credential)
        XCTAssertEqual(body["id"] as? String, "-_8B")
        XCTAssertEqual(body["rawId"] as? String, "-_8B")
        XCTAssertEqual(body["type"] as? String, "public-key")
        let response = try XCTUnwrap(body["response"] as? [String: Any])
        XCTAssertEqual(Set(response.keys), ["clientDataJSON", "authenticatorData", "signature", "userHandle"])
        XCTAssertEqual(response["signature"] as? String, "__4")
        for value in response.values.compactMap({ $0 as? String }) {
            XCTAssertFalse(value.contains("=") || value.contains("+") || value.contains("/"), value)
        }
    }

    func testARegistrationCarriesTheAttestationAndTransports() throws {
        let body = try json(PasskeyAPI.Credential.registration(
            credentialID: Data([9]), clientDataJSON: Data("{}".utf8), attestationObject: Data([7, 7])))
        let response = try XCTUnwrap(body["response"] as? [String: Any])
        XCTAssertEqual(Set(response.keys), ["clientDataJSON", "attestationObject", "transports"])
        XCTAssertEqual(response["transports"] as? [String], ["internal", "hybrid"])
    }

    func testBase64URLRoundTripsWhateverItsPadding() {
        for length in 0..<8 {
            let bytes = Data((0..<length).map { UInt8($0 * 37 % 256) })
            XCTAssertEqual(PasskeyAPI.bytes(base64URL: bytes.base64URLEncodedString()), bytes, "\(length)")
        }
        XCTAssertNil(PasskeyAPI.bytes(base64URL: "not base64!"))
    }

    func testTheServersSignInOptionsDecode() throws {
        let json = #"{"challengeId":"c1","options":{"challenge":"AAEC","rpId":"app.agrent.bg","userVerification":"required","timeout":60000}}"#
        let options = try JSONDecoder().decode(PasskeyAPI.SignInOptions.self, from: Data(json.utf8))
        XCTAssertEqual(options.options.rpId, "app.agrent.bg")
        XCTAssertEqual(PasskeyAPI.bytes(base64URL: options.options.challenge), Data([0, 1, 2]))
    }

    // MARK: - «Passkey» under «Профил»

    private func passkey(_ id: String) -> PasskeyAPI.Passkey {
        PasskeyAPI.Passkey(id: id, name: "iPhone", createdAt: Date(timeIntervalSince1970: 0), lastUsedAt: nil)
    }

    private struct Refused: Error {}
    private final class Flag { var on = false }
    private final class Sent { var passwords: [String?] = [] }

    private func list(_ rows: [PasskeyAPI.Passkey] = [], _ proof: PasskeyAPI.AddProof? = nil) -> PasskeyAPI.List {
        PasskeyAPI.List(passkeys: rows, addProof: proof)
    }

    private func refusal(_ status: Int, _ code: String) -> APIClient.APIError {
        .http(status: status, code: code, message: nil, params: nil, retryAfterSeconds: nil)
    }

    func testClosingTheSystemSheetSaysNothing() async {
        let store = PasskeysStore(read: { [self] in list() },
                                  create: { _ in throw PasskeyCeremony.Failure.cancelled }, delete: { _ in })
        await store.startAdding()
        XCTAssertNil(store.failure)
    }

    func testAFailedAddSaysSoAndAnAddedOneIsListed() async {
        let made = Flag()
        let store = PasskeysStore(read: { [self] in list(made.on ? [passkey("a")] : []) },
                                  create: { _ in made.on = true }, delete: { _ in })
        await store.startAdding()
        XCTAssertEqual(store.passkeys, .loaded([passkey("a")], .fresh))

        let failing = PasskeysStore(read: { [self] in list() }, create: { _ in throw Refused() }, delete: { _ in })
        await failing.startAdding()
        XCTAssertEqual(failing.failure, PasskeyText.addFailed)
    }

    // MARK: - Who is adding it (owner, 2026-12-23)

    func testTheListSaysWhatAddingAsksForAndAnUnknownWordAsksForNothing() throws {
        func proof(_ json: String) throws -> PasskeyAPI.AddProof? {
            try JSONDecoder().decode(PasskeyAPI.List.self, from: Data(json.utf8)).addProof
        }
        XCTAssertEqual(try proof(#"{"passkeys":[],"addProof":"PASSWORD"}"#), .password)
        XCTAssertEqual(try proof(#"{"passkeys":[],"addProof":"SIGN_IN_AGAIN"}"#), .signInAgain)
        XCTAssertEqual(try proof(#"{"passkeys":[],"addProof":"NONE"}"#), .nothing)
        XCTAssertEqual(try proof(#"{"passkeys":[],"addProof":"SOMETHING_NEW"}"#), .nothing)
        XCTAssertEqual(try proof(#"{"passkeys":[],"addProof":7}"#), .nothing)
        XCTAssertNil(try proof(#"{"passkeys":[]}"#))
    }

    func testThePasswordIsInTheBodyAndAbsentWhenThereIsNone() throws {
        XCTAssertEqual(try json(PasskeyAPI.AddStart(currentPassword: "проба"))["currentPassword"] as? String, "проба")
        XCTAssertTrue(try json(PasskeyAPI.AddStart(currentPassword: nil)).isEmpty)
    }

    func testAnAccountWithAPasswordIsAskedBeforeAnythingIsSent() async {
        let sent = Sent()
        let store = PasskeysStore(read: { [self] in list([], .password) },
                                  create: { sent.passwords.append($0) }, delete: { _ in })
        await store.load()
        await store.startAdding()
        XCTAssertTrue(store.askingForPassword)
        XCTAssertTrue(sent.passwords.isEmpty)

        await store.add(password: "проба")
        XCTAssertEqual(sent.passwords, ["проба"])
        XCTAssertFalse(store.askingForPassword)
        XCTAssertNil(store.failure)
    }

    func testAWrongPasswordSaysSoAndKeepsAsking() async {
        let store = PasskeysStore(read: { [self] in list([], .password) },
                                  create: { [self] _ in throw refusal(403, "CURRENT_PASSWORD_INCORRECT") },
                                  delete: { _ in })
        await store.load()
        await store.startAdding()
        await store.add(password: "друга")
        XCTAssertTrue(store.askingForPassword)
        XCTAssertEqual(store.failure, UserMessage.bulgarian["CURRENT_PASSWORD_INCORRECT"])

        store.stopAskingForPassword()
        XCTAssertFalse(store.askingForPassword)
        XCTAssertNil(store.failure)
    }

    func testTooManyTriesIsSaidAsThatAndKeepsAsking() async {
        let store = PasskeysStore(read: { [self] in list([], .password) },
                                  create: { [self] _ in throw refusal(429, "RATE_LIMITED") }, delete: { _ in })
        await store.load()
        await store.startAdding()
        await store.add(password: "проба")
        XCTAssertTrue(store.askingForPassword)
        XCTAssertEqual(store.failure, UserMessage.text(for: refusal(429, "RATE_LIMITED")))
        XCTAssertNotEqual(store.failure, PasskeyText.addFailed)
    }

    func testTheServersRefusalLeadsToTheStepItNames() async {
        // The list was read before the account changed, or the ten minutes
        // since signing in ran out with the page open.
        let password = PasskeysStore(read: { [self] in list([], .nothing) },
                                     create: { [self] _ in throw refusal(403, "CURRENT_PASSWORD_REQUIRED") },
                                     delete: { _ in })
        await password.load()
        await password.startAdding()
        XCTAssertTrue(password.askingForPassword)
        XCTAssertEqual(password.failure, UserMessage.bulgarian["CURRENT_PASSWORD_REQUIRED"])

        let again = PasskeysStore(read: { [self] in list([], .nothing) },
                                  create: { [self] _ in throw refusal(403, "RECENT_SIGN_IN_REQUIRED") },
                                  delete: { _ in })
        await again.load()
        await again.startAdding()
        XCTAssertFalse(again.askingForPassword)
        XCTAssertEqual(again.addProof, .signInAgain)
        // The page's own sentence stands where the button was.
        XCTAssertNil(again.failure)
        XCTAssertNotNil(UserMessage.bulgarian["RECENT_SIGN_IN_REQUIRED"])
    }

    func testARemovedPasskeyLeavesOnlyOnceTheServerAgrees() async {
        let store = PasskeysStore(read: { [self] in list([passkey("a"), passkey("b")]) }, create: { _ in },
                                  delete: { _ in })
        await store.load()
        await store.remove("a")
        XCTAssertEqual(store.passkeys, .loaded([passkey("b")], .fresh))

        let failing = PasskeysStore(read: { [self] in list([passkey("a")]) }, create: { _ in },
                                    delete: { _ in throw Refused() })
        await failing.load()
        await failing.remove("a")
        XCTAssertEqual(failing.passkeys, .loaded([passkey("a")], .fresh))
        XCTAssertEqual(failing.failure, PasskeyText.removeFailed)
    }

    /// agri-saas #3872: adding or removing a passkey needs a recent
    /// sign-in. «Опитайте отново» would be refused every time, so the
    /// page offers Изход instead and says no failure beside it.
    func testAnOldSessionIsAskedToSignInAgainForEitherChange() async {
        func old() -> Error { APIClient.APIError.http(status: 403, code: "RECENT_SIGN_IN_REQUIRED", message: nil) }
        let adding = PasskeysStore(read: { [self] in list() }, create: { _ in throw old() }, delete: { _ in })
        await adding.startAdding()
        XCTAssertTrue(adding.mustSignIn)
        XCTAssertNil(adding.failure)

        let removing = PasskeysStore(read: { [self] in list([passkey("a")]) }, create: { _ in },
                                     delete: { _ in throw old() })
        await removing.load()
        await removing.remove("a")
        XCTAssertTrue(removing.mustSignIn)
        XCTAssertNil(removing.failure)
        XCTAssertEqual(removing.passkeys, .loaded([passkey("a")], .fresh))
    }

    /// The last way in is the server's to refuse, and its reason is said.
    func testANamedRefusalIsSaidAndAnUnnamedOneKeepsThePagesSentence() async {
        func store(_ status: Int, _ code: String) -> PasskeysStore {
            PasskeysStore(read: { [self] in list() }, create: { _ in }, delete: { _ in
                throw APIClient.APIError.http(status: status, code: code, message: "English prose here")
            })
        }
        let last = store(409, "LAST_SIGN_IN_METHOD")
        await last.remove("a")
        XCTAssertEqual(last.failure, "Това е единственият Ви начин за вход. Първо добавете друг.")
        XCTAssertFalse(last.mustSignIn)

        let unnamed = store(500, "INTERNAL")
        await unnamed.remove("a")
        XCTAssertEqual(unnamed.failure, PasskeyText.removeFailed)

        let code = store(403, "MFA_REQUIRED")
        await code.remove("a")
        XCTAssertEqual(code.failure, SignInMethodsText.farmWantsCode)
    }
}
