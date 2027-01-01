import SwiftUI

/// One commodity's price: the number, how it moved, its line, and where it
/// comes from (#409).
///
/// Every commodity name on this screen comes from
/// `ChartableCommodity.label`, which resolves through `CommodityName` —
/// there is no path here that can print a raw slug, because `commodity` is
/// an enum rather than the server's string. See `TrendsStore.commodity`.
struct TrendsView: View {
    @State private var store = TrendsStore()
    /// The crop a «Дом» price tile asked for (`TrendsFocus`).
    @State private var focus = TrendsFocus.shared

    var body: some View {
        RoutedStack {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                controls
                content
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
        // The page under the chart cards (`Surface.card`); without it they
        // sat on the system background, black in dark mode.
        .background(Palette.Surface.page)
        .inlineTitle("Тенденции")
        // «Затвори» only when the app menu presented this — see
        // `closeWhenPresentedFromMenu`. As a tab root it had one that did nothing.
        .closeWhenPresentedFromMenu()
        .task {
            await takeFocus()
            if store.prices.value == nil { await store.loadPrices() }
        }
        // Already up (a tab, or a sheet left open): a tile tapped on «Дом»
        // still turns it to that crop.
        .onChange(of: focus.pending) { Task { await takeFocus() } }
        }
    }

    /// Turn to the crop «Дом» asked for, if it asked.
    private func takeFocus() async {
        if let commodity = focus.take() { await store.select(commodity) }
    }

    // MARK: - Controls

    private var controls: some View {
        VStack(alignment: .leading, spacing: 12) {
            // A Menu, not a segmented control: nine entries cannot share one
            // row, and the first thing a segmented control does when it runs
            // out of room is truncate — at which point Уреа and Ечемик are
            // both three letters.
            Menu {
                Section(titled: "Култури") {
                    ForEach(ChartableCommodity.allCases.filter { !$0.isInput }) { item in
                        button(for: item)
                    }
                }
                Section(titled: "Ресурси") {
                    ForEach(ChartableCommodity.allCases.filter(\.isInput)) { item in
                        button(for: item)
                    }
                }
            } label: {
                HStack(spacing: 6) {
                    Text(store.commodity.label).font(.title3.weight(.semibold))
                    Image(systemName: "chevron.down").font(.footnote.weight(.semibold))
                }
                .foregroundStyle(.primary)
                // A Menu's target is its label's bounds, and this label is an
                // unframed HStack — so the tappable area was the glyphs. It is
                // the control that chooses which commodity the whole screen is
                // about.
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .accessibilityLabel("Стока: \(store.commodity.label)")
            .accessibilityHint("Избира стока за графиката")

            Picker("Период", selection: Binding(
                get: { store.range },
                set: { new in Task { await store.select(new) } }
            )) {
                ForEach(PriceRange.allCases) { Text($0.label).tag($0) }
            }
            .pickerStyle(.segmented)
        }
    }

    private func button(for item: ChartableCommodity) -> some View {
        Button {
            Task { await store.select(item) }
        } label: {
            if item == store.commodity {
                Label(item.label, systemImage: "checkmark")
            } else {
                Text(item.label)
            }
        }
    }

    // MARK: - Content

    @ViewBuilder
    private var content: some View {
        switch store.prices {
        case .loading:
            ProgressView("Зареждане…")
                .frame(maxWidth: .infinity, minHeight: 240)

        case .failed(let message):
            ErrorState(message: message) { await store.loadPrices() }

        case .loaded:
            if let lead = store.lead, let latest = store.latest {
                priceCard(lead, latest: latest)
            } else {
                EmptyState(
                    "Няма котировки",
                    icon: "chart.line.uptrend.xyaxis",
                    message: "За избрания период няма налични цени за \(store.commodity.label)."
                )
                .frame(minHeight: 240)
            }
        }
    }

    // MARK: - The price

    /// ONE price, its line and one row (#409, owner 2026-10-23).
    ///
    /// The screen used to draw three lines and list every quotation the
    /// payload carried: twenty-four for wheat, each with a price, a day and an
    /// amber age, some in the EC feed's English. The owner asked for a clear
    /// price above the graph and at most one info row below it. Which price,
    /// and why the others are not here, is `Array.lead(asOf:)`.
    private func priceCard(_ lead: PriceSeries, latest: PricePoint) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            headline(lead, latest: latest)
            if let curve = store.curve {
                PriceChart(curve: curve, label: chartSummary(store.leadPoints))
            }
            infoRow(lead, latest: latest)
            if let older = store.curve.flatMap(SeriesSource.olderNote) {
                Text(older)
                    .font(.footnote)
                    .foregroundStyle(Palette.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
            fobRow
            attribution(lead)
        }
        .padding(14)
        .background(Palette.Surface.card, in: RoundedRectangle(cornerRadius: 12))
    }

    /// «184,29 евро на тон», and how it moved over the range on screen.
    private func headline(_ lead: PriceSeries, latest: PricePoint) -> some View {
        let unit = SeriesVocabulary.priceUnit(unit: lead.unit, currency: lead.currency)
        let change = store.change
        return VStack(alignment: .leading, spacing: 4) {
            // Stacks at the accessibility sizes rather than truncating the
            // number, which is the one thing on the screen that must be whole.
            AdaptiveRow(spacing: 6) {
                Text(Num.text(latest.price))
                    .font(.largeTitle.weight(.bold))
                    .monospacedDigit()
                Text(unit)
                    .font(.title3)
                    .foregroundStyle(Palette.secondaryText)
            }
            if let change {
                // An arrow and words, not red and green: a rise is good news
                // for wheat and bad news for diesel (`PeriodChange.text`).
                Text(change.text(over: store.range))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Palette.secondaryText)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(A11y.sentence([
            "\(Num.text(latest.price)) \(unit)",
            change?.spoken(over: store.range),
        ]))
    }

    /// «Графика на цената за 1 година, от 176 до 184,29».
    private func chartSummary(_ points: [(day: Date, price: Double)]) -> String {
        guard let first = points.first, let last = points.last else { return "Графика на цената" }
        return "Графика на цената \(store.range.span), от \(Num.text(first.price)) до \(Num.text(last.price))"
    }

    // MARK: - The one row under the chart

    /// «Средна за България · 27 юли», and «· преди 88 дни» in amber once the
    /// price is three weeks old (`Staleness.concerning`).
    ///
    /// TWO DIFFERENT AGES belong on this screen, and this is the market's:
    /// eighty-eight days for wheat's national average, under a payload that
    /// may be five minutes old. The phone's own fetch age is the banner's.
    private func infoRow(_ lead: PriceSeries, latest: PricePoint) -> some View {
        let source = SeriesSource.parts(of: lead)
        let day = latest.day.map(BgDate.dayMonth)
        let stale = store.staleDays.flatMap { $0 >= Staleness.concerning ? $0 : nil }
        let age = stale.map { "преди \(Plural.bg($0, "ден", "дни"))" }
        // One Text that wraps, not a row of them: a delivery point and an age
        // run past a phone's width, and an HStack would cut the age off — the
        // one part that is a warning.
        let text = ([source.joined(separator: " · ")] + [day, age].compactMap { $0 }).joined(separator: " · ")
        return Group {
            if stale != nil {
                Label(text, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(Palette.warning)
            } else {
                Text(text)
                    .foregroundStyle(Palette.secondaryText)
            }
        }
        .font(.footnote)
        .fixedSize(horizontal: false, vertical: true)
        // One element already, so its words are replaced rather than wrapped
        // in a second one. Built from the parts: VoiceOver reads «·» aloud as
        // "middle dot".
        .accessibilityLabel(A11y.sentence(source + [day.map { "към \($0)" }, age]))
    }

    /// «FOB България: 244,75 €/т · 13 ноември»: the port price as one line
    /// under the EXW headline (owner, 2026-11-16, «Second price line»), with
    /// no chart of its own. Only under ZarnoBorsa's EXW (`fobBeside`).
    @ViewBuilder
    private var fobRow: some View {
        if let fob = store.fobLatest {
            let text = TrendsWords.fob(fob.series, fob.point)
            Text(text.shown)
                .font(.footnote)
                .foregroundStyle(Palette.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityLabel(text.spoken)
        }
    }

    /// «Източник: ZarnoBorsa.com», a link, under a price that came from it:
    /// its terms allow the reuse with a link to it as the source (#627).
    /// МЗХ's line is the same words, linked only when the server sends the
    /// bulletin's address (agri-saas#3137 does not promise one).
    @ViewBuilder
    private func attribution(_ lead: PriceSeries) -> some View {
        if let words = SeriesSource.attribution(of: lead) {
            if let url = lead.attributionURL {
                Link(words, destination: url)
                    .font(.footnote)
                    .accessibilityInputLabels(A11y.spokenNames(lead.isMZH ? "МЗХ" : "ZarnoBorsa", "Източник"))
            } else {
                Text(words)
                    .font(.footnote)
                    .foregroundStyle(Palette.secondaryText)
            }
        }
    }
}
