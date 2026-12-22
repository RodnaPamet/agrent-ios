import XCTest
@testable import Agrent

/// The share kit (P6.9, agri-saas #2774/#2772). Synthetic farms and links
/// only; nothing here opens Viber or WhatsApp or sends anything anywhere.
final class ShareKitTests: XCTestCase {
    private let page = URL(string: "https://example.test/f/test-farm")!

    // MARK: - Composition (the web's `shareKitForMessage`)

    func testTheLinkGoesLastAfterAnEmDash() {
        let kit = ShareKit(text: "Стопанство Тест", url: page)
        XCTAssertEqual(kit.message, "Стопанство Тест — https://example.test/f/test-farm")
        XCTAssertEqual(kit.text, "Стопанство Тест")
        XCTAssertEqual(kit.copyValue, page.absoluteString, "copy takes the link when there is one")
    }

    func testWithNoPageTheTextGoesAlone() {
        let kit = ShareKit(text: "Продава: Пшеница, 100 т", url: nil)
        XCTAssertEqual(kit.message, "Продава: Пшеница, 100 т")
        XCTAssertEqual(kit.copyValue, kit.message, "copy takes the text when there is no link")
    }

    func testAnEmptyNameSharesTheBareLink() {
        XCTAssertEqual(ShareKit(text: "  ", url: page).message, page.absoluteString)
    }

    // MARK: - Encoding (JavaScript's `encodeURIComponent`)

    func testEncodingMatchesEncodeURIComponent() {
        // Values as `encodeURIComponent` gives them in a browser.
        XCTAssertEqual(ShareKit.encodeComponent("a b&c=d?e#f/g+h"), "a%20b%26c%3Dd%3Fe%23f%2Fg%2Bh")
        XCTAssertEqual(ShareKit.encodeComponent("-_.!~*'()"), "-_.!~*'()")
        XCTAssertEqual(ShareKit.encodeComponent("Тест — 1"), "%D0%A2%D0%B5%D1%81%D1%82%20%E2%80%94%201")
    }

    func testViberAndWhatsAppCarryTheWholeMessage() throws {
        let kit = ShareKit(text: "Ферма & син?", url: page)
        let viber = try XCTUnwrap(kit.viberURL)
        XCTAssertEqual(viber.scheme, "viber")
        XCTAssertEqual(viber.host, "forward")
        let viberItems = URLComponents(url: viber, resolvingAgainstBaseURL: false)?.queryItems
        XCTAssertEqual(viberItems?.count, 1, "an unescaped & would split the text")
        XCTAssertEqual(viberItems?.first?.name, "text")
        XCTAssertEqual(viberItems?.first?.value, kit.message)

        let whatsapp = try XCTUnwrap(kit.whatsappURL)
        XCTAssertEqual(whatsapp.scheme, "https")
        XCTAssertEqual(whatsapp.host, "wa.me")
        let waItems = URLComponents(url: whatsapp, resolvingAgainstBaseURL: false)?.queryItems
        XCTAssertEqual(waItems?.count, 1)
        XCTAssertEqual(waItems?.first?.value, kit.message)
    }

    // MARK: - Usage events (`SHARE_EVENT_NAMES`)

    func testEachChannelCountsUnderTheServersName() {
        let profile: [ShareChannel] = [.native, .viber, .whatsapp, .copied, .card]
        XCTAssertEqual(profile.compactMap { ShareSubject.profile.event($0)?.rawValue }, [
            "profile_share_native", "profile_share_viber", "profile_share_whatsapp",
            "profile_share_copied", "profile_card_downloaded",
        ])
        XCTAssertEqual(profile.map { ShareSubject.listing.event($0)?.rawValue }, [
            "listing_share_native", "listing_share_viber", "listing_share_whatsapp",
            "listing_share_copied", nil,
        ], "a listing has no card")
    }

    // MARK: - Viber is gated on canOpenURL

    /// `canOpenURL` answers "no" for a scheme the app does not declare, so
    /// the button would vanish on every phone without this entry.
    func testViberIsDeclaredAsAQueriedScheme() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        let spec = try String(contentsOf: root.appendingPathComponent("project.yml"), encoding: .utf8)
        let lines = spec.components(separatedBy: "\n")
        let start = try XCTUnwrap(lines.firstIndex { $0.trimmingCharacters(in: .whitespaces) == "LSApplicationQueriesSchemes:" },
                                  "positive control: the key is in project.yml")
        let entries = lines[(start + 1)...].prefix { $0.trimmingCharacters(in: .whitespaces).hasPrefix("- ") }
            .map { $0.trimmingCharacters(in: .whitespaces).dropFirst(2) }
        XCTAssertTrue(entries.contains("viber"), "found: \(entries)")
        XCTAssertEqual(Viber.probe.scheme, "viber")
    }
}

/// «Сподели обявата»: the route's answer, the line, and the refusals.
final class ListingShareTests: XCTestCase {
    private func listing(side: ExchangeSide = .sell, quantity: String? = "100", price: String? = "200.5",
                         currency: String? = "EUR") -> ExchangeListing {
        ExchangeListing(
            id: "listing-1", side: side, kind: .culture, status: .active,
            commodity: "wheat", quantityTonnes: quantity, pricePerTonne: price,
            priceCurrency: currency, regionCode: nil, regionName: nil,
            lat: nil, lon: nil, description: nil, sellerDisplayName: nil,
            createdAt: Date(), expiresAt: nil, isOwn: false
        )
    }

    func testTheLineIsTheWebsListingMessage() {
        XCTAssertEqual(ListingShareMessage.text(for: listing()), "Продава: Пшеница, 100 т, 200,50 €/т")
        XCTAssertEqual(ListingShareMessage.text(for: listing(side: .buy, price: nil)),
                       "Купува: Пшеница, 100 т, Пазарна / по договаряне")
        XCTAssertEqual(ListingShareMessage.text(for: listing(price: "380", currency: "BGN")),
                       "Продава: Пшеница, 100 т, 380,00 лв/т")
    }

    /// Edited with the pencil while the kit is open: the message follows
    /// the listing, because only the server's target is kept.
    func testTheKitFollowsAnEditedPrice() {
        let target = ListingShareTarget(listingId: "listing-1", farm: nil,
                                        url: URL(string: "https://example.test/f/test-farm"))
        let before = ListingShareMessage.kit(for: listing(price: "200"), target: target)
        let after = ListingShareMessage.kit(for: listing(price: "250"), target: target)
        XCTAssertTrue(before.message.contains("200,00 €/т"), "positive control: \(before.message)")
        XCTAssertTrue(after.message.contains("250,00 €/т"), after.message)
        XCTAssertFalse(after.message.contains("200,00"), after.message)
        XCTAssertEqual(after.url, target.url)
    }

    /// A «Купува» listing's farm is the buyer's: no word for either side.
    func testTheFootersFitBothSides() {
        for footer in [ShareWords.listingNoPage, ShareWords.listingFarmPage] {
            XCTAssertTrue(footer.contains("публикувало обявата"), footer)
            for side in ["родава", "одавач", "упува", "упувач"] {
                XCTAssertFalse(footer.contains(side), "\(side) in \(footer)")
            }
        }
    }

    func testTheCurrencySymbolsAreTheWebs() {
        XCTAssertEqual(ListingShareMessage.currencySymbol("EUR"), "€")
        XCTAssertEqual(ListingShareMessage.currencySymbol(nil), "€")
        XCTAssertEqual(ListingShareMessage.currencySymbol("BGN"), "лв")
        XCTAssertEqual(ListingShareMessage.currencySymbol("USD"), "USD")
    }

    func testDecodesTheSellersPage() throws {
        let json = #"{"listingId":"listing-1","farm":{"handle":"test-farm","displayName":"Стопанство Тест"},"url":"https://example.test/f/test-farm"}"#
        let target = try JSONDecoder().decode(ListingShareTarget.self, from: Data(json.utf8))
        XCTAssertEqual(target, ListingShareTarget(
            listingId: "listing-1",
            farm: .init(handle: "test-farm", displayName: "Стопанство Тест"),
            url: URL(string: "https://example.test/f/test-farm")))
    }

    func testNoPageAndANonHttpsLinkAreBothNoLink() throws {
        let none = try JSONDecoder().decode(ListingShareTarget.self,
                                            from: Data(#"{"listingId":"l","farm":null,"url":null}"#.utf8))
        XCTAssertNil(none.url)
        XCTAssertNil(none.farm)
        let plain = try JSONDecoder().decode(ListingShareTarget.self,
                                             from: Data(#"{"listingId":"l","farm":null,"url":"http://example.test/f/x"}"#.utf8))
        XCTAssertNil(plain.url, "a plain-http link is not handed to Viber")
    }

    func testRefusalsByCodeThenStatus() {
        typealias E = APIClient.APIError
        XCTAssertEqual(ListingShareSection.phase(for: E.http(status: 403, code: "PAST_DUE_RESTRICTED", message: nil)),
                       .pastDue)
        XCTAssertEqual(ListingShareSection.phase(for: E.http(status: 404, code: "LISTING_NOT_FOUND", message: nil)),
                       .unavailable)
        XCTAssertEqual(ListingShareSection.phase(for: E.http(status: 500, code: nil, message: nil)), .failed)
        XCTAssertEqual(ListingShareSection.phase(for: URLError(.notConnectedToInternet)), .failed)
    }

    func testThePathIsUnderTheListing() {
        let saved = ActiveFarm.shared.farm
        defer { ActiveFarm.shared.set(saved) }
        ActiveFarm.shared.set(Farm(slug: "test-farm", name: nil))
        XCTAssertEqual(ExchangeAPI.sharePath(listingID: "listing-1"),
                       "/api/t/test-farm/exchange/listings/listing-1/share")
    }
}
