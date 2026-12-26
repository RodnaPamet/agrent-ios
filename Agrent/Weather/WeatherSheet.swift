import Charts
import SwiftUI

/// «Времето» for a block (#551, owner 2026-11-06): "show the winds and the
/// cyclones dynamics", from Apple's WeatherKit (the owner's choice over a
/// weather map).
///
/// ── What it shows, in this order ──
///
/// 1. «Сега»: the wind in m/s and where it comes from, its gusts, the
///    pressure and where it is heading, in words: falling usually means a
///    low (a cyclone) is coming in, rising a high.
/// 2. Apple's alerts for the place, where it has any.
/// 3. Ten days of temperature by the hour, slid sideways, with a dashed 0°
///    line when the hours come near frost: first of the charts, the owner's
///    order (2026-12-03, #713). Then the same hours' rain, a bar an hour,
///    and the rain by the day, 30 measured and 7 ahead (off «Дом» and onto
///    this page, owner, 2026-12-26). Then 48 hours of wind and gusts, then
///    of pressure: a dip in the pressure line IS the low passing, which is
///    the "dynamics" a point forecast can show without a map.
/// 4. Ten days.
/// 5. Apple Weather's mark and its sources' link, which the service
///    requires beside its data.
///
/// ── The sky (owner, 2026-12-26) ──
///
/// The page's background is the weather now (`SkyBackground`), and the
/// figures stand on dark cards over it. The page is ALWAYS in the dark arm,
/// «Слънце» included: one set of skies, and white on it, measured once.
///
/// ── The place ──
///
/// Opened from «Дом» it is on the place «Дом» shows, and carries the same
/// dropdown (`HomeWeatherPage`); opened from a block's map it is that
/// block's.
struct WeatherSheet: View {
    /// The block's name, for the title row.
    let place: String
    let latitude: Double
    let longitude: Double
    var choices: WeatherPlacePicker.Choices? = nil
    var source: any WeatherSource = WeatherSources.current
    var rainSource: any RainfallSource = RainfallSources.current

    @State private var state: LoadState<WeatherReport> = .loading
    @State private var rainfall: LoadState<Rainfall> = .loading
    /// The last sky shown. Kept while another place loads, so the page does
    /// not blink to a bare background in between.
    @State private var sky: Sky?
    /// The last place asked about: an answer for another one is dropped.
    @State private var asked: WeatherPlace.Point?
    @Environment(\.dismiss) private var dismiss

    /// The wind and the pressure stay at two days.
    private static let shortHours = 48

    private var point: WeatherPlace.Point {
        .init(latitude: latitude, longitude: longitude, isPhone: false)
    }

    var body: some View {
        NavigationStack {
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background { background }
                .inlineTitle("Времето")
                // The bar in the sky's top colour, so the two meet unseen.
                .toolbarBackground(sky.map { Palette.SkyTones.top($0) } ?? Palette.Surface.page, for: .navigationBar)
                .toolbarBackground(.visible, for: .navigationBar)
                .floatingClose { dismiss() }
                .task(id: point) {
                    state = .loading
                    rainfall = .loading
                    await load()
                }
        }
        // This sheet alone, whatever «Тема» says.
        .preferredColorScheme(.dark)
        // A link or a notification closes it to show where it leads (#714).
        .closesForRoutes()
    }

    @ViewBuilder
    private var background: some View {
        if let sky {
            SkyBackground(sky: sky).ignoresSafeArea(edges: .bottom)
        } else {
            Palette.Surface.page.ignoresSafeArea(edges: .bottom)
        }
    }

    private func load() async {
        let point = self.point
        asked = point
        async let forecast: Void = loadReport(point)
        async let rain: Void = loadRainfall(point)
        _ = await (forecast, rain)
    }

    private func loadReport(_ point: WeatherPlace.Point) async {
        do {
            let report = try await source.report(latitude: point.latitude, longitude: point.longitude)
            guard asked == point else { return }
            sky = report.now.sky
            state = .loaded(report, .fresh)
        } catch {
            // A request dropped for another place is not a failure.
            guard !Task.isCancelled, asked == point else { return }
            // WeatherKit's errors are English, and the owner's rule is no
            // English prose: one Bulgarian sentence, and «Опитай пак».
            // On the plain page: its words are not measured on a sky.
            sky = nil
            state = .failed("Времето не може да се зареди в момента.")
        }
    }

    /// Its own request and its own failure: Open-Meteo being down must not
    /// take Apple's forecast off the page, nor the other way round.
    private func loadRainfall(_ point: WeatherPlace.Point) async {
        do {
            let read = try await rainSource.rainfall(latitude: point.latitude, longitude: point.longitude)
            guard asked == point else { return }
            rainfall = .loaded(read, .fresh)
        } catch {
            guard !Task.isCancelled, asked == point, rainfall.value == nil else { return }
            rainfall = .failed(RainfallWords.failed)
        }
    }

    /// The place stands over all three states: with a dropdown it is the way
    /// to another place, which a failure must not take away.
    @ViewBuilder
    private var content: some View {
        switch state {
        case .loading:
            VStack(spacing: 0) {
                placeLine
                ProgressView { Text("Зареждане…").foregroundStyle(.primary) }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .padding(.horizontal, 16)
        case .failed(let message):
            VStack(spacing: 0) {
                placeLine
                ErrorState(message: message) { await load() }
            }
            .padding(.horizontal, 16)
        case .loaded(let report, _):
            ScrollView {
                VStack(spacing: 12) {
                    header(report.now)
                    card { nowSection(report) }
                    if !report.alerts.isEmpty { card { alertsSection(report.alerts) } }
                    if !report.hours.isEmpty {
                        card { temperatureChart(report.hours) }
                        card { rainChart(report.hours) }
                    }
                    card { rainfallChart }
                    if !report.hours.isEmpty {
                        card { windChart(Array(report.hours.prefix(Self.shortHours))) }
                        card { pressureChart(Array(report.hours.prefix(Self.shortHours))) }
                    }
                    if !report.days.isEmpty { card { daysSection(report.days) } }
                    card { WeatherAttribution(attribution: report.attribution) }
                }
                .padding(.horizontal, 16)
                // Clear of «Затвори», lower left.
                .padding(.bottom, 80)
            }
            .refreshable { await PullToRefresh.bounded { await load() } }
        }
    }

    private func card<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) { content() }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
            .background(Palette.SkyTones.card, in: RoundedRectangle(cornerRadius: 16))
    }

    // MARK: - The place, and now in one glance

    @ViewBuilder
    private var placeLine: some View {
        if let choices, !choices.places.isEmpty {
            WeatherPlacePicker(choices: choices, onSky: true)
        } else {
            Text(place)
                .font(.subheadline.weight(.semibold))
                .frame(minHeight: 44)
        }
    }

    /// The place, the temperature, and the sky in a word, on the sky itself.
    /// White, never the page's secondary colour: the contrast was measured
    /// for white.
    private func header(_ now: WeatherReport.Now) -> some View {
        VStack(spacing: 0) {
            placeLine
            VStack(spacing: 0) {
                Text(DashboardWords.degrees(now.temperatureC))
                    .font(.system(size: 64, weight: .light, design: .rounded))
                    .monospacedDigit()
                Text(now.sky.words)
                    .font(.title3)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(A11y.sentence(["Сега \(DashboardWords.degrees(now.temperatureC))", now.sky.words]))
        }
        .foregroundStyle(.primary)
        .padding(.bottom, 12)
    }

    // MARK: - Now

    @ViewBuilder
    private func nowSection(_ report: WeatherReport) -> some View {
        let now = report.now
        SectionTitle("Сега")
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            windArrow(now.windFromDegrees)
            VStack(alignment: .leading, spacing: 2) {
                Text("\(WeatherWords.speed(now.windMS)) от \(WeatherWords.compass(now.windFromDegrees))")
                    .font(.title3.weight(.semibold))
                if let gust = now.gustMS {
                    Text("Пориви до \(WeatherWords.speed(gust))")
                        .font(.subheadline)
                        .foregroundStyle(Palette.secondaryText)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(A11y.sentence([
            "Вятър \(WeatherWords.speed(now.windMS)) от \(WeatherWords.compassSpoken(now.windFromDegrees))",
            now.gustMS.map { "пориви до \(WeatherWords.speed($0))" },
        ]))
        VStack(alignment: .leading, spacing: 4) {
            Text("Налягане \(WeatherWords.pressure(now.pressureHPa))")
                .font(.headline)
            if let words = WeatherWords.trend(now.pressureTrend) {
                Text(words)
                    .font(.subheadline)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let change = WeatherWords.pressureChange(report.hours) {
                Text("Прогноза: \(WeatherWords.changeText(change))")
                    .font(.subheadline)
                    .foregroundStyle(WeatherWords.isSharpFall(change) ? Palette.warning : Palette.secondaryText)
            }
        }
        .accessibilityElement(children: .combine)
        Text("Влажност \(WeatherWords.percent(now.humidity))")
            .font(.subheadline)
            .foregroundStyle(Palette.secondaryText)
    }

    /// Where the wind blows TO, as the eye reads a wind arrow. Spoken in
    /// words beside it, so hidden.
    private func windArrow(_ fromDegrees: Double) -> some View {
        Image(systemName: "arrow.up")
            .font(.title2)
            .foregroundStyle(Palette.Gold.text)
            .rotationEffect(.degrees(fromDegrees + 180))
            .accessibilityHidden(true)
    }

    // MARK: - Alerts

    @ViewBuilder
    private func alertsSection(_ alerts: [WeatherReport.Alert]) -> some View {
        SectionTitle("Предупреждения")
        ForEach(alerts) { alert in
            VStack(alignment: .leading, spacing: 4) {
                Text(WeatherWords.alertTitle(alert.summary))
                    .font(.headline)
                    .foregroundStyle(Palette.warning)
                MetaRow {
                    Text(alert.severity)
                    MetaSeparator()
                    Text(alert.source)
                }
                .font(.footnote)
                .foregroundStyle(Palette.secondaryText)
                if let url = alert.detailsURL {
                    Link("Подробности", destination: url)
                        .font(.footnote)
                        .accessibilityInputLabels(A11y.spokenNames("Подробности", "Details"))
                }
            }
        }
    }

    // MARK: - The charts

    /// The shared chart (`TemperatureChart`), which «Дом» draws too.
    @ViewBuilder
    private func temperatureChart(_ hours: [WeatherReport.Hour]) -> some View {
        SectionTitle("Температура по часове")
        TemperatureChart(hours: hours)
    }

    @ViewBuilder
    private func rainChart(_ hours: [WeatherReport.Hour]) -> some View {
        SectionTitle("Валежи по часове, мм")
        RainChart(hours: hours)
    }

    @ViewBuilder
    private var rainfallChart: some View {
        SectionTitle("Валежи по дни, мм")
        switch rainfall {
        case .loading:
            ProgressView()
                .frame(maxWidth: .infinity, minHeight: 140)
                .accessibilityLabel("Зареждане на валежите")
        case .failed(let message):
            Text(message)
                .font(.footnote)
                .foregroundStyle(Palette.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
        case .loaded(let rainfall, _):
            RainfallChart(rainfall: rainfall)
        }
    }

    @ViewBuilder
    private func windChart(_ hours: [WeatherReport.Hour]) -> some View {
        SectionTitle("Вятър, 48 часа")
        Chart {
            ForEach(hours) { hour in
                LineMark(x: .value("Дата", hour.date), y: .value("м/с", hour.windMS),
                         series: .value("Вид", "Вятър"))
                    .foregroundStyle(by: .value("Вид", "Вятър"))
                    .interpolationMethod(.monotone)
                if let gust = hour.gustMS {
                    LineMark(x: .value("Дата", hour.date), y: .value("м/с", gust),
                             series: .value("Вид", "Пориви"))
                        .foregroundStyle(by: .value("Вид", "Пориви"))
                        .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
                        .interpolationMethod(.monotone)
                }
            }
        }
        .chartForegroundStyleScale(["Вятър": Palette.ChartSeries.colors[0], "Пориви": Palette.ChartSeries.colors[1]])
        .chartXAxis {
            AxisMarks(values: .stride(by: .hour, count: 12)) { value in
                AxisGridLine()
                if let date = value.as(Date.self) {
                    AxisValueLabel {
                        Text(BgDate.hourMark(date)).font(.caption2).axisLabelScaling()
                    }
                }
            }
        }
        .chartYAxis { numberAxis }
        .frame(height: 180)
        .chartScrub(dates: hours.map(\.date), label: windSummary(hours), startsAtFirst: true) { date in
            guard let hour = hours.first(where: { $0.date == date }) else { return nil }
            return ChartReading(date: date, title: BgDate.weekdayHour(date), values: [
                .init(text: "Вятър \(WeatherWords.speed(hour.windMS))", y: hour.windMS,
                      color: Palette.ChartSeries.colors[0]),
                hour.gustMS.map { .init(text: "Пориви \(WeatherWords.speed($0))", y: $0,
                                        color: Palette.ChartSeries.colors[1]) },
            ].compactMap { $0 })
        }
    }

    @ViewBuilder
    private func pressureChart(_ hours: [WeatherReport.Hour]) -> some View {
        SectionTitle("Налягане, 48 часа")
        let values = hours.map(\.pressureHPa)
        Chart {
            ForEach(hours) { hour in
                LineMark(x: .value("Дата", hour.date), y: .value("hPa", hour.pressureHPa))
                    .foregroundStyle(Palette.Gold.text)
                    .interpolationMethod(.monotone)
            }
        }
        // Fitted, not from zero: a low is a few hPa, invisible on 0…1030.
        .chartYScale(domain: ((values.min() ?? 1000) - 2)...((values.max() ?? 1030) + 2))
        .chartXAxis {
            AxisMarks(values: .stride(by: .hour, count: 12)) { value in
                AxisGridLine()
                if let date = value.as(Date.self) {
                    AxisValueLabel {
                        Text(BgDate.hourMark(date)).font(.caption2).axisLabelScaling()
                    }
                }
            }
        }
        .chartYAxis { numberAxis }
        .frame(height: 160)
        .chartScrub(dates: hours.map(\.date), label: pressureSummary(hours), startsAtFirst: true) { date in
            guard let hour = hours.first(where: { $0.date == date }) else { return nil }
            return ChartReading(date: date, title: BgDate.weekdayHour(date),
                                values: [.init(text: WeatherWords.pressure(hour.pressureHPa), y: hour.pressureHPa)])
        }
    }

    private var numberAxis: some AxisContent {
        AxisMarks(values: .automatic(desiredCount: 4)) { value in
            AxisGridLine()
            if let number = value.as(Double.self) {
                AxisValueLabel {
                    // A tick at zero can come as −0.0 (the first step above a
                    // negative start), which formats «-0». On the temperature
                    // chart that tick is the frost line, so it reads plain 0.
                    Text(Num.text(number == 0 ? 0 : number)).font(.caption2).axisLabelScaling()
                }
            }
        }
    }

    /// «Вятър през следващите 48 часа: от 3 до 10,2 м/с, пориви до 18 м/с».
    private func windSummary(_ hours: [WeatherReport.Hour]) -> String {
        let winds = hours.map(\.windMS)
        let gust = hours.compactMap(\.gustMS).max()
        return A11y.sentence([
            "Вятър през следващите 48 часа: от \(WeatherWords.speed(winds.min() ?? 0)) до \(WeatherWords.speed(winds.max() ?? 0))",
            gust.map { "пориви до \(WeatherWords.speed($0))" },
        ])
    }

    /// «Налягане през следващите 48 часа: от 1016 до 1005 hPa, най-ниско 1005».
    private func pressureSummary(_ hours: [WeatherReport.Hour]) -> String {
        let values = hours.map(\.pressureHPa)
        guard let first = values.first, let last = values.last else { return "Налягане" }
        return A11y.sentence([
            "Налягане през следващите 48 часа: от \(WeatherWords.pressure(first)) до \(WeatherWords.pressure(last))",
            values.min().map { "най-ниско \(WeatherWords.pressure($0))" },
        ])
    }

    // MARK: - Ten days

    @ViewBuilder
    private func daysSection(_ days: [WeatherReport.Day]) -> some View {
        SectionTitle("10 дни")
        ForEach(days) { day in
            if day.id != days.first?.id { Divider() }
            HStack(alignment: .firstTextBaseline) {
                Text(BgDate.weekdayDay(day.date))
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text("\(WeatherWords.speed(day.windMS)) \(WeatherWords.compass(day.windFromDegrees))")
                    .foregroundStyle(Palette.secondaryText)
                Text("\(WeatherWords.temperature(day.highC)) / \(WeatherWords.temperature(day.lowC))")
                    .monospacedDigit()
            }
            .font(.subheadline)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(A11y.sentence([
                BgDate.weekdayDay(day.date),
                "вятър \(WeatherWords.speed(day.windMS)) от \(WeatherWords.compassSpoken(day.windFromDegrees))",
                "до \(WeatherWords.temperature(day.highC)), от \(WeatherWords.temperature(day.lowC))",
                "вероятност за валежи \(WeatherWords.percent(day.precipitationChance))",
            ]))
        }
    }
}
