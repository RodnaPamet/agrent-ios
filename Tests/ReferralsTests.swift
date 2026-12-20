import XCTest
@testable import Agrent

/// «Покани земеделец» (P10.5). Synthetic codes only — nothing here is a real
/// person's link, and nothing is sent anywhere.
final class ReferralsTests: XCTestCase {
    private let link = URL(string: "https://example.test/r/abcdefghjk")!

    func testTheLinkGoesLastAfterTheText() {
        let message = ReferralMessage.compose("Ела в Агрент", url: link)
        XCTAssertEqual(message, "Ела в Агрент — https://example.test/r/abcdefghjk")
    }

    func testAnEmptiedMessageFallsBackToTheDefault() {
        let message = ReferralMessage.compose("   \n", url: link)
        XCTAssertTrue(message.hasPrefix(ReferralMessage.defaultText))
        XCTAssertTrue(message.hasSuffix(link.absoluteString))
    }

    func testTheTextIsCappedAtTheServersLength() {
        let long = String(repeating: "а", count: 900)
        let message = ReferralMessage.compose(long, url: link)
        XCTAssertEqual(message.count, ReferralMessage.maxLength + " — ".count + link.absoluteString.count)
    }

    func testViberGetsTheWholeMessageEncoded() throws {
        let message = ReferralMessage.compose("Здравей & добре дошъл?", url: link)
        let url = try XCTUnwrap(ReferralMessage.viberURL(for: message))
        XCTAssertEqual(url.scheme, "viber")
        XCTAssertEqual(url.host, "forward")
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems
        XCTAssertEqual(items?.count, 1, "an unescaped & would split the text")
        XCTAssertEqual(items?.first?.value, message)
    }

    func testDecodesTheServersShape() throws {
        let json = #"{"code":"abcdefghjk","url":"https://example.test/r/abcdefghjk","opened":3,"registered":1}"#
        let own = try JSONDecoder().decode(OwnReferral.self, from: Data(json.utf8))
        XCTAssertEqual(own, OwnReferral(code: "abcdefghjk", url: link, opened: 3, registered: 1))
    }

    func testNoCodeYetAndANonHttpsLinkAreBothNoLink() throws {
        let none = try JSONDecoder().decode(OwnReferral.self, from: Data(#"{"code":null,"url":null,"opened":0,"registered":0}"#.utf8))
        XCTAssertNil(none.code)
        XCTAssertNil(none.url)
        let http = try JSONDecoder().decode(OwnReferral.self, from: Data(#"{"code":"x","url":"http://example.test/r/x","opened":0,"registered":0}"#.utf8))
        XCTAssertNil(http.url, "a plain-http link is not handed to Viber")
    }

    func testTheContractPathAndFlag() {
        XCTAssertEqual(ReferralsAPI.path, "/api/social/referrals")
        XCTAssertEqual(ReferralsAPI.flag, "social.referrals")
    }
}

/// The ruling-driven halves (2026-12-20): referred farms, and the personal
/// mechanisator invitation. Synthetic values; nothing is created or sent.
final class ReferralRulingsTests: XCTestCase {
    func testDecodesReferredFarmsAndToleratesTheirAbsence() throws {
        let json = #"{"code":"abcdefghjk","url":"https://example.test/r/abcdefghjk","opened":2,"registered":2,"farms":[{"name":"ЗК Тест","registeredAt":"2026-12-20T10:00:00.000Z"},{"name":null,"registeredAt":"2026-12-19T10:00:00.000Z"}]}"#
        let own = try JSONDecoder().decode(OwnReferral.self, from: Data(json.utf8))
        XCTAssertEqual(own.farms.map(\.name), ["ЗК Тест", nil])
        let older = try JSONDecoder().decode(OwnReferral.self, from: Data(#"{"code":"x","url":null,"opened":0,"registered":0}"#.utf8))
        XCTAssertEqual(older.farms, [])
    }

    func testTheMechanisatorInviteIsTheStaffInviteAsMechanisator() throws {
        XCTAssertTrue(MechanisatorInviteAPI.path.hasSuffix("/admin/members"))
        XCTAssertTrue(MechanisatorInviteAPI.path.hasPrefix(FarmPath.prefix))
    }

    func testTheLinkIsTheServersInvitePathOnItsOrigin() {
        let base = URL(string: "https://example.test")!
        let ok = MechanisatorInviteAPI.Created(url: "/invite/tok123", emailSent: true)
        XCTAssertEqual(MechanisatorInviteAPI.link(from: ok, base: base)?.absoluteString, "https://example.test/invite/tok123")
        // Anything but an invite path is refused rather than forwarded.
        XCTAssertNil(MechanisatorInviteAPI.link(from: .init(url: "https://evil.test/x", emailSent: true), base: base))
        XCTAssertNil(MechanisatorInviteAPI.link(from: .init(url: nil, emailSent: false), base: base))
    }

    func testEmailCheck() {
        XCTAssertTrue(MechanisatorInviteAPI.isValidEmail("ivan@example.test"))
        for bad in ["", "ivan", "@example.test", "ivan@example", "iv an@example.test", "ivan@.test"] {
            XCTAssertFalse(MechanisatorInviteAPI.isValidEmail(bad), bad)
        }
    }

    func testThePersonalMessageNamesTheAddressAndSaysItIsPersonal() {
        let text = MechanisatorInviteAPI.message(email: "ivan@example.test")
        XCTAssertTrue(text.contains("ivan@example.test"))
        XCTAssertTrue(text.contains("лична"))
    }
}
