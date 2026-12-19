import XCTest
@testable import Agrent

/// ЕПОРД in «Земеделски дневник» (owner, 2026-12-19): БАБХ's portal, over
/// https, opened in Safari's view — which takes nothing else.
final class EpordTests: XCTestCase {
    func testThePortalIsBabhsOwnOverHttps() {
        XCTAssertEqual(Epord.url.absoluteString, "https://epord.bfsa.bg/")
        XCTAssertTrue(InAppBrowser.opens(Epord.url))
    }

    func testItSaysWhenAndWhoIsTold() {
        XCTAssertEqual(Epord.title, "Пчелари (ЕПОРД)")
        XCTAssertTrue(Epord.hint.contains("3 км"))
        XCTAssertTrue(Epord.hint.contains("пръскане"))
    }
}
