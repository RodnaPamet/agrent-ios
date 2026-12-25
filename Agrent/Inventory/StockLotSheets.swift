import SwiftUI

/// The rows the two sheets scroll to.
private enum StockSheetRow { case failure, note }

/// A sheet's list, scrolled to why it was not saved: the failure stands over
/// the fields, and «Запиши» is pressed from under them.
private struct StockSheetList<Rows: View>: View {
    let failure: StockWriteFailure?
    /// What is said under the field while it is typed in.
    let note: String?
    @ViewBuilder let rows: Rows
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        ScrollViewReader { scroll in
            List {
                if let failure {
                    FormListSection(failure.isUnknown ? "Неясен резултат" : "Не е записано") {
                        StockWriteFailureRow(failure: failure).id(StockSheetRow.failure)
                    }
                }
                rows
            }
            .formList()
            .scrollDismissesKeyboard(.interactively)
            .pageBackground()
            .onChange(of: failure) { _, failure in
                guard let failure else { return }
                AccessibilityNotification.Announcement(failure.message).post()
                withAnimation { scroll.scrollTo(StockSheetRow.failure, anchor: .bottom) }
            }
            // Once the typing stops: said at every digit it would talk over
            // the keys. And at the largest sizes the note comes up under the
            // keyboard.
            .task(id: note) {
                guard let note else { return }
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled else { return }
                if typeSize.isAccessibilitySize {
                    withAnimation { scroll.scrollTo(StockSheetRow.note, anchor: .bottom) }
                }
                AccessibilityNotification.Announcement(note).post()
            }
        }
    }
}

/// «Преброй»: what is really there, for one lot (#905).
struct StockCountSheet: View {
    @State private var count: StockCount
    @Environment(\.dismiss) private var dismiss

    private let onSaved: () -> Void

    /// `counted` is a figure already said, to the assistant: typed in, and
    /// still the person's to check against the stock above it.
    init(lot: InventoryLot, counted: Decimal? = nil, onSaved: @escaping () -> Void = {}) {
        let count = StockCount(lot: lot)
        if let counted { count.countedText = NewListingView.fieldText(counted) }
        _count = State(initialValue: count)
        self.onSaved = onSaved
    }

    private var isUnknown: Bool { count.failure?.isUnknown == true }

    var body: some View {
        NavigationStack {
            StockSheetList(failure: count.failure, note: count.locked ? nil : count.noteText) {
                FormListSection("В склада") {
                    Text(count.lot.item.name)
                        .font(.headline)
                        .fixedSize(horizontal: false, vertical: true)
                    FormFact(label: "Партида", value: count.lot.lotCode)
                    FormFact(label: "Налично", value: count.lot.amountText)
                    if count.moved {
                        Label("Наличността се промени, докато броите. Проверете и запишете пак.",
                              systemImage: "exclamationmark.triangle")
                            .font(.footnote)
                            .foregroundStyle(Palette.warning)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                FormListSection("Преброено") {
                    FieldRow("Има, \(count.lot.unitWord)") {
                        TextField("Има", text: $count.countedText, prompt: .fieldPrompt("0"))
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                    }
                    if let note = count.noteText { StockFormNote(note).id(StockSheetRow.note) }
                    StockTextField("Причина", text: $count.reason, example: StockCount.usualReason)
                }
                .disabled(count.locked)
            }
            .inlineTitle("Преброй")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Отказ") {
                        // It may have landed after the last try gave up.
                        if isUnknown { StockChanges.shared.changed() }
                        dismiss()
                    }
                    .disabled(count.saving)
                    .accessibilityInputLabels(A11y.Spoken.cancel)
                }
                ToolbarItem(placement: .confirmationAction) {
                    if count.saving {
                        ProgressView().accessibilityLabel("Записва се")
                    } else {
                        Button(isUnknown ? "Опитай пак" : "Запиши") { Task { await save() } }
                            .disabled(count.problem != nil)
                            .accessibilityHint(count.problem ?? "")
                            .accessibilityInputLabels(isUnknown ? A11y.Spoken.retry : A11y.Spoken.record)
                    }
                }
            }
        }
        .interactiveDismissDisabled(count.locked)
        .onChange(of: count.moved) { _, moved in
            guard moved else { return }
            AccessibilityNotification.Announcement("Наличността се промени: \(count.lot.amountText).").post()
        }
    }

    private func save() async {
        guard await count.save() else { return }
        onSaved()
        dismiss()
    }
}

/// «Въведи цена» / «Промени цената» of one lot.
struct StockPriceSheet: View {
    let lot: InventoryLot
    /// The field as it opened: nothing is said about it until it is changed.
    private let opened: String
    @State private var text: String
    @State private var saving = false
    @State private var failure: StockWriteFailure?
    @Environment(\.dismiss) private var dismiss

    init(lot: InventoryLot) {
        self.lot = lot
        opened = lot.unitCostAmount.map(NewListingView.fieldText) ?? ""
        _text = State(initialValue: opened)
    }

    private var isUnknown: Bool { failure?.isUnknown == true }
    private var note: String? { text == opened ? nil : problem }

    private var entry: StockPrice.Entry { StockPrice.read(text, had: lot.unitCostAmount) }
    private var problem: String? { if case .problem(let words) = entry { words } else { nil } }

    var body: some View {
        NavigationStack {
            StockSheetList(failure: failure, note: note) {
                FormListSection(lot.heading) {
                    Text(lot.item.name)
                        .font(.headline)
                        .fixedSize(horizontal: false, vertical: true)
                    FieldRow("Цена за 1\(StockText.space)\(lot.unitWord), EUR") {
                        TextField("Цена", text: $text, prompt: .fieldPrompt("0,00"))
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                    }
                    .disabled(saving)
                    if let note { StockFormNote(note).id(StockSheetRow.note) }
                    StockFormNote(lot.unitCostAmount == nil
                        ? "Важи за това, което вземете оттук нататък."
                        : "Важи за това, което вземете оттук нататък. Изтрийте я, ако не знаете цената.")
                }
            }
            // One short word: «Въведи цена» was cut between «Отказ» and
            // «Запиши» at the largest text sizes.
            .inlineTitle("Цена")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Отказ") {
                        if isUnknown { StockChanges.shared.changed() }
                        dismiss()
                    }
                    .disabled(saving)
                    .accessibilityInputLabels(A11y.Spoken.cancel)
                }
                ToolbarItem(placement: .confirmationAction) {
                    if saving {
                        ProgressView().accessibilityLabel("Записва се")
                    } else {
                        Button(isUnknown ? "Опитай пак" : "Запиши") { Task { await save() } }
                            .disabled(problem != nil)
                            .accessibilityHint(problem ?? "")
                            .accessibilityInputLabels(isUnknown ? A11y.Spoken.retry : A11y.Spoken.record)
                    }
                }
            }
        }
        .interactiveDismissDisabled(saving || isUnknown)
    }

    /// The same price twice is the same lot, so the fields stay open after a
    /// lost answer and any price may be sent again.
    private func save() async {
        guard case .changed(let price) = entry, !saving else { return }
        saving = true
        let previous = failure
        failure = nil
        defer { saving = false }
        do {
            try await InventoryAPI.setPrice(lot.id, price)
            StockChanges.shared.changed()
            dismiss()
        } catch {
            failure = StockWriteFailure(error, after: previous)
            if isUnknown { StockChanges.shared.changed() }
        }
    }
}
