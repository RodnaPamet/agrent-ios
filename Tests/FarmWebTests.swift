import WebKit
import XCTest
@testable import Agrent

/// The farm's web pages inside the app (#910): signed in as the person, so
/// what is held is where such a page may lead, that nothing of it stays, and
/// that a prepared form reaches the page whole and only once.
final class FarmWebTests: XCTestCase {
    // MARK: - Which pages

    func testAPageIsAlwaysInsideTheOpenFarm() {
        XCTAssertEqual(FarmWebAddress.page("/rent", farm: "test-farm"), "/t/test-farm/rent")
        XCTAssertEqual(FarmWebAddress.page("/grain/bins?a=1&b=2", farm: "test-farm"), "/t/test-farm/grain/bins?a=1&b=2")
        for odd in ["rent", "//evil.example/x", "https://evil.example", "/\\evil.example", "/../admin", "/x#y", ""] {
            XCTAssertNil(FarmWebAddress.page(odd, farm: "test-farm"), odd)
        }
        XCTAssertNil(FarmWebAddress.page("/rent", farm: nil))
        XCTAssertNil(FarmWebAddress.page("/rent", farm: ""))
    }

    /// The whole page is one value of `next`, its own `?` and `&` included,
    /// and the address is one the client agrees to send.
    func testTheSignInCarriesThePageWhole() throws {
        let path = try XCTUnwrap(FarmWebAddress.signedIn("/t/test-farm/rent?a=1&b=2"))
        XCTAssertEqual(path, "/api/auth/native/adopt?next=/t/test-farm/rent%3Fa%3D1%26b%3D2")
        let url = try APIClient.url(for: path)
        XCTAssertEqual(url.host(), Config.baseURL.host())
        XCTAssertEqual(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.map(\.value),
                       ["/t/test-farm/rent?a=1&b=2"])
    }

    // MARK: - Where a page may lead

    func testAPageStaysOnOurAddress() throws {
        func step(_ text: String) throws -> FarmWebAddress.Step { FarmWebAddress.step(to: try XCTUnwrap(URL(string: text))) }
        XCTAssertEqual(try step("https://app.agrent.bg/t/x/rent/owners"), .stay)
        XCTAssertEqual(try step("about:blank"), .stay)
        for other in ["https://agrent.bg.evil.example/t/x", "https://evil.example/app.agrent.bg", "http://app.agrent.bg/t/x",
                      "https://app.agrent.bg:8443/t/x", "tel:+359000", "mailto:a@example.com"] {
            XCTAssertEqual(try step(other), .outside, other)
        }
        for odd in ["file:///etc/hosts", "javascript:alert(1)", "data:text/html,x", "blob:https://app.agrent.bg/1"] {
            XCTAssertEqual(try step(odd), .refused, odd)
        }
        XCTAssertEqual(try step("https://app.agrent.bg/login?callbackUrl=/t/x"), .signedOut)
    }

    /// App Store rule 3.1.1: what is paid for is never shown, asked for by
    /// the server or reached from inside a page.
    /// The site has a farm switch of its own: a lease must not be saved to a
    /// farm the app does not have open.
    func testAPageStaysInTheFarmItWasOpenedFor() throws {
        func step(_ path: String, farm: String? = "x") throws -> FarmWebAddress.Step {
            FarmWebAddress.step(to: try XCTUnwrap(URL(string: "https://app.agrent.bg" + path)), farm: farm)
        }
        XCTAssertEqual(try step("/t/x/rent/owners"), .stay)
        XCTAssertEqual(try step("/t/other/rent"), .otherFarm)
        XCTAssertEqual(try step("/t/xx"), .otherFarm, "a name that only begins alike")
        // Pages that belong to the person or to the site, and to no farm.
        for page in ["/account/profile", "/privacy", "/", "/t"] { XCTAssertEqual(try step(page), .stay, page) }
        XCTAssertEqual(try step("/t/other/admin/billing"), .refused, "never shown, whoever's it is")
        XCTAssertEqual(FarmWebAddress.farm(in: "/t/%D0%B0/rent"), "а")
        XCTAssertNil(FarmWebAddress.farm(in: "/account"))
    }

    func testWhatIsPaidForIsNeverShown() throws {
        for path in ["/admin/billing", "/admin/billing/history", "/pricing", "/Checkout", "/billing-portal"] {
            XCTAssertNil(FarmWebAddress.page(path, farm: "x"), path)
            let url = try XCTUnwrap(URL(string: "https://app.agrent.bg/t/x\(path)"))
            XCTAssertEqual(FarmWebAddress.step(to: url), .refused, path)
        }
        XCTAssertFalse(AssistantWebScreen.allCases.map(\.rawValue).contains("farm.billing"))
        XCTAssertEqual(FarmWebAddress.page("/market/exchange", farm: "x"), "/t/x/market/exchange", "positive control")
    }

    /// The session lives in memory and goes with the page.
    @MainActor
    func testNothingOfAPageIsKept() {
        let first = FarmWebModel(page: "/t/x/rent", draft: nil), second = FarmWebModel(page: "/t/x/rent", draft: nil)
        let store = first.webView.configuration.websiteDataStore
        XCTAssertFalse(store.isPersistent)
        XCTAssertTrue(WKWebsiteDataStore.default().isPersistent, "positive control")
        XCTAssertFalse(store === second.webView.configuration.websiteDataStore, "two pages share a session")
    }

    // MARK: - A prepared form

    private func proposal(_ json: String) throws -> AssistantProposal {
        try JSONDecoder().decode(AssistantProposal.self, from: Data(json.utf8))
    }

    func testAWebFormIsReadWithItsPageAndItsWholeDraft() throws {
        let read = try proposal(#"""
        {"kind":"page_form","draft":{"form":"lease","web":"/rent","rentAmount":45.5,"rentUnit":"€/дка",
         "chosenParcel":{"id":"p1","label":"Нива 3"},"later":[true,null]}}
        """#)
        guard case .webForm(let prepared)? = read.draft else { return XCTFail("no form") }
        XCTAssertEqual(prepared.form, .lease)
        XCTAssertEqual(prepared.web, "/rent")
        XCTAssertEqual(prepared.draft["rentAmount"], .number(Decimal(string: "45.5")!))
        XCTAssertEqual(prepared.draft["chosenParcel"]?["label"]?.text, "Нива 3")
        XCTAssertEqual(prepared.draft["later"], .array([.bool(true), .null]))
        XCTAssertTrue(read.opensForm)
        XCTAssertEqual(PreparedFormCard(read)?.spoken, "Аренда")
        XCTAssertNil(read.entry(), "not a diary record")
    }

    func testAFormOrAPageThisBuildDoesNotOpenIsNoForm() throws {
        for draft in [#"{"form":"greenhouse","web":"/x"}"#, #"{"form":"lease"}"#, #"{"form":"lease","web":"//evil.example"}"#,
                      #"{"form":"lease","web":"/admin/billing"}"#, "17"] {
            let read = try proposal(#"{"kind":"page_form","draft":\#(draft)}"#)
            XCTAssertNil(read.draft, draft)
            XCTAssertFalse(read.opensForm)
        }
    }

    /// Run in a real page: the draft arrives as it was sent, whatever is in
    /// it, for that page only, and once.
    @MainActor
    func testTheDraftReachesThePageWholeAndOnce() async throws {
        let nasty = "\"</script>\\ '\u{2028} ${x} „Нива“"
        let draft = JSONValue.object(["form": .string("article"), "title": .string(nasty), "__proto__": .object([:])])
        let script = FormStartScript.source(page: "/t/x/knowledge?tab=a", draft: draft)

        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        configuration.userContentController.addUserScript(
            WKUserScript(source: script, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        let web = WKWebView(frame: .zero, configuration: configuration)
        func read(at page: String) async throws -> String? {
            web.loadHTMLString("<html><body>x</body></html>", baseURL: URL(string: "https://app.agrent.bg\(page)"))
            // The first page starts WebKit's own process, which a busy build
            // machine took more than ten seconds to do (2026-12-28).
            for _ in 0..<1200 where web.isLoading { try await Task.sleep(for: .milliseconds(50)) }
            XCTAssertFalse(web.isLoading, "the page never finished loading, so what follows reads an empty one")
            let embedded = try await web.evaluateJavaScript("document.documentElement.hasAttribute('data-embedded')")
            XCTAssertEqual(embedded as? Bool, true)
            return try await web.evaluateJavaScript("sessionStorage.getItem('agrent.form-start') || ''") as? String
        }

        let elsewhere = try await read(at: "/t/x/rent")
        XCTAssertEqual(elsewhere, "", "another page of the farm got it")
        let given = try await read(at: "/t/x/knowledge")
        let stored = try XCTUnwrap(given)
        let start = try JSONDecoder().decode(JSONValue.self, from: Data(stored.utf8))
        XCTAssertEqual(start["page"]?.text, "/t/x/knowledge")
        XCTAssertEqual(start["draft"]?["title"]?.text, nasty)
        guard case .number(let at)? = start["at"] else { return XCTFail("no time: the page would drop it") }
        XCTAssertEqual(NSDecimalNumber(decimal: at).doubleValue / 1000, Date().timeIntervalSince1970, accuracy: 60)

        // The page takes it and removes it; opened again, it stays removed.
        _ = try await web.evaluateJavaScript("sessionStorage.removeItem('agrent.form-start')")
        let again = try await read(at: "/t/x/knowledge")
        XCTAssertEqual(again, "")
    }

    // MARK: - A screen of the website

    func testAWebsiteScreenIsReadWithItsAddress() throws {
        func target(_ json: String) -> AssistantScreenTarget? {
            try? JSONDecoder().decode(AssistantScreenTarget.self, from: Data(json.utf8))
        }
        let rent = target(#"{"key":"rent.open","label":"Аренда","params":{},"web":"/rent","mode":"now"}"#)
        XCTAssertNil(rent?.destination)
        XCTAssertNil(rent?.opening)
        XCTAssertEqual(rent?.web, "/rent")
        XCTAssertEqual(rent?.mode, .now)
        XCTAssertNil(target(#"{"key":"rent.open","label":"Аренда","web":"/rent","outsideFarm":true}"#))
        XCTAssertNil(target(#"{"key":"farm.billing","label":"Абонамент","web":"/admin/billing"}"#))
        // One the app has opens in the app, whatever its web address.
        let stock = target(#"{"key":"stock.open","label":"Склад","web":"/inventory"}"#)
        XCTAssertEqual(stock?.destination, .stock)
        XCTAssertNil(stock?.web)
    }

    func testNoScreenIsBothTheAppsAndTheWebsites() {
        XCTAssertEqual(Set(AssistantDestination.allCases.map(\.rawValue)).intersection(AssistantWebScreen.allCases.map(\.rawValue)), [])
    }
}
