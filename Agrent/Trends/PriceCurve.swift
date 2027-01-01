import Foundation

/// Тенденции's curve and how far it can be slid (owner, 2026-12-31: «crop
/// prices curve needs to be swipable left and right like the weather
/// temperature curve»).
///
/// It rests on the chosen period, ending at the last price, and slides back
/// over the periods before it. МЗХ's own prices begin in November 2026, so
/// before the source that leads stand the older ones, each in its own line and
/// under its own name (owner, 2027-01-01). They never touch: a price from one
/// source is not joined to another's, and months nobody published stay empty.
struct PriceCurve: Equatable, Sendable {
    struct Point: Equatable, Sendable {
        let day: Date
        let price: Double
    }

    struct Line: Equatable, Sendable, Identifiable {
        let series: PriceSeries
        let points: [Point]
        let leads: Bool
        var id: String { series.id }
    }

    /// The source that leads, then the older ones, newest first.
    let lines: [Line]
    /// What shows at rest.
    let start: Date
    let end: Date
    /// As far as it slides; `start` when there is nothing before it.
    let earliest: Date

    /// Periods to slide back over. A chart wider than a layer may be is not
    /// drawn at all (`TemperatureChart.hourWidth`), and a scale that holds ten
    /// years of prices flattens this one; «Всички» has them all.
    static let back = 4

    var days: Double { Self.days(start, end) }
    var pastDays: Double { Self.days(earliest, start) }

    private static func days(_ from: Date, _ to: Date) -> Double { max(to.timeIntervalSince(from) / 86_400, 0) }

    /// nil when the source that leads has no dated price.
    init?(lead: PriceSeries, among all: [PriceSeries], range: PriceRange) {
        // The long answer may be an older one, kept on the phone: the period's
        // own prices are laid over it.
        let longer = all.first { $0.id == lead.id && $0.currency == lead.currency && $0.unit == lead.unit }
        let own = Self.points(longer.map { $0.points + lead.points } ?? lead.points)
        guard let last = own.last?.day, var edge = own.first?.day else { return nil }

        var lines = [Line(series: lead, points: own, leads: true)]
        for older in PriceChoice.older(than: lead, in: all) {
            let before = Self.points(older.points).filter { $0.day < edge }
            guard let first = before.first?.day else { continue }
            lines.append(Line(series: older, points: before, leads: false))
            edge = first
        }

        var start = range.days.map { last.addingTimeInterval(-Double($0) * 86_400) } ?? edge
        let period = last.timeIntervalSince(start)
        let hasMore = edge < start
        if !hasMore { start = edge }
        guard start < last else {
            // One price: room for its date on both sides.
            (self.lines, self.start, self.end) = (lines, last.addingTimeInterval(-7 * 86_400), last.addingTimeInterval(7 * 86_400))
            earliest = self.start
            return
        }
        // Room for a dot at an end of the line.
        let room = last.timeIntervalSince(start) * 0.02
        self.lines = lines
        self.start = hasMore ? start : start.addingTimeInterval(-room)
        end = last.addingTimeInterval(room)
        earliest = hasMore ? max(edge.addingTimeInterval(-room), start.addingTimeInterval(-period * Double(Self.back))) : self.start
    }

    /// Dated, in order, one a day.
    private static func points(_ points: [PricePoint]) -> [Point] {
        Dictionary(points.compactMap { point in point.day.map { ($0, point.price) } }, uniquingKeysWith: { $1 })
            .map { Point(day: $0.key, price: $0.value) }
            .sorted { $0.day < $1.day }
    }

    /// The prices between two days, with one more at each end so a line runs
    /// on past the edge rather than stopping short of it.
    static func around(_ points: [Point], from: Date, to: Date) -> [Point] {
        guard let first = points.firstIndex(where: { $0.day >= from }) ?? points.indices.last,
              let last = points.lastIndex(where: { $0.day < to }) else { return [] }
        let low = max(first - 1, 0), high = min(last + 1, points.count - 1)
        return low <= high ? Array(points[low...high]) : []
    }

    /// Every price that can be slid to, with a margin so none is drawn on the
    /// frame. Fitted and not from zero: the question is how they moved.
    var domain: ClosedRange<Double> {
        let prices = lines.flatMap(\.points).filter { $0.day >= earliest && $0.day <= end }.map(\.price)
        guard let low = prices.min(), let high = prices.max() else { return 0...1 }
        guard high > low else { return (low - 1)...(high + 1) }
        let margin = (high - low) * 0.12
        return (low - margin)...(high + margin)
    }

    /// Dots where a line alone would say little: one to a handful of prices.
    static func showsDots(_ count: Int) -> Bool { count > 0 && count <= 6 }

    /// The days marked under the chart, by how long the period is: Mondays,
    /// months, quarters, years. The same days whichever part is drawn.
    static func marks(from: Date, to: Date, days: Double, calendar: Calendar = .current) -> [Date] {
        let years = max(Int((days / 365 / 5).rounded(.up)), 1)
        let next: (Date) -> Date? = { day in
            if days <= 45 { return calendar.date(byAdding: .day, value: 7, to: day) }
            return calendar.date(byAdding: .month, value: days <= 120 ? 1 : days <= 500 ? 3 : 12 * years, to: day)
        }
        // A Monday, and the first of January, from before any price.
        guard var day = calendar.date(from: DateComponents(year: 1990, month: 1, day: 1)) else { return [] }
        var marks: [Date] = []
        while day < to {
            if day >= from { marks.append(day) }
            guard let following = next(day), following > day else { break }
            day = following
        }
        return marks
    }
}

extension PriceRange {
    /// nil: all there is.
    var days: Int? {
        switch self {
        case .month1: 30
        case .month3: 91
        case .year1: 365
        case .all: nil
        }
    }
}
