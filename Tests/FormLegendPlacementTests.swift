import SwiftUI
import XCTest
@testable import Agrent

/// Every box heading in the app sits CENTRED on its top rule (owner,
/// 2026-12-21, #860: «the text is not aligned with the upper border», on a
/// journal entry, after #842 meant to centre it). Measured on a RENDERED box,
/// not read from the source: the source said «centred» the whole time.
///
/// The app draws a box two ways, and both are measured: `FormSection` on a
/// scrolling page, and `FormListHeading` as a List's first row. Together with
/// `FormBoxTests` — which holds that every box in the app is one of those two
/// — this covers every heading on every page.
@MainActor
final class FormLegendPlacementTests: XCTestCase {
    private static let width: CGFloat = 320
    private static let scale: CGFloat = 3

    /// A scrolling page's box.
    func testAScrollBoxHeadingSitsOnItsRule() throws {
        let box = FormSection("Какво") {
            Text("Доза").frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 24)
        try assertCentred(box, "FormSection")
    }

    /// A List box's heading row, as the List lays it out: the row's insets
    /// around the legend, the row's edge as its background.
    func testAListBoxHeadingSitsOnItsRule() throws {
        let row = FormLegend("Приходи")
            .frame(maxWidth: .infinity, alignment: .center)
            .padding(FormListHeading.insets)
            .background(FormRowEdge(position: .first, legend: true))
            .padding(.vertical, 24)
        try assertCentred(row, "FormListHeading")
    }

    /// Where the rule runs and where the heading's letters are, in points from
    /// the top: the rule from a column left of the heading, the letters from
    /// the middle columns. The middle of the letters must be on the rule.
    private func assertCentred(_ view: some View, _ name: String,
                               file: StaticString = #filePath, line: UInt = #line) throws {
        let renderer = ImageRenderer(content: view
            .frame(width: Self.width)
            .background(Palette.Surface.page)
            .environment(\.colorScheme, .dark))
        renderer.scale = Self.scale
        let image = try XCTUnwrap(renderer.cgImage, "\(name) did not render", file: file, line: line)
        let pixels = try Pixels(image)
        let page = pixels.colour(x: 2, y: 2)

        // The rule: left of the heading, past the open corner and its thinning.
        let ruleX = Int((FormSectionStyle.listMargin + OpenCornerEdge.gap + OpenCornerEdge.curlRun + 4) * Self.scale)
        let ruleRows = (0..<pixels.height).filter { pixels.differs(x: ruleX, y: $0, from: page) }
        let ruleTop = try XCTUnwrap(ruleRows.first, "\(name): no rule found", file: file, line: line)
        // The first run of rows that differ is the top rule (≤ a couple of points).
        let rule = ruleRows.prefix { $0 - ruleTop < Int(3 * Self.scale) }
        let ruleY = CGFloat(rule.reduce(0, +)) / CGFloat(rule.count)

        // The heading's letters: the middle third, near the rule.
        let mid = pixels.width / 2
        let columns = (mid - pixels.width / 8)...(mid + pixels.width / 8)
        let window = max(0, ruleTop - Int(20 * Self.scale))...min(pixels.height - 1, ruleTop + Int(20 * Self.scale))
        let letterRows = window.filter { y in columns.contains { pixels.differs(x: $0, y: y, from: page) } }
        let top = try XCTUnwrap(letterRows.first, "\(name): no heading found", file: file, line: line)
        let bottom = try XCTUnwrap(letterRows.last, file: file, line: line)
        let letters = CGFloat(top + bottom) / 2

        let off = (letters - ruleY) / Self.scale
        print("[legend] \(name): rule at \(ruleY / Self.scale) pt, letters \(CGFloat(top) / Self.scale)–\(CGFloat(bottom) / Self.scale) pt, off \(off) pt")
        // Positive control: the heading is taller than the rule is thick, so
        // the two measurements are of different things.
        XCTAssertGreaterThan(bottom - top, rule.count, "\(name): the heading was not told apart from the rule",
                             file: file, line: line)
        XCTAssertEqual(off, 0, accuracy: 1.5,
                       "\(name): the heading's letters are \(off) pt off its top rule", file: file, line: line)
    }
}

/// An image's pixels as RGBA bytes.
private struct Pixels {
    let width: Int
    let height: Int
    private let bytes: [UInt8]

    init(_ image: CGImage) throws {
        width = image.width
        height = image.height
        var data = [UInt8](repeating: 0, count: width * height * 4)
        let context = try XCTUnwrap(CGContext(
            data: &data, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        bytes = data
    }

    func colour(x: Int, y: Int) -> [Int] {
        let i = (y * width + x) * 4
        return [Int(bytes[i]), Int(bytes[i + 1]), Int(bytes[i + 2])]
    }

    func differs(x: Int, y: Int, from base: [Int]) -> Bool {
        zip(colour(x: x, y: y), base).map { abs($0 - $1) }.reduce(0, +) > 30
    }
}
