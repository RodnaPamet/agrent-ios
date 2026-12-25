import Charts
import SwiftUI

/// The revamped Табло's three blocks (#671, owner 2026-11-17): "minimum text
/// and more graphs, including current weather and rainfall". Each shows a
/// chart and one number; the full sentence is for VoiceOver.

enum DashboardWords {
    static let noPlace = "Няма място за времето: разрешете местоположението или очертайте блок."
    static let rainSource = "Open-Meteo"
    static let ahead = "прогноза"
    static let rainByHour = "Валежи по часове, мм"
    /// The weather sheet's place line, opened from «Дом».
    static let nearYou = "Около вас"
    static let onTheFarm = "В стопанството"

    /// «12°».
    static func degrees(_ c: Double) -> String { "\(Int(c.rounded()))°" }
    /// «4 м/с».
    static func wind(_ ms: Double) -> String { "\(Int(ms.rounded())) м/с" }
    /// «42 мм».
    static func millimetres(_ mm: Double) -> String { "\(Num.text((mm * 10).rounded() / 10)) мм" }
}

/// Now, the next 48 hours' temperature (owner, 2026-12-03), and seven days:
/// temperature, conditions and wind, the curve, the same hours' rain (owner,
/// 2026-12-25), then the days as a strip of
/// icons with highs and lows.
struct WeatherCard: View {
    let report: WeatherReport
    let place: WeatherPlace.Point?
    /// What a tap on the curve does: the card's own tap is the caller's, and
    /// the chart takes its taps first.
    var onTap: (() -> Void)? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(DashboardWords.degrees(report.now.temperatureC))
                    .font(.system(size: 44, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                if let symbol = report.now.symbolName {
                    Image(systemName: symbol)
                        .symbolRenderingMode(.multicolor)
                        .font(.title)
                        .accessibilityHidden(true)
                }
                Spacer()
                Label(DashboardWords.wind(report.now.windMS), systemImage: "wind")
                    .font(.subheadline)
                    .foregroundStyle(Palette.secondaryText)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(nowSpoken)

            // The weather sheet's own chart (`TemperatureChart`), shorter:
            // the same hours, read with a finger the same way.
            if !report.hours.isEmpty {
                TemperatureChart(hours: report.hours, height: 110, onTap: onTap)
                // The same hours' rain under it (owner, 2026-12-25). On two
                // dry days it is one sentence, which needs no title.
                VStack(alignment: .leading, spacing: 4) {
                    if WeatherWords.isWet(report.hours) {
                        Text(DashboardWords.rainByHour)
                            .font(.caption)
                            .foregroundStyle(Palette.secondaryText)
                    }
                    RainChart(hours: report.hours, height: 80, onTap: onTap)
                }
            }

            // EVERY DAY THE FORECAST HAS, SCROLLED SIDEWAYS (owner, 2026-12-06,
            // #733): seven squeezed into the card's width before, and the row
            // opened things. It opens nothing now — the curve above opens the
            // weather — and a finger moves it along to the tenth day.
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 0) {
                ForEach(report.days) { day in
                    VStack(spacing: 4) {
                        Text(BgDate.weekdayShort(day.date))
                            .font(.caption2)
                            .foregroundStyle(Palette.secondaryText)
                        Image(systemName: day.symbolName ?? "cloud")
                            .symbolRenderingMode(.multicolor)
                            .font(.body)
                            .frame(height: 20)
                        Text(DashboardWords.degrees(day.highC)).font(.caption.weight(.semibold))
                        Text(DashboardWords.degrees(day.lowC)).font(.caption2).foregroundStyle(Palette.secondaryText)
                    }
                    .frame(width: Self.dayWidth)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(daySpoken(day))
                }
                }
            }
            WeatherAttribution(attribution: report.attribution)
        }
    }

    /// One day's column: five and a bit on a phone's width, so the row
    /// shows it scrolls.
    static let dayWidth: CGFloat = 60

    private var nowSpoken: String {
        A11y.sentence([
            "Сега \(DashboardWords.degrees(report.now.temperatureC))",
            "вятър \(DashboardWords.wind(report.now.windMS))",
            place?.isPhone == true ? "около вас" : "в стопанството",
        ])
    }

    private func daySpoken(_ day: WeatherReport.Day) -> String {
        A11y.sentence([
            BgDate.weekdayDay(day.date),
            "до \(DashboardWords.degrees(day.highC))",
            "от \(DashboardWords.degrees(day.lowC))",
            "вероятност за валеж \(Int((day.precipitationChance * 100).rounded())) процента",
        ])
    }
}

/// 30 days measured, 7 ahead lighter, and the 30-day total.
struct RainfallCard: View {
    let rainfall: Rainfall
    /// What a tap on the bars does: «Дом» opens the weather sheet.
    var onTap: (() -> Void)? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(DashboardWords.millimetres(rainfall.measuredTotal))
                .font(.title2.weight(.semibold))
                .monospacedDigit()
            Chart(rainfall.days) { day in
                BarMark(x: .value("Ден", day.date, unit: .day), y: .value("мм", day.millimetres))
                    .foregroundStyle(day.isForecast ? Palette.accent.opacity(0.35) : Palette.accent)
            }
            .chartXAxis {
                AxisMarks(values: .stride(by: .day, count: 7)) { value in
                    AxisGridLine()
                    AxisValueLabel {
                        if let date = value.as(Date.self) { Text(BgDate.dayMonthShort(date)) }
                    }
                }
            }
            .frame(height: 120)
            .chartScrub(dates: rainfall.days.map(\.date), label: spoken, onTap: onTap) { date in
                guard let day = rainfall.days.first(where: { $0.date == date }) else { return nil }
                return ChartReading(date: date, title: BgDate.dayMonth(date), values: [
                    .init(text: day.isForecast
                          ? "\(DashboardWords.millimetres(day.millimetres)), \(DashboardWords.ahead)"
                          : DashboardWords.millimetres(day.millimetres)),
                ])
            }
            Text(DashboardWords.rainSource)
                .font(.caption2)
                .foregroundStyle(Palette.secondaryText)
        }
    }

    private var spoken: String {
        let ahead = rainfall.days.filter(\.isForecast).reduce(0) { $0 + $1.millimetres }
        return "Валежи за последните 30 дни \(DashboardWords.millimetres(rainfall.measuredTotal)). "
            + "Прогноза за следващите 7 дни \(DashboardWords.millimetres(ahead))."
    }
}

/// The farm's crops, two to a row: a 3-month line and the latest price.
struct CropPriceTiles: View {
    let tiles: [CropPriceTile]
    /// A tile opens «Тенденции» on its crop (owner, 2026-12-03).
    var onOpen: ((ChartableCommodity) -> Void)? = nil

    /// The tiles two by two, in their order; the last row may hold one.
    static func rows(_ tiles: [CropPriceTile]) -> [[CropPriceTile]] {
        stride(from: 0, to: tiles.count, by: 2).map { Array(tiles[$0..<min($0 + 2, tiles.count)]) }
    }

    /// PLAIN STACKS, NEVER A LAZY GRID. This is one row of «Дом»'s `List`,
    /// and a lazy grid draws only the cells it takes to be on screen. Inside
    /// a list's row it can take that wrong: the grid kept the height of four
    /// tiles and drew two, with a hole over them (owner, 2026-12-25). There
    /// are four tiles at most, so there is nothing to save by being lazy.
    var body: some View {
        VStack(spacing: 12) {
            ForEach(Self.rows(tiles), id: \.first?.id) { row in
                HStack(alignment: .top, spacing: 12) {
                    ForEach(row) { tile in
                        CropPriceTileView(tile: tile, onOpen: onOpen.map { open in { open(tile.commodity) } })
                    }
                    // A tile alone in its row keeps half the width.
                    if row.count == 1 {
                        Color.clear.frame(maxWidth: .infinity, maxHeight: 0)
                    }
                }
            }
        }
    }
}

private struct CropPriceTileView: View {
    let tile: CropPriceTile
    let onOpen: (() -> Void)?

    private var lead: PriceSeries? { tile.state.value?.lead }
    /// «Пшеница», never `wheat`: the app's one crop vocabulary.
    private var name: String { CommodityName.canonical(tile.commodity.rawValue) ?? tile.commodity.label }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(name)
                .font(.subheadline.weight(.medium))
                .lineLimit(1)
            if let lead, let latest = lead.points.last {
                Text(lead.headline(latest.price))
                    .font(.footnote.weight(.semibold))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                let points = lead.points.compactMap { p in
                    BgDate.parseISODay(p.date).map { (date: $0, price: p.price) }
                }
                Chart(points, id: \.date) { point in
                    LineMark(x: .value("Ден", point.date), y: .value("Цена", point.price))
                        .foregroundStyle(Palette.Gold.text)
                        .interpolationMethod(.monotone)
                }
                .chartXAxis(.hidden)
                .chartYAxis(.hidden)
                .chartYScale(domain: .automatic(includesZero: false))
                .frame(height: 44)
                // Read with a finger like the full chart; the tile as a
                // whole is the VoiceOver element, and «Тенденции» is where
                // VoiceOver steps through the days.
                .chartScrub(dates: points.map(\.date), label: spoken, onTap: onOpen) { date in
                    guard let point = points.first(where: { $0.date == date }) else { return nil }
                    return ChartReading(date: date, title: BgDate.dayMonthShort(date),
                                        values: [.init(text: Num.text(point.price), y: point.price)])
                }
            } else if tile.state.isFailed {
                Text("—").foregroundStyle(Palette.secondaryText)
            } else {
                ProgressView().frame(maxWidth: .infinity, minHeight: 60)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.Surface.card, in: RoundedRectangle(cornerRadius: 12))
        .contentShape(RoundedRectangle(cornerRadius: 12))
        .onTapGesture { onOpen?() }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken)
        .modifier(OpensTrends(onOpen: onOpen))
    }

    private var spoken: String {
        guard let lead, let latest = lead.points.last else { return name }
        return A11y.sentence([name, lead.headline(latest.price), SeriesSource.name(of: lead)])
    }
}

/// A tile that opens «Тенденции» is a button to VoiceOver, Voice Control and
/// Switch Control too, with the screen it opens as its hint.
private struct OpensTrends: ViewModifier {
    let onOpen: (() -> Void)?

    func body(content: Content) -> some View {
        if let onOpen {
            content
                .accessibilityAddTraits(.isButton)
                .accessibilityHint("Отваря Тенденции")
                .accessibilityAction { onOpen() }
        } else {
            content
        }
    }
}
