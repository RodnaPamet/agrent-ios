import SwiftUI
import XCTest
@testable import Agrent

/// THE TAPE MUST SETTLE (2026-12-04). The news tape measured its window on a
/// frame that took the width of the row of turns inside it, so each extra turn
/// widened the window and asked for another: about 25 renders a second, for
/// ever, which froze the owner's iPhone until the watchdog killed it. The
/// UI-test seam keeps the tape still, so no screenshot run could see it; this
/// hosts the real strip in a real window and lets it run.
@MainActor
final class NewsTapeLayoutTests: XCTestCase {
    private func item(_ n: Int) -> NewsItem {
        NewsItem(id: "n\(n)", source: "Примерен вестник", category: "market",
                 title: "Заглавие номер \(n) с няколко думи, за да е дълго като истинско",
                 summary: nil, url: "https://example.invalid/\(n)", imageUrl: nil,
                 publishedAt: Date(timeIntervalSince1970: 1_800_000_000 - Double(n)), tags: nil)
    }

    func testTheTapeSettlesInsteadOfRenderingForever() async throws {
        let strip = NewsStrip(headlines: (0..<4).map(item)).frame(width: 390)
        let host = UIHostingController(rootView: strip)
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 120))
        window.rootViewController = host
        window.makeKeyAndVisible()
        defer { window.isHidden = true }

        NewsTapeRenders.count = 0
        try await Task.sleep(for: .seconds(1.5))

        // Positive control: the tape ran (the strip did not stand still).
        XCTAssertGreaterThan(NewsTapeRenders.count, 0, "the tape never rendered, so this measured nothing")
        // A settled tape renders a handful of times (first layout, the two
        // measures, the roll). The loop rendered ~25 a second.
        XCTAssertLessThan(NewsTapeRenders.count, 15,
                          "the tape re-rendered \(NewsTapeRenders.count) times in 1.5 s: a layout loop")
    }

    /// THE TAPE TAKES ONE LINE OF HEIGHT (2026-12-06). Pinned over «Начало»
    /// in a `safeAreaInset`, the tape filled the whole screen on the owner's
    /// phone: its scroll view has no height of its own, a List row had been
    /// what sized it, and the inset gave it everything it was offered. Asked
    /// for its size with all of a phone's height on offer, the strip must
    /// take one line, not the offer.
    func testTheTapeTakesOneLineNotTheScreen() {
        let host = UIHostingController(rootView: NewsStrip(headlines: (0..<4).map(item), openTopics: {}))
        let offered = CGSize(width: 390, height: 844)
        let size = host.sizeThatFits(in: offered)
        XCTAssertGreaterThan(size.height, 30, "positive control: the strip has a line to show")
        XCTAssertLessThan(size.height, 120, "the strip took \(size.height) of \(offered.height) points")
        // And under an unbounded offer, as a stack measuring its ideal.
        let ideal = host.sizeThatFits(in: CGSize(width: 390, height: CGFloat.greatestFiniteMagnitude))
        XCTAssertLessThan(ideal.height, 120, "unbounded, the strip asked for \(ideal.height) points")
    }
}
