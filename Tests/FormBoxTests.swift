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

    /// The crash of build 335 (2026-12-26 13:30, iOS 27.2.1): while a list
    /// was updating, SwiftUI asked for the edge in a rect with no real size,
    /// and turning that into a count of points stopped the app.
    func testABoxWithNoRealSizeDrawsNothingAndDoesNotStopTheApp() {
        let edge = OpenCornerEdge(top: true, bottom: true)
        let no = CGFloat.nan, all = CGFloat.infinity
        for rect in [CGRect.null, .infinite, CGRect(x: 0, y: 0, width: all, height: 40), CGRect(x: 0, y: 0, width: 300, height: all),
                     CGRect(x: 0, y: 0, width: no, height: 40), CGRect(x: 0, y: no, width: 300, height: 40),
                     CGRect(x: 0, y: 0, width: CGFloat.greatestFiniteMagnitude, height: 40),
                     CGRect(x: 0, y: 0, width: 300, height: 1e12)] {
            XCTAssertTrue(edge.tapered().path(in: rect).isEmpty, "\(rect)")
            XCTAssertTrue(edge.path(in: rect).isEmpty, "\(rect)")
        }
        XCTAssertFalse(edge.tapered().path(in: CGRect(x: 0, y: 0, width: 343, height: 5000)).isEmpty, "a long list's box is drawn")
    }

    /// The chosen corners: a small opening (owner, 2026-12-22, sample «В»:
    /// «close the borders at the corners a bit more», 20 before) that is still
    /// an opening, and STRAIGHT rules (2026-12-21) — the phone's ends bent down toward the corner and the sample's
    /// do not («the curved upper borders on the phone and the straight
    /// borders on the sample»). The ends soften by thinning instead.
    func testTheCornersAreNearlyClosedAndStraight() throws {
        XCTAssertEqual(OpenCornerEdge.gap, 6, "the corner opening is not the sample's")
        XCTAssertEqual(OpenCornerEdge.curl, 0, "the rule ends bend instead of running straight")
        let rect = CGRect(x: 0, y: 0, width: 320, height: 200)
        let runs = OpenCornerEdge().runs(in: rect)
        let top = try XCTUnwrap(runs.first)
        XCTAssertEqual(Set(top.points.map(\.y)).count, 1, "the top rule is not one straight line")
        let bottom = try XCTUnwrap(runs.dropFirst().first)
        XCTAssertEqual(Set(bottom.points.map(\.y)).count, 1, "the bottom rule is not one straight line")
        // Positive control: the rule spans the box between the open corners.
        XCTAssertGreaterThan((top.points.map(\.x).max() ?? 0) - (top.points.map(\.x).min() ?? 0), 250)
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

    /// The sample's rules thin toward their open ends (owner, 2026-12-21:
    /// «the lines become thinner at the end in the sample»): full weight along
    /// the run, a hair at a corner — and a side that only stops where a List
    /// row stops stays full, so the rows still join into one box.
    func testTheRulesThinTowardTheirOpenEnds() throws {
        let rect = CGRect(x: 0, y: 0, width: 320, height: 200)
        let edge = OpenCornerEdge().tapered(width: 1)
        let top = try XCTUnwrap(OpenCornerEdge().runs(in: rect).first)
        let length = zip(top.points, top.points.dropFirst()).reduce(0) { $0 + hypot($1.1.x - $1.0.x, $1.1.y - $1.0.y) }
        XCTAssertLessThan(edge.width(along: 0, of: length, run: top), 0.3, "the rule's end is as heavy as its middle")
        XCTAssertLessThan(edge.width(along: length, of: length, run: top), 0.3, "the rule's other end is as heavy as its middle")
        XCTAssertEqual(edge.width(along: length / 2, of: length, run: top), 1, accuracy: 0.001, "the rule's middle thinned")

        let middle = try XCTUnwrap(OpenCornerEdge(top: false, bottom: false).runs(in: CGRect(x: 0, y: 0, width: 320, height: 44)).first)
        XCTAssertEqual(edge.width(along: 0, of: 44, run: middle), 1, accuracy: 0.001, "a middle row's side thinned where the next row carries it on")

        // Positive control: the ribbon is drawn at all, and inside the rect.
        let filled = edge.path(in: rect).boundingRect
        XCTAssertGreaterThan(filled.width, 200)
        XCTAssertTrue(rect.insetBy(dx: -1, dy: -1).contains(filled), "the edge spills outside its box")
    }

    /// The box's first and last content rows fade their sides in and out
    /// (owner, 2026-12-21, on the phone: the sides started at full weight
    /// under the heading); a row between them stays full, so the box joins.
    func testTheFirstAndLastRowsSidesFade() throws {
        let rect = CGRect(x: 0, y: 0, width: 320, height: 44)
        let edge = OpenCornerEdge().tapered(width: 1)
        let first = try XCTUnwrap(OpenCornerEdge(top: false, bottom: false, sidesFadeIn: true).runs(in: rect).first)
        XCTAssertLessThan(edge.width(along: 0, of: 44, run: first), 0.3, "the first row's sides start at full weight")
        XCTAssertEqual(edge.width(along: 44, of: 44, run: first), 1, accuracy: 0.001, "and must reach full weight where the next row carries on")
        let last = try XCTUnwrap(OpenCornerEdge(top: false, bottom: false, sidesFadeOut: true).runs(in: rect).first)
        XCTAssertLessThan(edge.width(along: 44, of: 44, run: last), 0.3, "the last row's sides end at full weight")
        XCTAssertEqual(edge.width(along: 0, of: 44, run: last), 1, accuracy: 0.001)
    }

    /// The heading row draws the start of the sides, and the first row of
    /// content goes on from there: the two weights meet where the rows do.
    func testAFadeStartedInTheHeadingRowGoesOnInTheNext() throws {
        let edge = OpenCornerEdge().tapered(width: 1)
        let heading = try XCTUnwrap(OpenCornerEdge(bottom: false, topAtMiddle: true)
            .runs(in: CGRect(x: 0, y: 0, width: 320, height: 32)).dropFirst().first, "the heading row draws no side")
        let drawn = try XCTUnwrap(heading.points.last).y - heading.points[0].y
        XCTAssertEqual(drawn, 16 - OpenCornerEdge.gap, accuracy: 0.01)
        let next = try XCTUnwrap(OpenCornerEdge(top: false, bottom: false, sidesFadeIn: true, fadedAbove: drawn)
            .runs(in: CGRect(x: 0, y: 0, width: 320, height: 44)).first)
        XCTAssertEqual(edge.width(along: 0, of: 44, run: next), edge.width(along: drawn, of: drawn, run: heading),
                       accuracy: 0.001, "the sides start over under the heading")
        // Positive control: the fade is still running where the rows meet.
        XCTAssertLessThan(edge.width(along: 0, of: 44, run: next), 0.9)
    }

    /// The List boxes tell their first and last rows where they are.
    func testTheListBoxMarksItsFirstAndLastRows() throws {
        let source = try String(contentsOf: Self.root.appendingPathComponent(Self.primitives), encoding: .utf8)
        XCTAssertTrue(source.contains("Group(subviews: content)"), "the List box no longer knows its first and last rows")
        XCTAssertTrue(source.contains("fadeIn: row.id == rows.first?.id, fadeOut: row.id == rows.last?.id"))
    }

    /// The heading is centred in the top rule, on both kinds of box (owner,
    /// 2026-12-21: «center the 'what' and all relevant words»).
    func testTheHeadingIsCentredInTheTopRule() throws {
        let source = try String(contentsOf: Self.root.appendingPathComponent(Self.primitives), encoding: .utf8)
        XCTAssertTrue(source.contains("subviews[1].place(at: CGPoint(x: bounds.midX, y: bounds.minY), anchor: .top"),
                      "the scroll box's heading is not centred")
        let heading = try XCTUnwrap(source.range(of: "struct FormListHeading").map { source[$0.lowerBound...] })
        XCTAssertTrue(heading.prefix(1700).contains(".frame(maxWidth: .infinity, alignment: .center)"),
                      "the List box's heading is not centred")
        XCTAssertTrue(source.contains(".multilineTextAlignment(.center)"), "a heading on two lines is not centred")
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
        XCTAssertTrue(primitives.contains("OpenCornerEdge().tapered().fill(FormSectionStyle.edge)"), "FormSection draws another edge")
        XCTAssertTrue(primitives.contains("OpenCornerEdge(\n                top:"), "FormRowEdge draws another edge")
        XCTAssertFalse(primitives.contains("OpenCornerEdge().stroke") || primitives.contains(".stroke(FormSectionStyle.edge"),
                       "a box edge stroked at one width — the sample's thin toward its ends (`tapered()`)")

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
        XCTAssertTrue(heading.prefix(1700).contains("FormLegend(title)") && heading.prefix(1700).contains("legend: true"))
    }

    /// A page with more than one box stacks them in `FormSections`, so every
    /// page has the same distance between them (owner, 2026-12-22).
    func testAPageOfBoxesStacksThemAtTheOneDistance() {
        let pages = appSources().filter {
            $0.0 != Self.primitives && $0.1.components(separatedBy: "FormSection(").count > 2
        }
        XCTAssertGreaterThan(pages.count, 3, "positive control: the scrolling pages were found")
        XCTAssertEqual(pages.filter { !$0.1.contains("FormSections {") }.map(\.0), [],
                       "boxes stacked at a page's own distance")
    }

    /// A page with list boxes uses `formList()`: an inset list clips the
    /// boxes' first and last rows to its own corner.
    func testEveryPageWithListBoxesUsesTheFormList() {
        let pages = appSources().filter { $0.0 != Self.primitives && $0.1.contains("FormListSection(") }
        XCTAssertFalse(pages.isEmpty, "positive control: the list pages were found")
        // Boxes two pages share have no List of their own (`TaskFormFields`):
        // each page that shows them answers for it.
        let shared = pages.filter { $0.1.range(of: #"\bList\s*[({]"#, options: .regularExpression) == nil }
        XCTAssertEqual(shared.map(\.0), ["Agrent/Tasks/TaskFormFields.swift"])
        let users = shared.flatMap { file, _ in
            let name = URL(fileURLWithPath: file).deletingPathExtension().lastPathComponent
            return appSources().filter { $0.0 != file && $0.1.contains("\(name)(") }
        }
        XCTAssertEqual(users.count, 2, "«Нова задача» and «Редактирай»")
        let sharedFiles = Set(shared.map(\.0))
        let missing = (pages.filter { !sharedFiles.contains($0.0) } + users)
            .filter { !$0.1.contains(".formList()") }.map(\.0)
        XCTAssertEqual(missing, [], "a List of boxes without formList()")
    }
}
