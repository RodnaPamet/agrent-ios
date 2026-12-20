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
