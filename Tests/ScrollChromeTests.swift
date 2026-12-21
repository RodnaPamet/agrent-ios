import XCTest
@testable import Agrent

/// The corner buttons step aside while a page scrolls down and come back on
/// the way up (owner, 2026-11-26).
@MainActor
final class ScrollChromeTests: XCTestCase {
    private func chrome() -> ScrollChrome {
        let c = ScrollChrome.shared
        c.reset()
        return c
    }

    func testScrollingDownHidesAndScrollingUpShows() throws {
        try XCTSkipIf(ScrollChrome.assistiveTechnologyRunning)
        let c = chrome()
        c.scrolled(to: 100, topInset: 0, byUser: true)
        c.scrolled(to: 140, topInset: 0, byUser: true)
        XCTAssertTrue(c.hidden)
        c.scrolled(to: 120, topInset: 0, byUser: true)
        XCTAssertFalse(c.hidden)
    }

    /// A finger moves the page a few points per frame: the distance counts
    /// from where the direction turned, not frame to frame.
    func testADragInSmallStepsHidesAndAShortWayBackShows() throws {
        try XCTSkipIf(ScrollChrome.assistiveTechnologyRunning)
        let c = chrome()
        for y in stride(from: 100.0, through: 160.0, by: 3) {
            c.scrolled(to: y, topInset: 0, byUser: true)
        }
        XCTAssertTrue(c.hidden, "60 points down in 3-point frames")
        for y in stride(from: 157.0, through: 145.0, by: -3) {
            c.scrolled(to: y, topInset: 0, byUser: true)
        }
        XCTAssertFalse(c.hidden, "15 points back up, still far from the top")
        for y in stride(from: 148.0, through: 154.0, by: 3) {
            c.scrolled(to: y, topInset: 0, byUser: true)
        }
        XCTAssertFalse(c.hidden, "9 points down again is not yet a direction")
    }

    func testAFewPointsOfJitterChangeNothing() throws {
        try XCTSkipIf(ScrollChrome.assistiveTechnologyRunning)
        let c = chrome()
        c.scrolled(to: 200, topInset: 0, byUser: true)
        c.scrolled(to: 205, topInset: 0, byUser: true)
        XCTAssertFalse(c.hidden)
    }

    func testContentLoadingMovesTheOffsetWithoutHiding() throws {
        try XCTSkipIf(ScrollChrome.assistiveTechnologyRunning)
        let c = chrome()
        c.scrolled(to: 100, topInset: 0, byUser: false)
        c.scrolled(to: 400, topInset: 0, byUser: false)
        XCTAssertFalse(c.hidden)
    }

    func testTheTopOfThePageAlwaysShowsThem() throws {
        try XCTSkipIf(ScrollChrome.assistiveTechnologyRunning)
        let c = chrome()
        c.scrolled(to: 100, topInset: 0, byUser: true)
        c.scrolled(to: 300, topInset: 0, byUser: true)
        XCTAssertTrue(c.hidden)
        // A List's offset starts at minus its top inset.
        c.scrolled(to: -60, topInset: 100, byUser: true)
        XCTAssertFalse(c.hidden)
    }

    func testANewScreenStartsWithThemShown() throws {
        try XCTSkipIf(ScrollChrome.assistiveTechnologyRunning)
        let c = chrome()
        c.scrolled(to: 100, topInset: 0, byUser: true)
        c.scrolled(to: 300, topInset: 0, byUser: true)
        XCTAssertTrue(c.hidden)
        c.reset()
        XCTAssertFalse(c.hidden)
    }

    // MARK: - The end of a page (owner, 2026-12-20)

    /// A page 1 000 pt long on a 700 pt screen ends at offset 300.
    private let end: CGFloat = 300

    func testReachingTheEndHidesThem() throws {
        try XCTSkipIf(ScrollChrome.assistiveTechnologyRunning)
        let c = chrome()
        // Arriving slowly, in steps too small to count as a direction.
        c.scrolled(to: 100, topInset: 0, byUser: true, end: end)
        c.scrolled(to: 105, topInset: 0, byUser: true, end: end)
        XCTAssertFalse(c.hidden)
        c.scrolled(to: 296, topInset: 0, byUser: true, end: end)
        XCTAssertTrue(c.hidden, "within the end zone")
    }

    /// The defect this replaces: the bounce back from past the end is an
    /// UPWARD movement, and it brought the corners back over the last row.
    func testTheBounceAtTheEndKeepsThemAway() throws {
        try XCTSkipIf(ScrollChrome.assistiveTechnologyRunning)
        let c = chrome()
        for y in stride(from: 100.0, through: 360.0, by: 10) {
            c.scrolled(to: y, topInset: 0, byUser: true, end: end)
        }
        XCTAssertTrue(c.hidden)
        for y in stride(from: 360.0, through: 300.0, by: -10) {
            c.scrolled(to: y, topInset: 0, byUser: true, end: end)
        }
        XCTAssertTrue(c.hidden, "60 pt of bounce back is not the reader scrolling up")
        // Control: without knowing the end, the same bounce shows them —
        // which is what the page's blank 76 pt used to make harmless.
        let d = chrome()
        for y in stride(from: 100.0, through: 360.0, by: 10) { d.scrolled(to: y, topInset: 0, byUser: true) }
        for y in stride(from: 360.0, through: 300.0, by: -10) { d.scrolled(to: y, topInset: 0, byUser: true) }
        XCTAssertFalse(d.hidden)
    }

    func testScrollingUpFromTheEndShowsThem() throws {
        try XCTSkipIf(ScrollChrome.assistiveTechnologyRunning)
        let c = chrome()
        for y in stride(from: 100.0, through: 300.0, by: 10) {
            c.scrolled(to: y, topInset: 0, byUser: true, end: end)
        }
        XCTAssertTrue(c.hidden)
        c.scrolled(to: 288, topInset: 0, byUser: true, end: end)
        XCTAssertTrue(c.hidden, "4 pt out of the end zone is not yet a direction")
        c.scrolled(to: 280, topInset: 0, byUser: true, end: end)
        XCTAssertFalse(c.hidden, "20 pt up from the end")
    }

    /// A page that barely scrolls has no end zone apart from its top: the
    /// corners keep the top's rule and show.
    func testAPageThatBarelyScrollsKeepsThem() throws {
        try XCTSkipIf(ScrollChrome.assistiveTechnologyRunning)
        let c = chrome()
        c.scrolled(to: 20, topInset: 0, byUser: true, end: 30)
        c.scrolled(to: 30, topInset: 0, byUser: true, end: 30)
        XCTAssertFalse(c.hidden)
    }

    /// No page keeps blank room at its end for the corners any more.
    func testNoPageEndsWithRoomForTheCorners() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        let base = root.appendingPathComponent("Agrent")
        let files = FileManager.default.enumerator(at: base, includingPropertiesForKeys: nil)?
            .compactMap { $0 as? URL }.filter { $0.pathExtension == "swift" } ?? []
        XCTAssertGreaterThan(files.count, 100, "positive control: the app's sources were found")
        for file in files {
            let text = try String(contentsOf: file, encoding: .utf8)
            XCTAssertFalse(text.contains("contentMargins(.bottom"),
                           "\(file.lastPathComponent): blank room at a page's end — the corners hide there instead")
        }
        let probe = try String(contentsOf: base.appendingPathComponent("Design/ScrollChrome.swift"), encoding: .utf8)
        XCTAssertTrue(probe.contains("end: scrollView.contentSize.height"), "the probe reports where the page ends")
    }

    /// Every corner button and every screen is wired, read from the source:
    /// the behaviour lives in one modifier, so the call sites are the risk.
    func testTheCornersAndTheScreensAreWired() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        func read(_ path: String) throws -> String { try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8) }
        let floating = try read("Agrent/Design/FloatingBack.swift")
        XCTAssertTrue(floating.contains(".hidesWhileScrollingDown()"), "the back/close corner")
        XCTAssertEqual(floating.components(separatedBy: ".reportsScrollDirection()").count - 1, 2,
                       "a pushed screen and a sheet's first page each report their scrolling")
        // On the button and BEFORE the sheets: hiding removes the view, so
        // after them it would take the conversation and the sheets with it.
        let launcher = try read("Agrent/Assistant/AssistantLauncher.swift")
        let hide = try XCTUnwrap(launcher.range(of: ".hidesWhileScrollingDown()"))
        let sheet = try XCTUnwrap(launcher.range(of: ".sheet(isPresented: $open"))
        XCTAssertLessThan(hide.lowerBound, sheet.lowerBound)
        XCTAssertTrue(try read("Agrent/Tabs/RoutedStack.swift").contains("root.reportsScrollDirection()"))
    }

    /// The probe follows the page's scroll view when the page replaces it
    /// (owner, 2026-12-21: «the assistant does not disappear yet all the way
    /// down»): one taken off screen, or none found yet, is looked for again.
    func testTheProbeLooksAgainWhenItsScrollViewIsGone() {
        XCTAssertTrue(ScrollDirectionProbe.ProbeView.needsAttach(nil), "never found: look again")
        let gone = UIScrollView()
        XCTAssertTrue(ScrollDirectionProbe.ProbeView.needsAttach(gone), "off screen — the page swapped it: look again")
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 320, height: 640))
        let onScreen = UIScrollView(frame: window.bounds)
        window.addSubview(onScreen)
        window.isHidden = false
        XCTAssertFalse(ScrollDirectionProbe.ProbeView.needsAttach(onScreen), "still on screen: keep it")
    }

    /// It keeps looking while the screen is up, not only in its first second.
    func testTheProbeKeepsLookingWhileTheScreenIsUp() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        let source = try String(contentsOf: root.appendingPathComponent("Agrent/Design/ScrollChrome.swift"), encoding: .utf8)
        XCTAssertTrue(source.contains("while true {"), "the probe stops looking after the first second")
        XCTAssertTrue(source.contains("if Self.needsAttach(self.watched) { self.attach() }"))
    }
}
