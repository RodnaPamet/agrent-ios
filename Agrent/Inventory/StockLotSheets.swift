import SwiftUI

/// «Преброй»: what is really there, for one lot (#905).
struct StockCountSheet: View {
    @State private var count: StockCount
    /// Something may have changed on the server: read the stock again.
    let onChange: () -> Void
    @Environment(\.dismiss) private var dismiss

    init(lot: InventoryLot, onChange: @escaping () -> Void) {
        _count = State(initialValue: StockCount(lot: lot))
        self.onChange = onChange
    }

    var body: some View {
        NavigationStack {
            List {
                if let failure = count.failure {
                    FormListSection(failure.isUnknown ? "Неясен резултат" : "Не е записано") {
                        StockWriteFailureRow(failure: failure)
                    }
                }
                FormListSection("Записано") {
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
                    if let difference = count.differenceText { StockFormNote(difference) }
                    StockTextField("Причина", text: $count.reason, example: StockCount.usualReason)
                }
                .disabled(count.locked)
            }
            .formList()
            .scrollDismissesKeyboard(.interactively)
            .pageBackground()
            .inlineTitle("Преброй")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Отказ") {
                        if count.failure?.isUnknown == true { onChange() }
                        dismiss()
                    }
                    .disabled(count.saving)
                    .accessibilityInputLabels(A11y.Spoken.cancel)
                }
                ToolbarItem(placement: .confirmationAction) {
                    if count.saving {
                        ProgressView().accessibilityLabel("Записва се")
                    } else {
                        let unknown = count.failure?.isUnknown == true
                        Button(unknown ? "Опитай пак" : "Запиши") { Task { await save() } }
                            .disabled(count.problem != nil)
                            .accessibilityHint(count.problem ?? "")
                            .accessibilityInputLabels(unknown ? A11y.Spoken.retry : A11y.Spoken.record)
                    }
                }
            }
        }
        .interactiveDismissDisabled(count.locked)
        .onChange(of: count.failure) { _, failure in
            if let failure { AccessibilityNotification.Announcement(failure.message).post() }
        }
        .onChange(of: count.moved) { _, moved in
            guard moved else { return }
            AccessibilityNotification.Announcement("Наличността се промени: \(count.lot.amountText).").post()
        }
    }

    private func save() async {
        guard await count.save() else { return }
        onChange()
        dismiss()
    }
}

/// «Въведи цена» / «Промени цената» of one lot.
struct StockPriceSheet: View {
    let lot: InventoryLot
    let onChange: () -> Void
    @State private var text: String
    @State private var saving = false
    @State private var failure: StockWriteFailure?
    @Environment(\.dismiss) private var dismiss

    init(lot: InventoryLot, onChange: @escaping () -> Void) {
        self.lot = lot
        self.onChange = onChange
        _text = State(initialValue: lot.unitCostAmount.map(NewListingView.fieldText) ?? "")
    }

    private var entry: StockPrice.Entry { StockPrice.read(text, had: lot.unitCostAmount) }
    private var problem: String? { if case .problem(let words) = entry { words } else { nil } }

    var body: some View {
        NavigationStack {
            List {
                if let failure {
                    FormListSection(failure.isUnknown ? "Неясен резултат" : "Не е записано") {
                        StockWriteFailureRow(failure: failure)
                    }
                }
                FormListSection(lot.heading) {
                    Text(lot.item.name)
                        .font(.headline)
                        .fixedSize(horizontal: false, vertical: true)
                    FieldRow("Цена за 1 \(lot.unitWord), EUR") {
                        TextField("Цена", text: $text, prompt: .fieldPrompt("0,00"))
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                    }
                    .disabled(saving)
                    StockFormNote(lot.unitCostAmount == nil
                        ? "Важи за това, което вземете оттук нататък."
                        : "Важи за това, което вземете оттук нататък. Изтрийте я, ако не знаете цената.")
                }
            }
            .formList()
            .scrollDismissesKeyboard(.interactively)
            .pageBackground()
            // One short word: «Въведи цена» was cut between «Отказ» and
            // «Запиши» at the largest text sizes.
            .inlineTitle("Цена")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Отказ") {
                        if failure?.isUnknown == true { onChange() }
                        dismiss()
                    }
                    .disabled(saving)
                    .accessibilityInputLabels(A11y.Spoken.cancel)
                }
                ToolbarItem(placement: .confirmationAction) {
                    if saving {
                        ProgressView().accessibilityLabel("Записва се")
                    } else {
                        Button("Запиши") { Task { await save() } }
                            .disabled(problem != nil)
                            .accessibilityHint(problem ?? "")
                            .accessibilityInputLabels(A11y.Spoken.record)
                    }
                }
            }
        }
        .interactiveDismissDisabled(saving)
        .onChange(of: failure) { _, failure in
            if let failure { AccessibilityNotification.Announcement(failure.message).post() }
        }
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
            onChange()
            dismiss()
        } catch {
            failure = StockWriteFailure(error, after: previous)
        }
    }
}
