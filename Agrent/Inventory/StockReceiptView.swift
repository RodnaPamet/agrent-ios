import SwiftUI

/// «Нова доставка» (#905): what arrived, how much of it, and what it cost.
/// From «Склад»'s +, from a product, and from the conversation, where the
/// assistant has filled it in.
///
/// One request makes the product (when it is new), the lot, the stock and
/// the expense, or none of them. The sheet stays open afterwards to say what
/// the stock was and what it is: a farmer who sees 120 → 220 knows the right
/// product was filled.
struct StockReceiptView: View {
    /// Called the moment the delivery is saved, before the sheet closes.
    let onSaved: () -> Void

    /// From «Склад», or from one product of it.
    init(presetID: String? = nil) {
        self.init(form: StockReceiptForm(presetID: presetID))
    }

    /// The conversation's, which keeps the form itself: see
    /// `AssistantStore.deliveryForm`.
    init(form: StockReceiptForm, onSaved: @escaping () -> Void = {}) {
        self.onSaved = onSaved
        _form = State(initialValue: form)
    }

    @State private var form: StockReceiptForm
    @State private var catalogue = StockCatalogue()
    @State private var people = CurrentUserStore.shared
    @State private var modules = FarmModules.shared
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize

    /// «Разходи» are the GRAIN module's, for someone who may write.
    private var costsAvailable: Bool {
        modules.offers(FarmModules.grain) && people.user?.mayWrite == true
    }

    private var items: [InputItem] { catalogue.items.value ?? [] }
    private var units: [Unit] { catalogue.units.value ?? [] }
    private var isUnknown: Bool { form.failure?.isUnknown == true }

    var body: some View {
        NavigationStack {
            Group {
                if let saved = form.saved {
                    StockReceiptSaved(saved: saved, name: form.draft.name)
                } else {
                    fields
                }
            }
            // Between «Отказ» and «Запиши» the two words were cut at the
            // largest text sizes, and beside «Опитай пак» at every size; the
            // bar does not grow a second line.
            .inlineTitle(typeSize.isAccessibilitySize || isUnknown ? "Доставка" : "Нова доставка")
            .toolbar { bar }
        }
        // A lost answer is not swiped away by accident: «Отказ» leaves it.
        .interactiveDismissDisabled(form.locked && form.saved == nil)
        .task { await catalogue.load() }
        .task { _ = await people.load() }
        .task { await modules.loadIfUnknown() }
        .onChange(of: catalogue.settled, initial: true) { _, settled in
            if settled { form.meet(items, units: units) }
        }
    }

    @ToolbarContentBuilder
    private var bar: some ToolbarContent {
        if form.saved == nil {
            ToolbarItem(placement: .cancellationAction) {
                Button("Отказ") {
                    // It may have landed after the last try gave up.
                    if isUnknown { StockChanges.shared.changed() }
                    dismiss()
                }
                    .disabled(form.saving)
                    .accessibilityInputLabels(A11y.Spoken.cancel)
            }
        }
        ToolbarItem(placement: .confirmationAction) {
            if form.saved != nil {
                Button("Готово") { dismiss() }
                    .accessibilityInputLabels(A11y.Spoken.done)
            } else if form.saving {
                ProgressView().accessibilityLabel("Записва се")
            } else if isUnknown {
                Button("Опитай пак") { Task { await save() } }
                    .accessibilityInputLabels(A11y.Spoken.retry)
            } else {
                let problem = form.problem(among: items)
                Button("Запиши") { Task { await save() } }
                    .disabled(problem != nil)
                    .accessibilityHint(problem ?? "")
                    .accessibilityInputLabels(A11y.Spoken.record)
            }
        }
    }

    private func save() async {
        if await form.save(costsAvailable: costsAvailable) {
            onSaved()
        } else if form.failure?.isUnknown == false {
            // A new name taken since the list was read is refused, and the
            // list then has the product to choose. So is a product that has
            // been deleted, and then it must not stay chosen.
            await catalogue.load()
            if case .loaded(let items, .fresh) = catalogue.items { form.dropProduct(missingFrom: items) }
        }
    }

    // MARK: - The form

    private var fields: some View {
        ScrollViewReader { scroll in
            List {
                if let failure = form.failure {
                    FormListSection(failure.isUnknown ? "Неясен резултат" : "Не е записано") {
                        StockWriteFailureRow(failure: failure).id(Self.failureRow)
                    }
                }
                StockReceiptProductSection(form: form, catalogue: catalogue)
                // Nothing to fill in before there is a product: the near
                // names were lost among fields that did not apply yet.
                if form.draft.product != .none {
                    Group {
                        amount
                        if form.draft.rateText == nil {
                            price
                            delivery
                            more
                        }
                    }
                    .disabled(form.locked)
                }
            }
            .formList()
            .pageBackground()
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: form.failure) { _, failure in
                guard let failure else { return }
                AccessibilityNotification.Announcement(failure.message).post()
                // By its lower edge: to the top, the box's heading, which says
                // that it is not known, went under the bar.
                withAnimation { scroll.scrollTo(Self.failureRow, anchor: .bottom) }
            }
        }
    }

    private static let failureRow = "failure"

    /// Why «Запиши» is dimmed, beside the fields it is about: at the end of
    /// the form it was under the keyboard, and named fields far above it.
    @ViewBuilder
    private func missing(_ place: StockReceiptDraft.Place) -> some View {
        if let missing = form.missing(among: items), missing.place == place { StockFormNote(missing.text) }
    }

    @ViewBuilder
    private var amount: some View {
        if let rate = form.draft.rateText {
            FormListSection("Колко") { StockFormWarning(rate) }
        } else {
            amountFields
        }
    }

    private var amountFields: some View {
        FormListSection("Колко") {
            FieldRow("Количество") {
                TextField("Количество", text: $form.draft.quantityText, prompt: .fieldPrompt("0"))
                    .keyboardType(.decimalPad)
                    .multilineTextAlignment(.trailing)
            }
            MenuPicker("Мярка", english: "Unit", selection: $form.draft.unit, value: unitValue) {
                if form.draft.unit == nil { Text("Изберете").tag(Unit?.none) }
                ForEach(form.draft.units(among: units)) { Text(StockUnits.word($0)).tag(Unit?.some($0)) }
            }
            if let misfit = form.draft.misfitText {
                StockFormWarning(misfit)
            } else if form.draft.product == .new {
                StockFormNote("Продуктът ще се води в тази мярка.")
            }
            missing(.amount)
        }
    }

    private var unitValue: String { form.draft.unit.map { StockUnits.word($0) } ?? "Изберете" }

    private var price: some View {
        FormListSection("Цена") {
            Picker("Цената е", selection: $form.draft.priceKind) {
                Text("За единица").tag(StockReceiptDraft.PriceKind.each)
                Text("Общо").tag(StockReceiptDraft.PriceKind.total)
            }
            .pickerStyle(.segmented)
            // The rule under it starts where every row's does.
            .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
            .accessibilityInputLabels(A11y.spokenNames("Цената е", "Price"))
            FieldRow(priceTitle) {
                TextField("Цена", text: $form.draft.priceText, prompt: .fieldPrompt("По избор"))
                    .keyboardType(.decimalPad)
                    .multilineTextAlignment(.trailing)
            }
            if form.draft.offersPurchase(costsAvailable: costsAvailable) {
                Toggle("Запиши и в „Разходи“", isOn: $form.draft.recordsPurchase)
                    .accessibilityInputLabels(A11y.spokenNames("Запиши и в Разходи", "Разходи", "Expenses"))
                if form.draft.purchaseIsRecorded {
                    StockFormNote("В „Разходи“ вече има разход за същата сума на същия ден. "
                        + "Включете го само ако това е друга покупка.")
                }
            }
            missing(.price)
        }
    }

    private var priceTitle: String {
        switch form.draft.priceKind {
        case .total: "Обща цена, EUR"
        case .each: form.draft.unit.map { "Цена за 1\(StockText.space)\(StockUnits.word($0)), EUR" } ?? "Цена за единица, EUR"
        }
    }

    private var delivery: some View {
        FormListSection("Доставка") {
            DatePicker("Дата", selection: $form.draft.day, in: ...Date(), displayedComponents: .date)
                .tint(Palette.DatePill.tint)
            StockTextField("Доставчик", text: $form.draft.supplier, example: "По избор")
            missing(.delivery)
        }
    }

    private var more: some View {
        FormListSection("Още") {
            StockTextField("Номер на партидата", text: $form.draft.lotCode, example: "По избор")
            Toggle("Срок на годност", isOn: $form.draft.hasExpiry)
            if form.draft.hasExpiry {
                DatePicker("Годна до", selection: expiry, displayedComponents: .date)
                    .tint(Palette.DatePill.tint)
            }
            missing(.more)
        }
    }
}

extension StockReceiptView {
    /// The picker has to show some day; nothing is kept until one is picked,
    /// and the note under it says so.
    private var expiry: Binding<Date> {
        Binding { form.draft.expiry ?? Date() } set: { form.draft.expiry = $0 }
    }
}

/// «Продукт»: one of the farm's own, or a new one.
///
/// Nothing is ever chosen by nearness. The near names are listed first and
/// the person taps the one they meant.
private struct StockReceiptProductSection: View {
    @Bindable var form: StockReceiptForm
    let catalogue: StockCatalogue

    /// A farm of sixty products is searched, not scrolled past.
    private static let listed = 5

    private var items: [InputItem] { catalogue.items.value ?? [] }
    private var units: [Unit] { catalogue.units.value ?? [] }
    private var isRead: Bool { catalogue.items.value != nil && catalogue.units.value != nil }

    var body: some View {
        FormListSection("Продукт") {
            if form.locked {
                // What was sent. Opened again from the conversation it is
                // shown before the list has been read, or without it.
                rows.disabled(true)
            } else if let failure = catalogue.failure, !isRead {
                Text(failure)
                    .font(.footnote)
                    .foregroundStyle(Palette.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
                Button("Опитай пак") { Task { await catalogue.load() } }
                    .foregroundStyle(Palette.Gold.text)
                    .accessibilityInputLabels(A11y.Spoken.retry)
            } else if !isRead || form.awaitsMatch {
                HStack(spacing: 12) {
                    ProgressView()
                    Text("Четем Вашите продукти…").foregroundStyle(Palette.secondaryText)
                }
                .accessibilityElement(children: .combine)
            } else {
                rows
                if let missing = form.missing(among: items), missing.place == .product, !isTaken {
                    StockFormNote(missing.text)
                }
            }
        }
    }

    @ViewBuilder
    private var rows: some View {
        switch form.draft.product {
        case .none: search
        case .existing(let item): chosen(item)
        case .new: newProduct
        }
    }

    // MARK: Choosing

    @ViewBuilder
    private var search: some View {
        let found = ProductMatch.suggestions(form.draft.name, in: items)
        StockTextField("Име", text: $form.draft.name, example: "Търсете или въведете име")
        if form.onlyNear, !found.isEmpty, !typed.isEmpty {
            StockFormNote("Нямате продукт с точно това име. Изберете от близките или добавете нов.")
        }
        ForEach(found.prefix(Self.listed)) { item in
            StockProductChoice(item: item) { form.draft.choose(item, units: units) }
        }
        if found.count > Self.listed {
            StockFormNote("Още \(found.count - Self.listed). Напишете част от името.")
        }
        if !isTaken {
            Button {
                form.draft.makeNew(units: units)
            } label: {
                Label(newTitle, systemImage: "plus")
                    .fixedSize(horizontal: false, vertical: true)
                    .contentShape(Rectangle())
            }
            .foregroundStyle(Palette.Gold.text)
            .accessibilityInputLabels(A11y.spokenNames("Нов продукт", "New product"))
        }
    }

    private var typed: String { form.draft.name.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var newTitle: String { typed.isEmpty ? "Нов продукт" : "Нов продукт „\(typed)“" }

    private var match: ProductMatch { ProductMatch.of(form.draft.name, in: items) }
    private var isTaken: Bool { if case .exact = match { true } else { false } }

    // MARK: Chosen

    @ViewBuilder
    private func chosen(_ item: InputItem) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(item.name)
                .font(.headline)
                .fixedSize(horizontal: false, vertical: true)
            Text(StockProductChoice.detail(item))
                .font(.footnote)
                .foregroundStyle(Palette.secondaryText)
        }
        .accessibilityElement(children: .combine)
        changeButton
    }

    private var changeButton: some View {
        Button("Смени продукта") { form.draft.clearProduct() }
            .foregroundStyle(Palette.Gold.text)
            .accessibilityInputLabels(A11y.spokenNames("Смени продукта", "Смени", "Change product"))
    }

    // MARK: New

    @ViewBuilder
    private var newProduct: some View {
        StockTextField("Име на новия продукт", text: $form.draft.name, example: "напр. Амониев нитрат")
        near
        MenuPicker("Вид", english: "Category", selection: $form.draft.category,
                   value: form.draft.category?.label ?? "Изберете") {
            if form.draft.category == nil { Text("Изберете").tag(StockCategory?.none) }
            ForEach(StockCategory.allCases) { Text($0.label).tag(StockCategory?.some($0)) }
        }
        if form.draft.category == .pesticide {
            StockTextField("Номер на разрешението", text: $form.draft.registrationText, example: "От етикета")
            FieldRow("Карантинен срок, дни") {
                TextField("Дни", text: $form.draft.quarantineText, prompt: .fieldPrompt("0"))
                    .keyboardType(.numberPad)
                    .multilineTextAlignment(.trailing)
            }
        }
        changeButton
    }

    /// The products the new name is close to, so the same one is not kept
    /// twice under two names.
    @ViewBuilder
    private var near: some View {
        let similar: [InputItem] = switch match {
        case .exact(let item): [item]
        case .close(let items): items
        case .none: []
        }
        if !similar.isEmpty {
            StockFormNote(isTaken ? "Вече имате продукт с това име:" : "Имате продукти с близки имена:")
            ForEach(similar) { item in
                StockProductChoice(item: item) { form.draft.choose(item, units: units) }
            }
        }
    }
}

/// One of the farm's products to tap: its name, and what tells it from
/// another with a like name.
private struct StockProductChoice: View {
    let item: InputItem
    let choose: () -> Void

    static func detail(_ item: InputItem) -> String {
        [StockCategory.label(for: item.category), item.defaultUnit.map { "води се в\(StockText.space)\(StockUnits.word($0))" }]
            .compactMap(\.self).joined(separator: ", ")
    }

    var body: some View {
        Button(action: choose) {
            VStack(alignment: .leading, spacing: 2) {
                Text(item.name)
                    .fixedSize(horizontal: false, vertical: true)
                Text(Self.detail(item))
                    .font(.footnote)
                    .foregroundStyle(Palette.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        // No input label: a product's name is data, and Voice Control
        // answers to the visible text.
        .buttonStyle(.plain)
    }
}

/// What the stock was and what it is.
private struct StockReceiptSaved: View {
    let saved: StockReceiptForm.Saved
    let name: String

    var body: some View {
        List {
            FormListSection("Записано") {
                Label(saved.answer?.item.name ?? name, systemImage: "checkmark.circle.fill")
                    .font(.headline)
                    .foregroundStyle(Palette.success)
                    .fixedSize(horizontal: false, vertical: true)
                if let answer = saved.answer {
                    FormFact(label: "Имаше", value: answer.beforeText)
                    FormFact(label: "Сега има", value: answer.afterText, emphasis: true, emphasisColor: .primary)
                    if answer.costEntryId != nil {
                        StockFormNote("Покупката е записана и в „Разходи“.")
                    }
                } else {
                    StockFormNote("Доставката е записана. Новата наличност ще видите в „Склад“.")
                }
            }
        }
        .formList()
        .pageBackground()
        .onAppear { AccessibilityNotification.Announcement(spoken).post() }
    }

    private var spoken: String {
        guard let answer = saved.answer else { return "Доставката е записана." }
        return "Доставката е записана. Имаше \(answer.beforeText), сега има \(answer.afterText)."
    }
}
