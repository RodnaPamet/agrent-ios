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

    func testClosingTheSystemSheetSaysNothing() async {
        let store = PasskeysStore(read: { [] }, create: { throw PasskeyCeremony.Failure.cancelled }, delete: { _ in })
        await store.add()
        XCTAssertNil(store.failure)
    }

    func testAFailedAddSaysSoAndAnAddedOneIsListed() async {
        let made = Flag()
        let store = PasskeysStore(read: { [self] in made.on ? [passkey("a")] : [] },
                                  create: { made.on = true }, delete: { _ in })
        await store.add()
        XCTAssertEqual(store.passkeys, .loaded([passkey("a")], .fresh))

        let failing = PasskeysStore(read: { [] }, create: { throw Refused() }, delete: { _ in })
        await failing.add()
        XCTAssertEqual(failing.failure, PasskeyText.addFailed)
    }

    func testARemovedPasskeyLeavesOnlyOnceTheServerAgrees() async {
        let store = PasskeysStore(read: { [self] in [passkey("a"), passkey("b")] }, create: {}, delete: { _ in })
        await store.load()
        await store.remove("a")
        XCTAssertEqual(store.passkeys, .loaded([passkey("b")], .fresh))

        let failing = PasskeysStore(read: { [self] in [passkey("a")] }, create: {}, delete: { _ in throw Refused() })
        await failing.load()
        await failing.remove("a")
        XCTAssertEqual(failing.passkeys, .loaded([passkey("a")], .fresh))
        XCTAssertEqual(failing.failure, PasskeyText.removeFailed)
    }
}
