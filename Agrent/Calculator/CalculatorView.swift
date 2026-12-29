import SwiftUI

struct CalculatorView: View {
    @State private var store = CalculatorStore()
    @State private var changes = CostChanges.shared
    @State private var costs = CostsStore()
    @State private var addingCost = false
    /// The crop whose expected yield is being entered (agri-saas #4085).
    @State private var yieldOf: CalculatorRow?
    /// Whose role decides whether «Нов разход» is offered.
    @State private var people = CurrentUserStore.shared
    /// A «Разходи» row swiped away (#481), and the one being asked about.
    @State private var removal = CostRemoval()
    /// The expense being changed by hand (#921).
    @State private var editing: CostEntry?
    @State private var askingCost: CostEntry?
    @State private var confirmingCost = false
    /// «Нулирай» (#610): every cost of the farm.
    @State private var reset = CostReset()
    /// «Разходи» by type (#500): the chosen chips (none is «Всички») and the
    /// types unfolded.
    @State private var chosenTypes: Set<CostCategory> = []
    @State private var openTypes: Set<CostCategory> = []
    @State private var ask = ScreenAsk.shared
    /// «Общо» unfolded to its types; folded when the screen opens.
    @State private var totalOpen = false
    /// The crops unfolded under «Всички» (owner, 2026-11-06: "folded by
    /// default and unfoldable on click"). Not remembered: the page opens
    /// on one line per crop each time.
    @State private var openCrops: Set<String> = []
    /// The month graph's month (owner, 2026-11-01): nil is «Всички месеци».
    @State private var chartMonth: Date?
    /// The national yield beside each crop (#638).
    @State private var benchmarks = AgroBenchmarksStore()

    var body: some View {
        RoutedStack {
            // Chrome in a VStack above the scrollable — Борса's
            // arrangement, the one confirmed by use. See
            // `JournalListView` for why this is no longer a
            // `safeAreaInset(edge: .top)`.
            VStack(spacing: 0) {
                content
            }
                .sheet(item: $editing) { cost in
                    PreparedCostEdit(recordID: cost.id, onSaved: {})
                }
                // The five seconds of «Отмени», at the bottom, over the
                // list they belong to.
                .costRemoval(removal, asking: $askingCost, confirming: $confirmingCost) {
                    await costs.load()
                    await store.load()
                }
                .costReset(reset) {
                    await costs.load()
                    await store.load()
                }
            .navigationTitle("Калкулатор")
            .appMenu()
            .toolbar {
                // «Нулирай» (#610), left of «Нов разход»: the create action
                // stays rightmost (owner, 2026-11-06). The one other action,
                // so a button of its own (owner, 2026-12-21, #846); it asks
                // before anything is deleted.
                BarActions([
                    resetScope.map { scope in
                        BarAction(CostReset.actionTitle, systemImage: "arrow.counterclockwise", role: .destructive,
                                  spoken: A11y.Spoken.resetCosts) { reset.ask(scope) }
                    },
                ])
                // «Нов разход», top right (owner, 2026-11-06; `ScreenAction`).
                // It was a wide bar at the bottom, as «Нов запис» was.
                //
                // Shown even when the report is EMPTY, which is the case this
                // tenant is actually in: the calculator has nothing to
                // compute until there is a season with sown area, and
                // "nothing to show" is exactly the moment an operator wants
                // to put something in.
                //
                // Not to a role that cannot write, though: a reader or an
                // auditor would be refused after filling the sheet in
                // (agrent-ios #312). Fails open while nobody has said, as
                // every write control does.
                if people.user?.mayWrite ?? true {
                    ScreenAction(title: "Нов разход", spoken: A11y.Spoken.newCost) { addingCost = true }
                }
            }
            .sheet(item: $yieldOf) { row in
                ExpectedYieldSheet(row: row, harvestYear: store.state.value?.harvestYear ?? 0,
                                   national: benchmarks.state.value?.yield(for: row.commodity).map {
                                       (BenchmarkWords.yieldLabel($0), BenchmarkWords.yieldValue($0))
                                   }) { kgPerDca in
                    try await ExpectedYieldAPI.save(.init(commodity: row.commodity, kgPerDca: kgPerDca))
                    await store.load()
                }
            }
            .sheet(isPresented: $addingCost) {
                NewCostView(crops: CropChoice.from(store.state.value?.rows ?? [])) {
                    Task {
                        await costs.load()
                        await store.load()
                    }
                }
            }
            .task { await benchmarks.load() }
            // One type of expense, as the assistant was asked (#909): the
            // dropdown says which, and clears it.
            .onChange(of: ask.pending, initial: true) {
                guard let asked = ask.take(for: .calculator),
                      let category = asked["costCategory"].flatMap(CostCategory.init(rawValue:)),
                      category != .unknown else { return }
                chosenTypes = [category]
                totalOpen = true
            }
            .task {
                if store.state.value == nil { await store.load() }
                if costs.state.value == nil { await costs.load() }
            }
            // An expense saved in the conversation, which opens over this page.
            .onChange(of: changes.revision) {
                Task {
                    await store.load()
                    await costs.load()
                }
            }
        }
    }

    @ViewBuilder
    private var content: some View {
        switch store.state {
        case .loading:
            ProgressView("Зареждане…")
                .frame(maxWidth: .infinity, maxHeight: .infinity)

        case .failed(let message):
            ErrorState(message: message) { await store.load() }

        case .loaded(let payload, _) where payload.rows.isEmpty:
            // Says WHY rather than just "empty". This is the state production
            // actually returns today, and "no data" without a reason reads as
            // a broken screen.
            //
            // The costs list sits below it even here, and that placement is
            // load-bearing rather than tidy: `NewCostView` does not retry, so
            // it tells an operator whose save timed out to CHECK THIS LIST
            // before entering it again. Advice to look somewhere that does
            // not exist is worse than no advice. The `Idempotency-Key` added
            // 2026-09-25 does not change that — it dedupes a replay of one
            // attempt, and re-typing the cost is not a replay.
            List {
                // NOT the `EmptyState` component. It is built to fill a
                // screen — centred, with a large icon — and a List row
                // gives it a row's height instead, which clipped the icon
                // to a grey sliver. A component that assumes the whole
                // screen does not become a section by being put in one.
                FormListSection(CalculatorWords.income) {
                    Text("Няма какво да се изчисли")
                        .font(.headline)
                    Text("Калкулаторът показва стойност само когато има сезон със засети площи. За това стопанство още няма такива.")
                        .font(.footnote)
                        .foregroundStyle(Palette.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }
                costsSection { EmptyView() }
            }
            // On the page, as every list is (#164); both of this screen's
            // lists were the system's grouped grey until then.
            // The boxes' List (#801): plain, rows as short as their content.
            .formList()
            .pageBackground()
            .refreshable {
                await PullToRefresh.bounded {
                    await store.load()
                    await costs.load()
                }
            }

        case .loaded(let payload, _):
            // «Всички» or one crop (owner, 2026-10-24), remembered per farm.
            // Only «Всички» lists every crop; one crop is that crop and the
            // farm's costs, which carry no crop to split them by.
            let scope = store.scope.resolved(for: payload.rows)
            List {
                if payload.rows.count > 1 {
                    scopePicker(payload.rows, showing: scope).formPageRow()
                }
                switch scope {
                case .all:
                    // A farm budget's three boxes (owner, 2026-12-21, #844):
                    // what the farm's crops bring in, each crop folded under
                    // it; what they cost, by type and by month; what is left.
                    // What is left out of the sums is a footnote under them.
                    FormListSection(CalculatorWords.income) {
                        farmRows(payload, .income)
                        ForEach(payload.rows) { row in
                            cropFold(row)
                        }
                    }
                    costsSection {
                        farmRows(payload, .costs)
                        if let use = payload.stockUse, !use.isEmpty {
                            StockUseFold(parts: use.byCategory, currency: use.currency,
                                         replaced: use.replacedByTyped, farm: use)
                        }
                    }
                    FormListSection(CalculatorWords.result) {
                        farmRows(payload, .result)
                        cropResults(payload.rows)
                    }
                    footnotes(payload)
                case .crop(let commodity):
                    if let row = payload.rows.first(where: { $0.commodity == commodity }) {
                        // The dropdown above already names it.
                        FormListSection(CalculatorWords.income) { cropRows(row) }
                        costsSection {
                            cropFacts(row, box: .costs)
                            if let use = payload.stockUse, let parts = row.stockUseByCategory, !parts.isEmpty {
                                StockUseFold(parts: parts, currency: use.currency,
                                             replaced: use.replaced(for: row.commodity))
                            }
                        }
                        FormListSection(CalculatorWords.result) { cropFacts(row, box: .result) }
                    } else {
                        costsSection { EmptyView() }
                    }
                }
            }
            // The boxes' List (#801): plain, rows as short as their content.
            .formList()
            .pageBackground()
            .refreshable {
                await PullToRefresh.bounded {
                    await store.load()
                    await costs.load()
                }
            }
        }
    }

    // MARK: - Costs

    /// What «Нулирай» would delete, when it is offered: to the owner or an
    /// admin, with costs on the screen and no reset or swipe under way.
    private var resetScope: CostReset.Scope? {
        guard CostReset.offered(to: people.user), !reset.hidesCosts, removal.undoable == nil,
              let page = costs.state.value, !page.items.isEmpty else { return nil }
        return CostReset.scope(costs.summary.value, listed: page.totalCount ?? page.items.count)
    }

    /// What has been entered, so a save can be CHECKED.
    ///
    /// A duplicate cost row is permanent and nothing here retries, so an
    /// operator whose save timed out must be able to see whether it landed
    /// before deciding to enter it again. That makes this list part of the
    /// write path rather than a nice-to-have beside it.
    ///
    /// The cost create does send an `Idempotency-Key` (2026-09-25), and it
    /// does not remove the need for this list: the key dedupes a REPLAY of
    /// one attempt, while an operator re-typing the cost is a new draft in a
    /// new sheet and writes a second row.
    ///
    /// The box «Разходи» (#844): `lead` first — the farm's or the crop's cost
    /// per decare — then what was entered, by type and by month.
    @ViewBuilder
    private func costsSection<Lead: View>(@ViewBuilder lead: () -> Lead) -> some View {
        let lead = lead()
        switch costs.state {
        case .loading:
            FormListSection(CalculatorWords.costs) { lead; ProgressView() }

        case .failed(let message):
            FormListSection(CalculatorWords.costs) {
                lead
                Text(message).font(.footnote).foregroundStyle(Palette.error)
            }

        case .loaded(let page, _) where page.items.isEmpty || reset.hidesCosts:
            FormListSection(CalculatorWords.costs) {
                lead
                Text("Още няма въведени разходи.")
                    .font(.footnote)
                    .foregroundStyle(Palette.secondaryText)
            }

        case .loaded(let page, _):
            switch costs.summary {
            case .loading:
                FormListSection(CalculatorWords.costs) { lead; ProgressView() }
            case .failed:
                plainCosts(page, lead: lead)
            case .loaded(let summary, _):
                // Folded by type, filtered by the dropdown, and graphed from
                // the same value, so the three never disagree (#500, owner
                // 2026-11-01); its figures the server's, over every expense
                // (#503).
                let breakdown = CostBreakdown(summary: summary, entries: removal.visible(page.items),
                                              chosen: chosenTypes,
                                              hidden: page.items.filter { removal.hidden.contains($0.id) })
                foldedCosts(breakdown, lead: lead)
            }
        }
    }

    /// Without the totals, the rows as they are, newest first: this list
    /// is where a person checks that a save landed, so it never waits on
    /// the summary. Nothing is summed here instead (#503): a second way to
    /// a total would be a second total.
    @ViewBuilder
    private func plainCosts<Lead: View>(_ page: CostPage, lead: Lead) -> some View {
        FormListSection(CalculatorWords.costs) {
            lead
            ForEach(removal.visible(page.items).sorted { $0.incurredOn > $1.incurredOn }) { cost in
                CostRow(cost: cost)
                    .costRowSwipe(me: people.user) {
                        askingCost = cost
                        confirmingCost = true
                    } edit: {
                        editing = cost
                    }
            }
            VStack(alignment: .leading, spacing: 4) {
                Text("Сборовете не можаха да се заредят. Дръпнете надолу, за да опитате пак.")
                costsFooter(page)
            }
            .font(.footnote)
            .foregroundStyle(Palette.secondaryText)
        }
    }

    @ViewBuilder
    private func foldedCosts<Lead: View>(_ breakdown: CostBreakdown, lead: Lead) -> some View {
        FormListSection(CalculatorWords.costs) {
            lead
            // A type asked for that has no expense stays in the dropdown,
            // or there would be nothing to clear it with.
            let offered = breakdown.available + chosenTypes.subtracting(breakdown.available)
            if offered.count > 1 || !chosenTypes.isEmpty {
                CostTypeFilter(available: offered, chosen: $chosenTypes)
            }
            // «Общо» folds the types (owner, 2026-11-01: "folded into the
            // General row with an expander"), and each type folds its
            // expenses: three levels, the screen opening on one line.
            DisclosureGroup(isExpanded: $totalOpen) {
                ForEach(breakdown.groups) { group in
                    // Opened, a type is its expenses and nothing else:
                    // its own month graph went (owner, 2026-11-01: "not
                    // needed, replace them with the actual rows").
                    DisclosureGroup(isExpanded: openBinding(group.category)) {
                        ForEach(group.entries) { cost in
                            CostRow(cost: cost)
                                .costRowSwipe(me: people.user) {
                                    askingCost = cost
                                    confirmingCost = true
                                } edit: {
                                    editing = cost
                                }
                        }
                        // The totals count every one; the list holds
                        // the newest 500.
                        if let note = group.shownNote {
                            Text(note)
                                .font(.footnote)
                                .foregroundStyle(Palette.secondaryText)
                        }
                    } label: {
                        CostTypeRow(group: group)
                    }
                }
            } label: {
                CostTotalRow(count: breakdown.count, totals: breakdown.totals)
            }
            typesChart(breakdown)
            // By month, in the same box (#844): when the money went out is
            // part of what it cost, not a box of its own.
            monthsChart(breakdown)
        }
    }

    /// Whether a type is unfolded, as a binding for its `DisclosureGroup`.
    private func openBinding(_ category: CostCategory) -> Binding<Bool> {
        Binding {
            openTypes.contains(category)
        } set: { open in
            if open { openTypes.insert(category) } else { openTypes.remove(category) }
        }
    }

    /// The two graphs of the chosen expenses: by type, when there is more
    /// than one, and by month, with a dropdown for one month (owner,
    /// 2026-11-01: "a dropdown to select a specific month and default to all
    /// months"). No note under them: the owner, the same day, "the text at
    /// the bottom is not needed".
    /// By type, in «Разходи», when there is more than one.
    @ViewBuilder
    private func typesChart(_ breakdown: CostBreakdown) -> some View {
        let types = breakdown.groups.filter { $0.chartAmount > 0 }
        if types.count > 1 {
            SectionTitle(CalculatorWords.byType)
            CostTypeTotalsChart(bars: types.map { .init(category: $0.category, amount: $0.chartAmount) },
                                order: breakdown.groups.map(\.category))
        }
    }

    /// By month, at the foot of «Разходи».
    @ViewBuilder
    private func monthsChart(_ breakdown: CostBreakdown) -> some View {
        let order = breakdown.groups.map(\.category)
        if !breakdown.months.isEmpty {
            let monthsShown = Array(Set(breakdown.months.map(\.month))).sorted(by: >)
            // A month the chips have since emptied falls back to all of them.
            let month = chartMonth.flatMap { monthsShown.contains($0) ? $0 : nil }
            Group {
                SectionTitle(CalculatorWords.byMonth)
                monthPicker(monthsShown, showing: month, total: breakdown.chartTotal(in: month))
                if let month {
                    CostTypeTotalsChart(
                        bars: breakdown.months.filter { $0.month == month }
                            .map { .init(category: $0.category, amount: $0.amount) },
                        order: order,
                        spokenTitle: "Разходи за \(BgDate.monthYear(month)), в евро")
                        .padding(.vertical, 6)
                } else {
                    CostMonthsChart(months: breakdown.months, order: order)
                        .padding(.vertical, 6)
                }
            }
        }
    }

    /// «Всички месеци» or one month, newest first, with what the graph under
    /// it adds up to.
    private func monthPicker(_ months: [Date], showing month: Date?, total: CostBreakdown.Total) -> some View {
        let label = month.map(BgDate.monthYearTitle) ?? "Всички месеци"
        return HStack(alignment: .firstTextBaseline) {
            Menu {
                Button("Всички месеци") { chartMonth = nil }
                Section(titled: "Месеци") {
                    ForEach(months, id: \.self) { item in
                        Button(BgDate.monthYearTitle(item)) { chartMonth = item }
                    }
                }
            } label: {
                HStack(spacing: 6) {
                    Text(label).font(.subheadline.weight(.semibold))
                    Image(systemName: "chevron.down").font(.footnote.weight(.semibold))
                }
                .foregroundStyle(Palette.Gold.text)
                .frame(minHeight: 44, alignment: .leading)
                .contentShape(Rectangle())
            }
            .accessibilityLabel("Месец: \(label)")
            .accessibilityHint("Избира дали графиката показва всички месеци или един")
            .accessibilityInputLabels(A11y.spokenNames("Месец", "Month"))
            Spacer(minLength: 12)
            Text(total.text)
                .font(.subheadline.weight(.semibold).monospacedDigit())
                .accessibilityLabel("Общо \(total.text)")
        }
    }

    @ViewBuilder
    private func costsFooter(_ page: CostPage) -> some View {
        if page.truncated {
            // A capped list looks exactly like a complete short one, and on
            // the screen someone checks a save against, that is the
            // difference between "it did not save" and "you cannot see it
            // from here".
            Text("Списъкът е съкратен от сървъра. Не всички разходи се показват.")
        } else if let total = page.totalCount, total != page.items.count {
            Text("Показани \(page.items.count) от " + Plural.bg(total, "разход", "разхода") + ".")
        }
    }
    // MARK: - «Всички» or one crop

    /// The stateful dropdown (owner, 2026-10-24): «Всички» on top, then every
    /// crop. Only on a farm with more than one crop — with one, «Всички»
    /// would be that crop again (`CalculatorScope.resolved`).
    private func scopePicker(_ rows: [CalculatorRow], showing scope: CalculatorScope) -> some View {
        let label = Self.scopeLabel(scope)
        return Menu {
            scopeButton("Всички", .all, showing: scope)
            Section(titled: "Култури") {
                ForEach(rows) { row in
                    scopeButton(CommodityName.canonical(row.commodity) ?? row.commodity,
                                .crop(row.commodity), showing: scope)
                }
            }
        } label: {
            HStack(spacing: 6) {
                Text(label).font(.title3.weight(.semibold))
                Image(systemName: "chevron.down").font(.footnote.weight(.semibold))
            }
            .foregroundStyle(Palette.Gold.text)
            // The whole row, not the label's glyphs: it is the control that
            // decides what the whole screen shows, and a tap beside the word
            // used to do nothing.
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .contentShape(Rectangle())
        }
        .accessibilityLabel("Култура: \(label)")
        .accessibilityHint("Избира дали калкулаторът показва цялото стопанство или една култура")
        .accessibilityInputLabels(A11y.Spoken.crop)
    }

    private func scopeButton(_ title: String, _ value: CalculatorScope, showing scope: CalculatorScope) -> some View {
        Button {
            store.choose(value)
        } label: {
            if value == scope {
                Label(title, systemImage: "checkmark")
            } else {
                Text(title)
            }
        }
    }

    static func scopeLabel(_ scope: CalculatorScope) -> String {
        switch scope {
        case .all: "Всички"
        case .crop(let commodity): CommodityName.canonical(commodity) ?? commodity
        }
    }

    // MARK: - Farm totals

    /// «Всички»'s block: the farm's net worth, as the server totals it, then
    /// the lines a crop shows added up across the farm (`FarmFigures`) —
    /// area, and value, cost and margin per decare weighted by area. Each
    /// figure names the crops it leaves out.
    @ViewBuilder
    private func farmRows(_ payload: CalculatorPayload, _ box: CalculatorBox) -> some View {
        let figures = FarmFigures(rows: payload.rows)
        let currencies = payload.farm.totals.count
        // When every figure leaves out the same crops — the usual case, a crop
        // with no market price — it is said once at the end rather than under
        // each of four lines.
        let common = FarmFigures.commonOmission(netWorth: payload.farm.totals.map(\.refusedCommodities),
                                                figures: [figures.value, figures.cost, figures.margin])
        switch box {
        case .income:
            // The farm's totals, under their own heading.
            SectionTitle(CalculatorWords.farmTotal)
            Group {
                ForEach(payload.farm.totals) { total in
                    ValueRow(currencies > 1 ? "Нетна стойност (\(total.currency))" : "Нетна стойност") {
                        // Nothing entered anywhere: not known, and no «0,00».
                        Text(payload.rows.allSatisfy(\.nothingToValue) ? "—" : Money.text(total.netWorth, total.currency))
                            .font(.headline)
                    }
                    if let support = total.supportValue, support > 0 {
                        footnote(SupportWords.inTotal(Money.text(support, total.currency)))
                    }
                    if common == nil, !total.refusedCommodities.isEmpty {
                        // Naming what is NOT in the total matters more than the
                        // total: a number that silently omits a crop reads as
                        // complete.
                        Text("Без: \(Self.cropNames(total.refusedCommodities))")
                            .font(.footnote)
                            .foregroundStyle(Palette.secondaryText)
                    }
                }
                if !payload.farm.refusedWithoutCurrency.isEmpty {
                    // In no currency's total, so no row above names them —
                    // the same reasoning, for crops with no price at all.
                    Text("Без пазарна цена: \(Self.cropNames(payload.farm.refusedWithoutCurrency))")
                        .font(.footnote)
                        .foregroundStyle(Palette.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }
                ValueRow("Площ") {
                    Text("\(Num.text(figures.areaDca)) дка")
                }
                rateRows(CalculatorWords.incomePerDca, figures.value, sayWithout: common == nil) { Money.text($0.perDca, $0.currency) }
                if let common {
                    Text("Без: \(Self.cropNames(common))")
                        .font(.footnote)
                        .foregroundStyle(Palette.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        case .costs:
            rateRows("Разход / дка", figures.cost, sayWithout: common == nil) { Money.text($0.perDca, $0.currency) }
        case .result:
            rateRows("Марж / дка", figures.margin, sayWithout: common == nil) {
                // As a crop's own line: an upper bound is said to be one.
                $0.atMost ? "най-много \(Money.text($0.perDca, $0.currency))" : Money.text($0.perDca, $0.currency)
            }
        }
    }

    /// «Резултат» under «Всички»: each crop's margin and break-even, named,
    /// where it has any (#844).
    @ViewBuilder
    private func cropResults(_ rows: [CalculatorRow]) -> some View {
        ForEach(rows.filter(Self.hasResult)) { row in
            SectionTitle(CommodityName.canonical(row.commodity) ?? row.commodity)
            cropFacts(row, box: .result)
        }
    }

    static func hasResult(_ row: CalculatorRow) -> Bool {
        row.perArea.marginText(priceCurrency: row.priceCurrency) != nil
            || row.breakEven.breakEvenPricePerTonne != nil || row.breakEven.coverPercent != nil
    }

    /// One figure, a line per currency, and the crops it leaves out. Nothing
    /// at all when no crop has it: each crop's own section says why.
    @ViewBuilder
    private func rateRows(_ label: String, _ figure: FarmFigures.Figure, sayWithout: Bool,
                          text: @escaping (FarmFigures.Rate) -> String) -> some View {
        ForEach(figure.rates) { rate in
            ValueRow(figure.rates.count > 1 ? "\(label) (\(rate.currency ?? "—"))" : label) {
                Text(text(rate))
            }
        }
        if sayWithout, !figure.isEmpty, !figure.without.isEmpty {
            Text("Без: \(Self.cropNames(figure.without))")
                .font(.footnote)
                .foregroundStyle(Palette.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// The server's commodity values as the rows below name them.
    static func cropNames(_ commodities: [String]) -> String {
        commodities.map { CommodityName.canonical($0) ?? $0 }.joined(separator: ", ")
    }

    // MARK: - One commodity

    /// One crop chosen in the dropdown: its figures, open, as it is the
    /// whole page; how sure they are first, when they are not exact.
    @ViewBuilder
    private func cropRows(_ row: CalculatorRow) -> some View {
        if row.netUncertainty != .exact {
            HStack {
                Spacer()
                UncertaintyBadge(row.netUncertainty)
            }
        }
        cropFacts(row, box: .income)
    }

    /// A crop under «Всички», folded (owner, 2026-11-06): one line, its
    /// name in gold, its net value and how sure it is; a tap shows the rest.
    /// One crop chosen in the dropdown is `rowSection`, open, as it is the
    /// whole page.
    private func cropFold(_ row: CalculatorRow) -> some View {
        DisclosureGroup(isExpanded: cropBinding(row.commodity)) {
            // The fold's rows are rows of the List: each draws the box's
            // sides itself.
            Group { cropFacts(row, box: .income, includingNet: false) }.formRow(.middle)
        } label: {
            CropFoldRow(row: row)
        }
    }

    private func cropBinding(_ commodity: String) -> Binding<Bool> {
        Binding {
            openCrops.contains(commodity)
        } set: { open in
            if open { openCrops.insert(commodity) } else { openCrops.remove(commodity) }
        }
    }

    /// A crop's figures. `includingNet` false where its fold's line already
    /// says the net value.
    @ViewBuilder
    private func cropFacts(_ row: CalculatorRow, box: CalculatorBox, includingNet: Bool = true) -> some View {
        switch box {
        case .income:
            if !includingNet, row.netWorth != nil {
                // Said on the fold's own line.
            } else if row.nothingToValue {
                // «0,00» would read as a harvest worth nothing; the note
                // under «Площ» says what is missing.
            } else if let net = row.netWorth {
                ValueRow("Нетна стойност") {
                    Text(Money.text(net, row.priceCurrency))
                        .font(.headline)
                }
            } else if let reason = row.refusalText {
                // The server's own sentence, in the SAME weight as any other
                // row. The calculator declining to invent a number is the
                // product working; colouring it like a fault taught the
                // operator to distrust a correct answer.
                RefusalNote(text: reason)
            }

            // areaDca comes from the payload — never recomputed from
            // standingCropAreaHa. See PerArea's header.
            // The land the crop occupies, which the cost per dca divides
            // (#262). The forecast area, which value and margin divide, gets
            // its own line where it differs.
            ValueRow("Площ") {
                Text("\(Num.text(row.perArea.landDca)) дка")
            }
            if let forecast = row.perArea.forecastAreaDca {
                ValueRow("С прогноза за добив") {
                    Text("\(Num.text(forecast)) дка")
                }
            }
            // Why value and margin per decare are missing, when they are.
            // The cost per decare stands without them (agri-saas #1606).
            if let refusal = row.perArea.refusalText, !row.perArea.incomeIsSupportAlone {
                RefusalNote(text: refusal)
            }
            if store.state.value?.harvestYear != nil { expectedYield(row) }
            if let note = row.perArea.yieldNote(entersHere: store.state.value?.harvestYear != nil) {
                Text(note)
                    .font(.footnote)
                    .foregroundStyle(Palette.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if !row.perArea.hasNoForecast {
                ValueRow("Очаквана реколта") {
                    Text("\(Num.text(row.expectedTonnes)) т")
                }
            }
            nationalYield(row.commodity)
            if let support = store.state.value?.support, let crop = support.crop(row.commodity) {
                SupportFold(crop: crop, currency: support.currency, landDca: row.perArea.landDca)
            }

            if let income = row.perArea.shownIncome {
                ValueRow(CalculatorWords.incomePerDca) { Text(Money.text(income, row.priceCurrency)) }
                if row.perArea.incomeIsSupportAlone { footnote(SupportWords.alone) }
            }
            if let observed = row.priceObservedAt {
                // Kept as a string in the model; a day this cannot read is
                // shown as it came.
                ValueRow("Цена от") {
                    Text(BgDate.parseISODay(observed).map(BgDate.full) ?? observed)
                        .foregroundStyle(Palette.secondaryText)
                }
            }
        case .costs:
            if let cost = row.perArea.costText {
                ValueRow("Разход / дка") { Text(cost) }
            } else if let refusal = row.perArea.costRefusalText {
                RefusalNote(text: refusal)
            }
            if row.showProduceRent {
                ValueRow("Рента в натура") {
                    Text("\(Num.text(row.rentCostProduceKg)) кг")
                }
            }
            if row.rentCurrencyUnknown {
                RefusalNote(text: "Валутата на рентата е неизвестна.",
                            icon: "questionmark.circle")
            }
        case .result:
            if let margin = row.perArea.marginText(priceCurrency: row.priceCurrency) {
                ValueRow("Марж / дка") { Text(margin) }
            } else if let refusal = row.perArea.marginRefusalText(priceCurrency: row.priceCurrency) {
                RefusalNote(text: refusal)
            }
            if row.perArea.incomeIsSupportAlone { RefusalNote(text: SupportWords.noMargin) }
            if let partial = row.perArea.partialNote {
                Text(partial)
                    .font(.footnote)
                    .foregroundStyle(Palette.warning)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if let breakEven = row.breakEven.breakEvenPricePerTonne {
                ValueRow("Себестойност / т") {
                    Text(Money.text(breakEven, row.breakEven.currency))
                }
            }
            if let cover = row.breakEven.coverPercent {
                ValueRow("Покритие") {
                    Text("\(Num.text(cover))%")
                        .foregroundStyle(row.breakEven.covered == true ? Palette.success : Palette.warning)
                }
            }
        }
    }

    private func footnote(_ text: String) -> some View {
        Text(text)
            .font(.footnote)
            .foregroundStyle(Palette.secondaryText)
            .fixedSize(horizontal: false, vertical: true)
    }

    /// The country's average yield for the crop (#638), under the yield the
    /// farm expects, so the two read together.
    /// The number the harvest is worked out from, and the one place to change
    /// it. Only shown to somebody who may not write.
    @ViewBuilder
    private func expectedYield(_ row: CalculatorRow) -> some View {
        if people.user?.mayWrite ?? true {
            Button { yieldOf = row } label: {
                ValueRow(ExpectedYield.title) {
                    HStack(spacing: 6) {
                        Text(row.farmYieldKgPerDca.map(ExpectedYield.value) ?? ExpectedYield.enter)
                        Image(systemName: "chevron.right").imageScale(.small).accessibilityHidden(true)
                    }
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("expectedYield.\(row.commodity)")
        } else if let kgPerDca = row.farmYieldKgPerDca {
            ValueRow(ExpectedYield.title) { Text(ExpectedYield.value(kgPerDca)) }
        }
    }

    @ViewBuilder
    private func nationalYield(_ commodity: String) -> some View {
        if let national = benchmarks.state.value?.yield(for: commodity) {
            ValueRow(BenchmarkWords.yieldLabel(national)) {
                Text(BenchmarkWords.yieldValue(national))
            }
        }
    }

    // MARK: - What the figures leave out

    @ViewBuilder
    private func footnotes(_ payload: CalculatorPayload) -> some View {
        if !payload.exclusions.isEmpty || !payload.unvalued.isClean || payload.truncated {
            // A footnote under the boxes, not one of them (owner, 2026-12-20).
            VStack(alignment: .leading, spacing: 4) {
                SectionTitle(CalculatorWords.leftOut)
                ForEach(payload.exclusions.all) { item in
                    Text(item.label)
                }
                if payload.unvalued.noUnitCost > 0 {
                    Text("\(payload.unvalued.noUnitCost) без единична цена")
                }
                if payload.unvalued.unitMismatch > 0 {
                    Text("\(payload.unvalued.unitMismatch) с несъвпадаща мерна единица")
                }
                if payload.truncated {
                    RefusalNote(text: "Списъкът е съкратен.", icon: "ellipsis.circle")
                }
            }
            .font(.footnote)
            .foregroundStyle(Palette.secondaryText)
            .formPageRow()
        }
    }
}

/// Only shown when it is not `.exact` — a badge on every row is a badge
/// nobody reads.
private struct UncertaintyBadge: View {
    let value: Uncertainty

    init(_ value: Uncertainty) { self.value = value }

    var body: some View {
        if let label {
            CategoryChip(text: label, foreground: tint, background: tint.opacity(0.14))
        }
    }

    private var label: String? {
        switch value {
        case .exact: nil
        case .allocated: "разпределено"
        case .partial: "частично"
        case .atLeast: "най-малко"
        case .atMost: "най-много"
        case .refused: "няма данни"
        case .unknown: "неясно"
        }
    }

    /// Deliberately restrained. "atLeast" and "refused" describe how a
    /// figure was derived, not that anything went wrong — the design review
    /// separated refusal from error precisely because colouring them alike
    /// trains people to ignore both. Nothing here is `Palette.error`, which
    /// is reserved for things that are actually broken.
    private var tint: Color {
        switch value {
        case .exact, .allocated: Palette.secondaryText
        case .atLeast, .atMost, .partial, .refused, .unknown: Palette.accentDeep
        }
    }
}

enum Num {
    /// Up to 2dp, trailing zeros dropped. The payload already rounds where it
    /// means to, so this must not round further and disagree with it.
    ///
    /// FORCED TO bg_BG, like every other formatter in this app.
    ///
    /// Without a locale this reads the PROCESS's, which is not the one the
    /// app renders in. `AgrentApp` sets the SwiftUI environment to bg_BG,
    /// but that reaches `Text`, not a String built here and interpolated
    /// into a sentence — so «32,4 ха» became «32.4 ха» the moment the
    /// device's region was not European, and the same number appeared with
    /// two different separators on one screen depending on which of the two
    /// paths drew it.
    ///
    /// Caught by CI rather than by me: two tests asserting «32,4» passed on
    /// this machine, which reports en-BG, and failed on a runner that does
    /// not. That is the same trap as the journal printing "11 September" —
    /// a locale inherited rather than chosen. `BgDate.locale` is where this
    /// app already decided the answer.
    static func text(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(0...2))
            .grouping(.automatic).locale(BgDate.locale))
    }
}

enum Money {
    /// Currency shown as the payload's own code rather than a symbol: the
    /// payload can carry an "UNKNOWN" sentinel, and rendering that as a
    /// currency symbol would invent a currency.
    ///
    /// ── MONEY IS ALWAYS TWO DECIMALS ──
    ///
    /// This used `Num.text`, whose precision is `0...2` — trailing zeros
    /// dropped. Correct for an area or a tonnage, wrong for money: the
    /// farm's net worth rendered as `12 691,8 EUR` where the books say
    /// `12 691,80`. Seen on the device the moment the calculator started
    /// returning real figures.
    ///
    /// It is the same defect as the one in `WireDecimal`, reached from the
    /// other direction — there the server dropped the zero, here the client
    /// did. A money figure that is not at its currency's scale reads as an
    /// approximation, and on a screen whose whole job is reconciling
    /// against a ledger that is the difference between a number someone
    /// can check and one they have to think about.
    static func text(_ value: Double, _ currency: String?) -> String {
        // bg_BG for the same reason as `Num.text` — a ledger figure must
        // not change separator with the device's region.
        let amount = value.formatted(
            .number.precision(.fractionLength(2)).grouping(.automatic)
                .locale(BgDate.locale)
        )
        guard let currency, !currency.isEmpty else { return amount }
        return "\(amount) \(currency)"
    }
}

/// «Общо»: how many expenses the chips leave, and their sum per currency.
struct CostTotalRow: View {
    let count: Int
    let totals: [CostBreakdown.Total]

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Общо").font(.subheadline.weight(.semibold))
                Text(Plural.bg(count, "запис", "записа"))
                    .font(.footnote)
                    .foregroundStyle(Palette.secondaryText)
            }
            Spacer(minLength: 12)
            Text(totals.text)
                .font(.subheadline.weight(.semibold).monospacedDigit())
                .multilineTextAlignment(.trailing)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(A11y.sentence(["Общо", Plural.bg(count, "запис", "записа"), totals.text]))
    }
}

/// A type, folded: its name, how many expenses, and their sum. The
/// `DisclosureGroup` around it says folded or unfolded.
struct CostTypeRow: View {
    let group: CostBreakdown.TypeGroup

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text(group.category.label).font(.subheadline.weight(.medium))
                Text(Plural.bg(group.count, "запис", "записа"))
                    .font(.footnote)
                    .foregroundStyle(Palette.secondaryText)
            }
            Spacer(minLength: 12)
            Text(group.totals.text)
                .font(.subheadline.monospacedDigit())
                .multilineTextAlignment(.trailing)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(A11y.sentence([group.category.label, Plural.bg(group.count, "запис", "записа"),
                                           group.totals.text]))
    }
}

struct CostRow: View {
    let cost: CostEntry

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text(cost.category.label).font(.subheadline.weight(.medium))
                Text(BgDate.dayMonth(cost.incurredOn))
                    .font(.footnote)
                    .foregroundStyle(Palette.secondaryText)
            }
            Spacer(minLength: 12)
            // Padded back to the column's scale: 1.00 arrives as 1, and
            // "1 лв" on a books screen is not what the ledger says.
            Text("\(cost.amountText) \(cost.currencyCode)")
                .font(.subheadline.monospacedDigit())
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(A11y.sentence([
            cost.category.label,
            "\(cost.amountText) \(cost.currencyCode)",
            BgDate.full(cost.incurredOn),
            cost.supplier,
        ]))
    }
}

/// A crop's folded line under «Всички»: its name in gold (owner,
/// 2026-10-24), its net value, and how sure that is. A crop the server
/// declined to value says «—»; the reason is inside.
struct CropFoldRow: View {
    let row: CalculatorRow

    private var name: String { CommodityName.canonical(row.commodity) ?? row.commodity }
    private var value: String { (row.nothingToValue ? nil : row.netWorth).map { Money.text($0, row.priceCurrency) } ?? "—" }

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(name)
                .font(.headline)
                .foregroundStyle(Palette.Gold.text)
            Spacer(minLength: 12)
            VStack(alignment: .trailing, spacing: 2) {
                Text(value)
                    .font(.subheadline.weight(.semibold).monospacedDigit())
                    .multilineTextAlignment(.trailing)
                UncertaintyBadge(row.netUncertainty)
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }
}

/// The calculator's boxes (owner, 2026-12-20): what, how much, when.
/// The calculator's three boxes (#844).
enum CalculatorBox { case income, costs, result }

enum CalculatorWords {
    /// The calculator's three boxes, a farm budget's own (owner, 2026-12-21,
    /// #844: financial sections, not «Какво · Колко · Кога»): what the crops
    /// bring in, what they cost, what is left.
    static let income = "Приходи"
    /// The expected harvest of one decare at the market price, before costs.
    /// «Стойност / дка» said neither (owner, 2026-12-28, agri-saas #4082).
    static let incomePerDca = "Очакван приход / дка"
    static let costs = "Разходи"
    static let result = "Резултат"
    static let farmTotal = "Общо за стопанството"
    static let byType = "Разходи по вид"
    static let byMonth = "Разходи по месеци"
    static let leftOut = "Извън изчислението"
}
