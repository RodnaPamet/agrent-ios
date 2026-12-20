import SwiftUI
import XCTest
@testable import Agrent

/// The logo's gold, as a gradient, everywhere gold is (owner, 2026-12-20).
///
/// Two halves. Every STOP of both gradients is measured, in every theme,
/// against what it is drawn on — a gradient is only as legible as its
/// palest stop. And the sources are read, so a screen cannot go back to the
/// flat accent where the gradient belongs.
final class GoldStyleTests: XCTestCase {

    // MARK: - Contrast, every stop

    func testEveryTextStopReadsOnThePageAndOnAFormsGround() {
        for theme in AgrentTheme.allCases {
            for stop in Palette.Gold.textStops(theme) {
                for ground in [AgrentColor.bgPage(theme), AgrentColor.bgMuted(theme)] {
                    XCTAssertGreaterThanOrEqual(Self.ratio(stop, ground), 4.5,
                                                "a \(theme) text stop under 4.5 on its ground")
                }
            }
        }
    }

    func testTheInkReadsOnEveryFillStop() {
        for theme in AgrentTheme.allCases {
            for stop in Palette.Gold.fillStops(theme) {
                XCTAssertGreaterThanOrEqual(Self.ratio(AgrentColor.contentInverted(theme), stop), 4.5,
                                            "onAccent under 4.5 on a \(theme) fill stop")
            }
        }
    }

    /// Positive control on the measuring: the web's own last dark stop,
    /// which this file says fails under the ink, does fail.
    func testTheMeasureCanFail() {
        let websDeepStop = Color(red: 0xA9 / 255, green: 0x76 / 255, blue: 0x0B / 255)
        XCTAssertLessThan(Self.ratio(AgrentColor.contentInverted(.dark), websDeepStop), 4.5)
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

    /// A line drawing flat gold where a gradient can go: as text or a glyph,
    /// a fill, a stroke, a background, or a section heading.
    static func drawsFlatGold(_ line: String) -> Bool {
        let code = line.trimmingCharacters(in: .whitespaces)
        guard !code.hasPrefix("//") else { return false }
        let patterns = [
            #"\.foregroundStyle\([^)]*Palette\.accent\s*[,)]"#,
            #"\.foregroundStyle\([^)]*\?\s*Palette\.accent\s*:"#,
            #"\.(fill|stroke|strokeBorder)\(Palette\.accent\s*[,)]"#,
            #"\.background\([^)]*Palette\.accent\s*[,)]"#,
            #"\.foregroundStyle\(Palette\.ListChrome\.header\)"#,
            #"\.buttonStyle\(\.borderedProminent\)"#,
        ]
        return patterns.contains { code.range(of: $0, options: .regularExpression) != nil }
    }

    func testTheDetectorFindsFlatGold() {
        XCTAssertTrue(Self.drawsFlatGold(".foregroundStyle(Palette.accent)"))
        XCTAssertTrue(Self.drawsFlatGold(".foregroundStyle(done ? Palette.accent : Palette.secondaryText)"))
        XCTAssertTrue(Self.drawsFlatGold("Capsule().fill(Palette.accent)"))
        XCTAssertTrue(Self.drawsFlatGold(".background(Palette.accent, in: Circle())"))
        XCTAssertTrue(Self.drawsFlatGold(".buttonStyle(.borderedProminent)"))
        // A single colour is still allowed where one is required.
        XCTAssertFalse(Self.drawsFlatGold(".tint(Palette.accent)"))
        XCTAssertFalse(Self.drawsFlatGold("renderer.strokeColor = UIColor(Palette.accent)"))
        XCTAssertFalse(Self.drawsFlatGold(".strokeBorder(Palette.accent.opacity(0.75), lineWidth: 1.5)"))
        XCTAssertFalse(Self.drawsFlatGold("// .foregroundStyle(Palette.accent) once"))
    }

    func testNoScreenDrawsFlatGoldWhereTheGradientGoes() {
        let sources = appSources()
        XCTAssertGreaterThan(sources.count, 100, "positive control: the app's sources were read")
        let gradientUses = sources.reduce(0) { $0 + $1.1.components(separatedBy: "Palette.Gold.").count - 1 }
        XCTAssertGreaterThan(gradientUses, 60, "positive control: the gradient is in use")
        let flat = sources.flatMap { file, text in
            text.split(separator: "\n").enumerated()
                .filter { Self.drawsFlatGold(String($0.element)) }
                .map { "\(file):\($0.offset + 1)" }
        }
        XCTAssertEqual(flat, [], "flat gold where the logo's gradient goes — use Palette.Gold.text / .fill or prominentButton()")
    }

    // MARK: - helpers

    private static func rgb(_ color: Color) -> [Double] {
        var (r, g, b, a): (CGFloat, CGFloat, CGFloat, CGFloat) = (0, 0, 0, 0)
        UIColor(color).getRed(&r, green: &g, blue: &b, alpha: &a)
        return [r, g, b].map(Double.init)
    }

    /// WCAG 2.x contrast of two opaque colours.
    static func ratio(_ a: Color, _ b: Color) -> Double {
        func linear(_ c: Double) -> Double { c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
        func luminance(_ c: [Double]) -> Double { 0.2126 * linear(c[0]) + 0.7152 * linear(c[1]) + 0.0722 * linear(c[2]) }
        let (la, lb) = (luminance(rgb(a)), luminance(rgb(b)))
        return (max(la, lb) + 0.05) / (min(la, lb) + 0.05)
    }
}
