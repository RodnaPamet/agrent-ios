import XCTest
@testable import Agrent

/// «Публикувайте стопанството си» on «Дом» (agri-saas #2782, #3761): asked
/// only when the server says so, and «Не сега» is the farm's answer.
final class PublicProfilePromptTests: XCTestCase {
    private var root: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
    }

    private func source(_ path: String) throws -> String {
        try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
    }

    func testThePromptIsTheServersPath() {
        XCTAssertTrue(FarmBrandAPI.promptPath.hasSuffix("/farm-brand/prompt"), FarmBrandAPI.promptPath)
    }

    /// Only an explicit `true` asks. Anything else, an odd body included, is
    /// "don't ask": a missed invitation costs nothing, a wrong one nags.
    func testOnlyAnExplicitTrueAsks() {
        XCTAssertTrue(FarmBrandAPI.decodePrompt(from: Data(#"{"prompt":true}"#.utf8)))
        XCTAssertFalse(FarmBrandAPI.decodePrompt(from: Data(#"{"prompt":false}"#.utf8)))
        XCTAssertFalse(FarmBrandAPI.decodePrompt(from: Data(#"{"prompt":"yes"}"#.utf8)))
        XCTAssertFalse(FarmBrandAPI.decodePrompt(from: Data("{}".utf8)))
        XCTAssertFalse(FarmBrandAPI.decodePrompt(from: Data("null".utf8)))
    }

    /// The server takes `dismissed: true` and nothing else.
    func testNotNowSendsTheOnlyAnswerTheServerTakes() throws {
        let body = try JSONEncoder().encode(FarmBrandAPI.dismissBody)
        let object = try XCTUnwrap(try JSONSerialization.jsonObject(with: body) as? [String: Bool])
        XCTAssertEqual(object, ["dismissed": true])
    }

    /// The web's `dashboard.publicProfilePrompt` words, so a farm reads the
    /// same ask in both places.
    func testTheWordsAreTheWebs() {
        XCTAssertEqual(ProfilePromptText.title, "Публикувайте стопанството си")
        XCTAssertEqual(ProfilePromptText.body,
                       "Публична страница с името, културите и областта на стопанството позволява на купувачи "
                       + "и партньори да Ви намерят и да споделят връзката във Viber или с QR код.")
        XCTAssertEqual(ProfilePromptText.membersOnly,
                       "Докато не я публикувате, стопанството е видимо само за членовете му. "
                       + "ЕИК, адресът и полетата Ви не се публикуват.")
        XCTAssertEqual(ProfilePromptText.open, "Към публичния профил")
        XCTAssertEqual(ProfilePromptText.notNow, "Не сега")
    }

    /// The card holds no rule of its own: «Дом» draws it only on the server's
    /// answer, and the store asks only while the flag is on for this person.
    func testWhetherToAskIsTheServers() throws {
        let view = try source("Agrent/Dashboard/DashboardView.swift")
        XCTAssertTrue(view.contains("struct DashboardView"), "positive control")
        let gate = try XCTUnwrap(view.range(of: "if store.profilePrompt {"))
        let row = try XCTUnwrap(view.range(of: "PublicProfilePromptRow("))
        XCTAssertLessThan(gate.lowerBound, row.lowerBound)

        let store = try source("Agrent/Dashboard/DashboardStore.swift")
        let load = try XCTUnwrap(store.range(of: "func loadProfilePrompt()"))
        let flag = try XCTUnwrap(store.range(of: "FeatureFlags.shared.isOn(FarmBrandAPI.flag)",
                                             range: load.upperBound..<store.endIndex))
        let ask = try XCTUnwrap(store.range(of: "FarmBrandAPI.shouldPrompt()", range: load.upperBound..<store.endIndex))
        XCTAssertLessThan(flag.lowerBound, ask.lowerBound, "asked before the flag was checked")
    }

    /// «Към публичния профил» pushes the editor onto «Дом»'s own stack, as
    /// a route value (`RoutedStack` takes no other kind of push).
    func testOpenPushesTheEditor() throws {
        let row = try source("Agrent/Dashboard/PublicProfilePromptRow.swift")
        XCTAssertTrue(row.contains("struct PublicProfilePromptRow"), "positive control")
        XCTAssertTrue(row.contains("pushRoute(.publicProfileEditor)"))
        let routes = try source("Agrent/Tabs/AppRoute.swift")
        XCTAssertTrue(routes.contains("case .publicProfileEditor: PublicProfileView()"))
        XCTAssertEqual(AppRoute.publicProfileEditor.home, .dashboard)
    }

    /// The card publishes nothing: the consent text is shown in full only in
    /// the editor, and agreeing to it is a legal record. The consent sheet is
    /// the positive control, as the one place that does publish.
    func testTheCardPublishesNothing() throws {
        let sheet = try source("Agrent/Admin/PublishConsentSheet.swift")
        XCTAssertTrue(sheet.contains("FarmBrandAPI.publish()"), "positive control")
        for path in ["Agrent/Dashboard/PublicProfilePromptRow.swift", "Agrent/Dashboard/DashboardView.swift"] {
            let text = try source(path)
            XCTAssertFalse(text.contains("FarmBrandAPI.publish("), path)
            XCTAssertFalse(text.contains("FarmBrandAPI.consent("), path)
        }
    }

    /// A publish is counted where it happens, once, whichever screen asked.
    func testAPublishIsCountedWhereTheServerTookIt() throws {
        let api = try source("Agrent/API/FarmBrandAPI.swift")
        let publish = try XCTUnwrap(api.range(of: "static func publish() async throws {"))
        let put = try XCTUnwrap(api.range(of: "body: [\"published\": true]", range: publish.upperBound..<api.endIndex))
        let note = try XCTUnwrap(api.range(of: "UsageEvents.note(.profilePublished)",
                                           range: publish.upperBound..<api.endIndex))
        XCTAssertLessThan(put.lowerBound, note.lowerBound, "counted before the server took it")
        XCTAssertEqual(UsageEvents.Name.profilePublished.rawValue, "profile_published")
        XCTAssertEqual(UsageEvents.Name.profilePromptShown.rawValue, "profile_prompt_shown")
    }
}
