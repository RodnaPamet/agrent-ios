import UIKit
import XCTest
@testable import Agrent

/// The news tape's touch and roll (owner, 2026-12-04): a tap on a headline
/// opens THAT headline, a finger down stops the roll, and it wraps both ways.
@MainActor
final class TapeScrollViewTests: XCTestCase {
    private func item(_ id: String, _ title: String) -> NewsItem {
        NewsItem(id: id, source: "Примерен вестник", category: "market", title: title, summary: nil,
                 url: "https://example.invalid/\(id)", imageUrl: nil,
                 publishedAt: Date(timeIntervalSince1970: 1_800_000_000), tags: nil)
    }

    private func tape() -> TapeScrollView {
        let view = TapeScrollView()
        view.frame = CGRect(x: 0, y: 0, width: 300, height: 44)
        view.setHeadlines([item("a", "Първа новина за пшеницата"), item("b", "Втора новина")])
        view.layoutIfNeeded()
        return view
    }

    func testOneTurnHoldsEveryHeadlineInOrder() {
        let view = tape()
        XCTAssertGreaterThan(view.turn, 0, "positive control: the turn was laid out")
        XCTAssertEqual(view.spans.map(\.item.id), ["a", "b"])
        XCTAssertLessThan(view.spans[0].range.upperBound, view.spans[1].range.lowerBound, "« * » sits between them")
        // Enough content to scroll a whole turn past the window.
        XCTAssertGreaterThanOrEqual(view.contentSize.width - view.bounds.width, view.turn)
    }

    func testATapFindsTheHeadlineUnderIt_onAnyTurn() {
        let view = tape()
        let a = view.spans[0].range, b = view.spans[1].range
        XCTAssertEqual(view.item(atContentX: a.lowerBound + 2)?.id, "a")
        XCTAssertEqual(view.item(atContentX: b.lowerBound + 2)?.id, "b")
        // The same headline on the next copy of the turn.
        XCTAssertEqual(view.item(atContentX: view.turn + a.lowerBound + 2)?.id, "a")
        // The « * » between them opens nothing.
        XCTAssertNil(view.item(atContentX: (a.upperBound + b.lowerBound) / 2))
    }

    func testItRollsRightToLeft_andStopsWhileAFingerIsDown() {
        let view = tape()
        view.advance(by: 1)
        XCTAssertEqual(view.contentOffset.x, CGFloat(NewsStripRules.speed), accuracy: 0.5, "one second of roll")
        view.fingerDown = true
        view.advance(by: 1)
        XCTAssertEqual(view.contentOffset.x, CGFloat(NewsStripRules.speed), accuracy: 0.5, "held: it does not move")
        view.fingerDown = false
        view.advance(by: 1)
        XCTAssertEqual(view.contentOffset.x, CGFloat(2 * NewsStripRules.speed), accuracy: 0.5, "lifted: it rolls on")
    }

    func testDraggingPastEitherEndWraps() {
        let view = tape()
        view.contentOffset.x = -20
        view.scrollViewDidScroll(view)
        XCTAssertEqual(view.contentOffset.x, view.turn - 20, accuracy: 0.5)
        view.contentOffset.x = view.turn + 15
        view.scrollViewDidScroll(view)
        XCTAssertEqual(view.contentOffset.x, 15, accuracy: 0.5)
    }

    func testTheSpeedIsTheSlowerOne() {
        XCTAssertEqual(NewsStripRules.speed, 26, "owner, 2026-12-04: 38 was a bit too quick")
    }
}
