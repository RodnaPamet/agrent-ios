import XCTest
@testable import Agrent

/// EVERY CHART IS READ WITH A FINGER (owner, 2026-12-03): «all curves in a
/// graph need to be able to be navigated with a finger, like the price
/// curve — make it a ratchet».
///
/// Each `Chart` the app draws must carry `.chartScrub(…)` (`ChartScrub.swift`)
/// — hold, then slide, and the point under the finger shows its value; for
/// VoiceOver, a swipe steps through the points. Read from the source, as a
/// SwiftUI gesture has no runtime hook a unit test can reach, file by file:
/// a file's charts and its `.chartScrub(` calls must be equal, unless the
/// file is in `exempt` with the number of charts it may leave plain and why.
///
/// THE RATCHET is that equality, in both directions: a new chart without a
/// scrub fails, and so does an exempt chart that gained one while its entry
/// stayed — the entry must go down with it, so the list only shrinks.
final class ChartScrubRatchetTests: XCTestCase {
    /// Charts a file may leave unscrubbed, and why. Shrink-only.
    private static let exempt: [String: (count: Int, reason: String)] = [
        "Agrent/Calculator/CostCharts.swift": (1, """
            `CostTypeTotalsChart`: bars by type, not a curve over time, and \
            every bar already carries its amount at its end — there is \
            nothing for a finger to read that is not written.
            """),
    ]

    private static var root: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
    }

    /// The app's Swift sources, relative to the repository.
    private static func sources() throws -> [(path: String, text: String)] {
        let app = root.appendingPathComponent("Agrent")
        guard let walk = FileManager.default.enumerator(at: app, includingPropertiesForKeys: nil) else { return [] }
        var found: [(String, String)] = []
        for case let url as URL in walk where url.pathExtension == "swift" {
            let relative = String(url.path.dropFirst(root.path.count + 1))
            found.append((relative, try String(contentsOf: url, encoding: .utf8)))
        }
        return found
    }

    /// The source without `//` comments, so a comment that mentions a chart
    /// is not one.
    static func code(_ raw: String) -> String {
        raw.replacingOccurrences(of: #"(?m)(^|\s)//.*$"#, with: "$1", options: .regularExpression)
    }

    /// `Chart {` and `Chart(` — Swift Charts' view — and not `ChartReading(`,
    /// `CostMonthsChart(` or `TemperatureChart(`, which are other names.
    static func charts(in raw: String) -> Int {
        count(#"(?<![A-Za-z0-9_.])Chart\s*[({]"#, in: code(raw))
    }

    static func scrubs(in raw: String) -> Int {
        count(#"\.chartScrub\("#, in: code(raw))
    }

    private static func count(_ pattern: String, in text: String) -> Int {
        let regex = try! NSRegularExpression(pattern: pattern)
        return regex.numberOfMatches(in: text, range: NSRange(text.startIndex..., in: text))
    }

    func testEveryChartIsReadWithAFinger() throws {
        let files = try Self.sources()
        let withCharts = files.filter { Self.charts(in: $0.text) > 0 }

        // Positive controls: the walk found the app, and the charts that
        // exist today — the price curve the owner named first.
        XCTAssertGreaterThan(files.count, 100, "the walk did not find the app's sources")
        let paths = Set(withCharts.map(\.path))
        for known in ["Agrent/Trends/TrendsView.swift", "Agrent/Weather/PressureChart.swift",
                      "Agrent/Weather/TemperatureChart.swift", "Agrent/Weather/RainChart.swift", "Agrent/Weather/RainfallChart.swift",
                      "Agrent/FarmRisk/RiskTrendView.swift",
                      "Agrent/Dashboard/DashboardGlance.swift"] {
            XCTAssertTrue(paths.contains(known), "\(known) has a chart the scan does not see")
        }
        let total = withCharts.reduce(0) { $0 + Self.charts(in: $1.text) }
        print("[chart-scrub] \(total) charts in \(withCharts.count) files")
        XCTAssertGreaterThanOrEqual(total, 12, "the scan sees fewer charts than the app draws")

        for file in withCharts {
            let plain = Self.charts(in: file.text) - Self.scrubs(in: file.text)
            let allowed = Self.exempt[file.path]?.count ?? 0
            XCTAssertEqual(plain, allowed, """
                \(file.path): \(plain) chart(s) without `.chartScrub(…)`, \(allowed) allowed. \
                Every chart is read with a finger (owner, 2026-12-03); if one now is, lower \
                its entry in `exempt`.
                """)
        }
        for path in Self.exempt.keys {
            XCTAssertTrue(paths.contains(path), "\(path) is exempted but draws no chart any more")
        }
    }

    /// The hold is UIKit's, never SwiftUI's. SwiftUI's long press sequenced
    /// before a drag kept a drag that STARTED on a chart from scrolling a
    /// `List` — measured on the weather sheet, 2026-12-03, by A11yShots'
    /// `testWeatherSheet`, which is not in CI. So this is.
    func testAScrollThatStartsOnAChartStillScrolls() throws {
        let url = Self.root.appendingPathComponent("Agrent/Design/ChartScrub.swift")
        let source = Self.code(try String(contentsOf: url, encoding: .utf8))
        XCTAssertTrue(source.contains("UILongPressGestureRecognizer"), "positive control: the hold is UIKit's")
        XCTAssertTrue(source.contains("tap.require(toFail: press)"), "a tap must wait for the hold to fail")
        XCTAssertFalse(source.contains("LongPressGesture("), "a SwiftUI long press stops the page scrolling")
        XCTAssertFalse(source.contains("DragGesture("), "a SwiftUI drag on a chart takes the page's scroll")
    }

    /// The counters, on sources written to fool them.
    func testTheCountersSeeChartsAndOnlyCharts() {
        let source = """
            Chart { LineMark() }
            Chart(points) { p in BarMark() }
            // Chart { a comment }
            ChartReading(date: d, title: "", values: [])
            CostMonthsChart(months: m)
            TemperatureChart(hours: h)
            .chartScrub(dates: d, label: "") { _ in nil }
            """
        XCTAssertEqual(Self.charts(in: source), 2)
        XCTAssertEqual(Self.scrubs(in: source), 1)
    }

    /// The finger's rules: the nearest point, VoiceOver's steps, and the
    /// card away from the finger.
    func testTheHeldPointIsARealOne() {
        let day: TimeInterval = 86_400
        let dates = (0..<4).map { Date(timeIntervalSince1970: Double($0) * day) }
        XCTAssertEqual(ChartScrub.nearest(to: Date(timeIntervalSince1970: 1.4 * day), in: dates), dates[1])
        XCTAssertEqual(ChartScrub.nearest(to: Date(timeIntervalSince1970: 1.6 * day), in: dates), dates[2])
        XCTAssertNil(ChartScrub.nearest(to: dates[0], in: []))

        XCTAssertEqual(ChartScrub.step(from: nil, by: 1, in: dates), dates[3], "the first swipe is the latest point")
        XCTAssertEqual(ChartScrub.step(from: dates[3], by: 1, in: dates), dates[3], "the ends hold")
        XCTAssertEqual(ChartScrub.step(from: dates[0], by: -1, in: dates), dates[0])
        XCTAssertEqual(ChartScrub.step(from: dates[1], by: 1, in: dates), dates[2])
        XCTAssertNil(ChartScrub.step(from: nil, by: 1, in: []))
        XCTAssertEqual(ChartScrub.step(from: nil, by: 1, in: dates, startsAtFirst: true), dates[0], "a forecast starts now")
        XCTAssertEqual(ChartScrub.step(from: dates[0], by: 1, in: dates, startsAtFirst: true), dates[1])

        // Left half: the card goes right of the line; right half: left.
        XCTAssertEqual(ChartScrub.cardLeading(x: 50, width: 300, card: 80), 58)
        XCTAssertEqual(ChartScrub.cardLeading(x: 250, width: 300, card: 80), 162)
        // Never out of the plot, even when it does not fit beside the line.
        XCTAssertEqual(ChartScrub.cardLeading(x: 140, width: 150, card: 80), 52)
        XCTAssertEqual(ChartScrub.cardLeading(x: 10, width: 60, card: 80), 0)
    }
}
