import SwiftUI
import XCTest
@testable import Agrent

/// The boxed sections' look, held for every page that has them and every page
/// that will (owner, 2026-12-20): the edge's CORNERS OPEN («I like the
/// calculator's not closed borders in the corners — make all others like this
/// as well and add a ratchet for future boxed pages»), and the heading IN the
/// top rule («not on a separate row, but within the upper border itself»).
///
/// Two halves. The shape is RUN, so "the corners are open" is measured rather
/// than read. The sources are read, so a page cannot draw its own closed box
/// beside the shared one.
final class FormBoxTests: XCTestCase {

    // MARK: - The shape

    /// Every point the edge's path passes through, near enough: its segment
    /// ends and a few points along each curve.
    private func points(of path: Path) -> [CGPoint] {
        var out: [CGPoint] = []
        var last = CGPoint.zero
        path.forEach { element in
            switch element {
            case .move(let p), .line(let p):
                out.append(p)
                last = p
            case .quadCurve(let p, let c):
                for t in stride(from: 0.0, through: 1.0, by: 0.25) {
                    let a = (1 - t) * (1 - t), b = 2 * (1 - t) * t, d = t * t
                    out.append(CGPoint(x: a * last.x + b * c.x + d * p.x, y: a * last.y + b * c.y + d * p.y))
                }
                last = p
            case .curve(let p, _, _):
                out.append(p)
                last = p
            case .closeSubpath:
                break
            }
        }
        return out
    }

    /// The sample's corners (owner, 2026-12-21): a wide gap, and rule ends
    /// that taper softly rather than hook — a drop of at most a quarter of
    /// the stretch it happens over.
    func testTheCornersAreTheSamplesWideAndSoft() {
        XCTAssertGreaterThanOrEqual(OpenCornerEdge.gap, 20, "the corner gap is narrower than the sample's")
        XCTAssertLessThanOrEqual(OpenCornerEdge.curl / OpenCornerEdge.curlRun, 0.25, "the rule ends hook instead of tapering")
        XCTAssertGreaterThan(OpenCornerEdge.curl, 0, "the rule ends are cut square, not softened")
    }

    func testTheCornersAreOpenAndTheSidesAreThere() {
        let rect = CGRect(x: 0, y: 0, width: 320, height: 200)
        let pts = points(of: OpenCornerEdge().path(in: rect))
        let corners = [CGPoint(x: 0, y: 0), CGPoint(x: 320, y: 0), CGPoint(x: 0, y: 200), CGPoint(x: 320, y: 200)]
        for corner in corners {
            let nearest = pts.map { hypot($0.x - corner.x, $0.y - corner.y) }.min() ?? 0
            XCTAssertGreaterThan(nearest, OpenCornerEdge.gap * 0.9, "a corner of the box is closed: \(corner)")
        }
        // Positive control: the sides and the rules ARE drawn.
        XCTAssertTrue(pts.contains { abs($0.x - 0.5) < 1 && $0.y > 40 && $0.y < 160 } ||
                      pts.contains { abs($0.x - 0.5) < 1 }, "no left side")
        XCTAssertTrue(pts.contains { abs($0.y - 0.5) < 1 && $0.x > 100 }, "no top rule")
        XCTAssertTrue(pts.contains { abs($0.y - 199.5) < 1 && $0.x > 100 }, "no bottom rule")
    }

    /// A List's middle row neither starts nor ends the box: its sides run its
    /// whole height, so the rows join into one box.
    func testAMiddleRowRunsItsSidesEdgeToEdge() {
        let rect = CGRect(x: 0, y: 0, width: 320, height: 44)
        let pts = points(of: OpenCornerEdge(top: false, bottom: false).path(in: rect))
        XCTAssertTrue(pts.contains { $0.x < 1 && $0.y == 0 } && pts.contains { $0.x < 1 && $0.y == 44 })
        // A rule runs ACROSS the row; the sides' ends sit at its edges.
        XCTAssertFalse(pts.contains { $0.y < 1 && $0.x > 100 && $0.x < 220 }, "a middle row drew a top rule")
    }

    /// The heading row's rule runs through its middle, under the legend.
    func testTheLegendRowsRuleIsThroughItsMiddle() {
        let rect = CGRect(x: 0, y: 0, width: 320, height: 32)
        let pts = points(of: OpenCornerEdge(top: true, bottom: false, topAtMiddle: true).path(in: rect))
        XCTAssertTrue(pts.contains { abs($0.y - 16) < 0.01 && $0.x > 100 })
        XCTAssertFalse(pts.contains { $0.y < 1 && $0.x > 100 && $0.x < 220 }, "the rule is at the row's top, over the legend")
    }

    // MARK: - The sources

    private static let root = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent()

    private func appSources() -> [(String, String)] {
        let app = Self.root.appendingPathComponent("Agrent")
        guard let walker = FileManager.default.enumerator(at: app, includingPropertiesForKeys: nil) else { return [] }
        var out: [(String, String)] = []
        for case let url as URL in walker where url.pathExtension == "swift" {
            guard let text = try? String(contentsOf: url, encoding: .utf8) else { continue }
            out.append((url.path.replacingOccurrences(of: Self.root.path + "/", with: ""), text))
        }
        return out
    }

    private static let primitives = "Agrent/Design/FormSection.swift"

    /// A line that strokes the boxes' colour: a box drawn by hand.
    static func strokesTheBoxEdge(_ line: String) -> Bool {
        let code = line.trimmingCharacters(in: .whitespaces)
        guard !code.hasPrefix("//") else { return false }
        return code.contains("FormSectionStyle.edge") && (code.contains("stroke") || code.contains("border("))
    }

    func testTheDetectorFindsAHandDrawnBox() {
        XCTAssertTrue(Self.strokesTheBoxEdge("RoundedRectangle(cornerRadius: 10).strokeBorder(FormSectionStyle.edge, lineWidth: 1)"))
        XCTAssertTrue(Self.strokesTheBoxEdge(".border(FormSectionStyle.edge)"))
        XCTAssertFalse(Self.strokesTheBoxEdge("// strokeBorder(FormSectionStyle.edge) once"))
        XCTAssertFalse(Self.strokesTheBoxEdge(".fill(FormSectionStyle.edge.opacity(0.5))"))
    }

    /// Only the shared primitives draw a box's edge, and they draw it with
    /// `OpenCornerEdge` — never a closed `RoundedRectangle`.
    func testEveryBoxIsDrawnByTheSharedOpenCornerEdge() throws {
        let sources = appSources()
        XCTAssertGreaterThan(sources.count, 100, "positive control: the app's sources were read")
        let primitives = try XCTUnwrap(sources.first { $0.0 == Self.primitives }?.1, "FormSection.swift moved")
        XCTAssertFalse(primitives.contains("RoundedRectangle"), "a closed rounded box in the primitives")
        XCTAssertTrue(primitives.contains("OpenCornerEdge().stroke(FormSectionStyle.edge"), "FormSection draws another edge")
        XCTAssertTrue(primitives.contains("OpenCornerEdge(\n                top:"), "FormRowEdge draws another edge")

        let handDrawn = sources.filter { $0.0 != Self.primitives }.flatMap { file, text in
            text.split(separator: "\n").enumerated()
                .filter { Self.strokesTheBoxEdge(String($0.element)) }
                .map { "\(file):\($0.offset + 1)" }
        }
        XCTAssertEqual(handDrawn, [], "a page draws its own box edge — use FormSection or FormListSection")
    }

    /// A box's heading is the legend in its rule, never a row of its own: the
    /// primitives put `FormLegend` in both, and no rule sits under it.
    func testTheHeadingIsInTheTopRule() throws {
        let primitives = try XCTUnwrap(appSources().first { $0.0 == Self.primitives }?.1)
        let section = try XCTUnwrap(primitives.range(of: "struct FormSection<").map { String(primitives[$0.lowerBound...]) })
        let sectionBody = String(section.prefix(upTo: try XCTUnwrap(section.range(of: "struct FormLegend")).lowerBound))
        XCTAssertTrue(sectionBody.contains("FormLegend(title)"))
        XCTAssertFalse(sectionBody.contains("FormRule()"), "a rule under the heading: the heading is on its own row again")
        let heading = try XCTUnwrap(primitives.range(of: "struct FormListHeading").map { String(primitives[$0.lowerBound...]) })
        XCTAssertTrue(heading.prefix(800).contains("FormLegend(title)") && heading.prefix(800).contains("legend: true"))
    }

    /// A page with list boxes uses `formList()`: an inset list clips the
    /// boxes' first and last rows to its own corner.
    func testEveryPageWithListBoxesUsesTheFormList() {
        let pages = appSources().filter { $0.0 != Self.primitives && $0.1.contains("FormListSection(") }
        XCTAssertFalse(pages.isEmpty, "positive control: the list pages were found")
        let missing = pages.filter { !$0.1.contains(".formList()") }.map(\.0)
        XCTAssertEqual(missing, [], "a List of boxes without formList()")
    }
}
