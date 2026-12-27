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

    // MARK: - From one box to the next (owner, 2026-12-22, sample «В»)

    private static let long = "Дял от площта по нитратната програма"

    /// The rules of two boxes on a scrolling page are 32 pt apart.
    func testScrollBoxesAreTheChosenDistanceApart() throws {
        let page = FormSections {
            FormSection("Какво") { Color.clear.frame(height: 44) }
            FormSection("Кога") { Color.clear.frame(height: 44) }
        }
        .padding(16)
        try assertApart(Pixels(rendered(page)), "FormSections")
    }

    /// And of two boxes in a List, laid out by the List itself.
    func testListBoxesAreTheChosenDistanceApart() throws {
        let pixels = try Pixels(hosted(List {
            FormListSection("Какво") { Color.clear.frame(height: 44) }
            FormListSection("Кога") { Color.clear.frame(height: 44) }
        }.formList()))
        assertApart(pixels, "FormListSection")
        assertSidesFadeInOnce(pixels, "FormListSection")
        // A box without a heading («Почвознание»'s topics no group names).
        let untitled = try Pixels(hosted(List {
            FormListSection("Какво") { Color.clear.frame(height: 44) }
            FormListSection(nil) { Color.clear.frame(height: 44) }
        }.formList()))
        assertApart(untitled, "FormListSection without a heading")
    }

    /// A heading on two lines keeps clear of the box above it; it was printed
    /// against that box's bottom rule on «Наклон».
    func testAHeadingOnTwoLinesKeepsClearOfTheBoxAbove() throws {
        let page = FormSections {
            FormSection("Какво") { Color.clear.frame(height: 44) }
            FormSection(Self.long) { Color.clear.frame(height: 44) }
        }
        .padding(16)
        let pixels = try Pixels(rendered(page))
        // Nearer the corner: the long heading covers most of its rule.
        let rules = self.rules(pixels, at: 18)
        XCTAssertEqual(rules.count, 4, "the boxes' rules: \(rules)")
        guard rules.count == 4 else { return }
        let columns = (pixels.width / 2 - 60)...(pixels.width / 2 + 60)
        let base = pixels.colour(x: 2, y: 2)
        let letters = try XCTUnwrap(((Int(rules[1] * Self.scale) + 6)..<pixels.height).first { y in
            columns.contains { pixels.differs(x: $0, y: y, from: base) }
        })
        XCTAssertGreaterThan(CGFloat(letters) / Self.scale - rules[1], 20, "the heading touches the box above")
        // Positive control: it did wrap, so its rule is further down.
        XCTAssertGreaterThan(rules[2] - rules[1], 36, "the long heading fitted on one line")
    }

    /// Where each rule runs, in points from the top: the marks on a column
    /// that crosses nothing else (the boxes are empty and the headings short).
    private func rules(_ pixels: Pixels, at along: CGFloat = 38) -> [CGFloat] {
        let x = Int((16 + OpenCornerEdge.gap + along) * Self.scale)
        let base = pixels.colour(x: 2, y: 2)
        var runs: [[Int]] = []
        for y in 0..<pixels.height where pixels.differs(x: x, y: y, from: base) {
            if let last = runs.last?.last, y - last <= 2 { runs[runs.count - 1].append(y) } else { runs.append([y]) }
        }
        return runs.map { CGFloat($0.reduce(0, +)) / CGFloat($0.count) / Self.scale }
    }

    private func assertApart(_ pixels: Pixels, _ name: String, file: StaticString = #filePath, line: UInt = #line) {
        let rules = self.rules(pixels)
        print("[between] \(name): rules at \(rules)")
        XCTAssertEqual(rules.count, 4, "\(name): two boxes have four rules: \(rules)", file: file, line: line)
        guard rules.count == 4 else { return }
        XCTAssertEqual(rules[2] - rules[1], 32, accuracy: 1, "\(name): the boxes are not the chosen distance apart",
                       file: file, line: line)
    }

    /// Down the first box's left side, from its top rule to its middle, the
    /// line only grows: it doesn't start again where the heading row ends.
    private func assertSidesFadeInOnce(_ pixels: Pixels, _ name: String,
                                       file: StaticString = #filePath, line: UInt = #line) {
        let rules = self.rules(pixels)
        guard rules.count == 4 else { return }
        let base = pixels.colour(x: 2, y: 2)
        let columns = Int(15.5 * Self.scale)...Int(17.5 * Self.scale)
        let ink = (Int(rules[0] * Self.scale)...Int((rules[0] + rules[1]) / 2 * Self.scale)).map { y in
            columns.map { x in zip(pixels.colour(x: x, y: y), base).map { abs($0 - $1) }.reduce(0, +) }.reduce(0, +)
        }
        XCTAssertGreaterThan(ink.max() ?? 0, 100, "positive control: the side is drawn", file: file, line: line)
        var peak = 0
        for (offset, value) in ink.enumerated() {
            XCTAssertGreaterThan(value, peak - 25, "\(name): the side thins again \(CGFloat(offset) / Self.scale) pt under the rule",
                                 file: file, line: line)
            peak = max(peak, value)
        }
    }

    private func rendered(_ view: some View) throws -> CGImage {
        let renderer = ImageRenderer(content: view
            .frame(width: Self.width)
            .background(Palette.Surface.page)
            .environment(\.colorScheme, .dark))
        renderer.scale = Self.scale
        return try Self.drawn(renderer)
    }

    /// The picture, asked for again when it came out blank. On a busy runner
    /// `ImageRenderer` once gave a page with nothing on it (CI 1626, on a commit
    /// that had passed in its pull request), which read as «no rules». A blank
    /// one says nothing about where the lines are; three are a failure of their
    /// own, and said to be.
    private static func drawn(_ renderer: ImageRenderer<some View>) throws -> CGImage {
        for _ in 0..<3 {
            let image = try XCTUnwrap(renderer.cgImage, "did not render")
            if try !Pixels(image).isBlank { return image }
            RunLoop.main.run(until: Date.now.addingTimeInterval(0.2))
        }
        XCTFail("the picture came out blank three times")
        throw CocoaError(.coderInvalidValue)
    }

    func testABlankPictureIsToldFromOneWithLines() throws {
        func pixels(_ view: some View) throws -> Pixels {
            try Pixels(XCTUnwrap(ImageRenderer(content: view.frame(width: 40, height: 40)).cgImage))
        }
        XCTAssertTrue(try pixels(Color.black).isBlank)
        XCTAssertFalse(try pixels(Color.black.overlay(Color.white.frame(height: 2))).isBlank)
    }

    /// On a window, because `ImageRenderer` doesn't draw a List.
    private func hosted(_ view: some View) throws -> CGImage {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: 0, width: Self.width, height: 480)
        window.overrideUserInterfaceStyle = .dark
        window.rootViewController = UIHostingController(rootView: view.background(Palette.Surface.page).ignoresSafeArea())
        window.isHidden = false
        defer { window.isHidden = true }
        window.layoutIfNeeded()
        // The heading tells the section its height after the first layout.
        RunLoop.main.run(until: Date.now.addingTimeInterval(0.5))
        let format = UIGraphicsImageRendererFormat()
        format.scale = Self.scale
        format.preferredRange = .standard
        let image = UIGraphicsImageRenderer(bounds: window.bounds, format: format).image { _ in
            window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
        }
        return try XCTUnwrap(image.cgImage)
    }

    // MARK: - The measuring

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
        let pixels = try Pixels(Self.drawn(renderer))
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

    /// One colour all over.
    var isBlank: Bool {
        let base = colour(x: 0, y: 0)
        return !(0..<height).contains { y in (0..<width).contains { differs(x: $0, y: y, from: base) } }
    }

    func colour(x: Int, y: Int) -> [Int] {
        let i = (y * width + x) * 4
        return [Int(bytes[i]), Int(bytes[i + 1]), Int(bytes[i + 2])]
    }

    func differs(x: Int, y: Int, from base: [Int]) -> Bool {
        zip(colour(x: x, y: y), base).map { abs($0 - $1) }.reduce(0, +) > 30
    }
}
