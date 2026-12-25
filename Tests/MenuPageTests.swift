import SwiftUI
import XCTest
@testable import Agrent

/// The pages that are on no tab, opened by name (#909).
@MainActor
final class MenuPageTests: XCTestCase {
    private var up = 0
    private var due: [@MainActor () -> Void] = []

    private func router() -> AppRouter {
        AppRouter(bar: AppSurface.fallback, menu: [.tasks, .notifications],
                  presented: { [unowned self] in up }, later: { [unowned self] in due.append($0) })
    }

    private func lookAgain() {
        let steps = due
        due = []
        steps.forEach { $0() }
    }

    func testAPageOpensAsASheetOfItsOwn() {
        let router = router()
        router.open(page: .machines)
        XCTAssertEqual(router.menuPage?.page, .machines)
        XCTAssertNil(router.menuSheet)
        XCTAssertEqual(router.tab, .dashboard, "the person comes back to where they were")
        XCTAssertTrue(router.paths.isEmpty)
    }

    /// The assistant's own sheet is up when it opens a page. It goes first.
    func testASheetWithCloseGoesBeforeThePage() {
        let router = router()
        let id = UUID()
        var closed = 0
        up = 1
        // No screen of its own, as the assistant has none: a page has none
        // either, and the two must not be taken for the same one.
        router.coverAppeared(id, close: { closed += 1 },
                             stack: CoverStack(surface: nil) { _ in XCTFail("the page was put on the assistant's stack") })
        router.open(page: .members)
        XCTAssertEqual(closed, 1)
        XCTAssertNil(router.menuPage, "opened under a sheet still closing")
        up = 0
        router.coverGone(id)
        XCTAssertEqual(router.menuPage?.page, .members)
    }

    /// A form may hold what the person typed: the page waits, and the router
    /// can say that it does.
    func testAPageWaitsForAFormAndTheRouterSaysSo() {
        let router = router()
        up = 1
        XCTAssertTrue(router.waitsForAForm)
        router.open(page: .calendars)
        XCTAssertNil(router.menuPage)
        up = 0
        lookAgain()
        XCTAssertEqual(router.menuPage?.page, .calendars)
        XCTAssertFalse(router.waitsForAForm)
    }

    /// Whatever the menu presents in a sheet of its own can be opened by name
    /// too, so a row added to the menu alone fails here.
    func testEveryRowOfTheMenuCanBeOpenedByName() throws {
        let menu = SignOutHygieneTests.code(try source("Agrent/Design/AppMenu.swift"))
        let pages = SignOutHygieneTests.code(try source("Agrent/Tabs/MenuPage.swift"))
        let sheet = try Regex(#"\.sheet\(isPresented: \$\w+\) \{\s*(\w+)\("#)
        // «Долна лента» is where the person arranges the bar: this phone's
        // own setting, with no page the server could name.
        let types = menu.matches(of: sheet).compactMap { $0.output[1].substring.map(String.init) }
            .filter { $0 != "TabCustomiserView" }
        XCTAssertEqual(types.count, 8, "positive control: the menu's sheets were read")
        for type in types {
            XCTAssertTrue(pages.contains("\(type)("), "\(type) opens from the menu only")
        }
        let app = try source("Agrent/AgrentApp.swift")
        XCTAssertTrue(app.contains(".sheet(item: $router.menuPage)"), "nothing presents the router's pages")
    }

    private func source(_ path: String) throws -> String {
        try String(contentsOf: URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent(path), encoding: .utf8)
    }
}
