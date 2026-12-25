import SwiftUI

/// «Преброяване» (#906): how much there is of each product, and from when the
/// diary deducts.
struct FirstCountView: View {
    let onSaved: (String) -> Void

    @State private var count: FirstCount?
    @State private var failure: String?
    @State private var catalogue = StockCatalogue()
    @Environment(\.dismiss) private var dismiss

    private var isUnknown: Bool { count?.failure?.isUnknown == true }

    var body: some View {
        NavigationStack {
            Group {
                if let count {
                    form(count)
                } else if let failure {
                    ErrorState(message: failure) { await load() }
                } else {
                    ProgressView("Зареждане…").frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .pageBackground()
            .inlineTitle("Преброяване")
            .toolbar { bar }
        }
        .interactiveDismissDisabled(count?.saving == true || count?.typed.isEmpty == false)
        .task { await load() }
        .task { await catalogue.load() }
    }

    @ToolbarContentBuilder
    private var bar: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) {
            Button("Отказ") { dismiss() }
                .disabled(count?.saving == true)
                .accessibilityInputLabels(A11y.Spoken.cancel)
        }
        ToolbarItem(placement: .confirmationAction) {
            if count?.saving == true {
                ProgressView().accessibilityLabel("Записва се")
            } else {
                Button(isUnknown ? "Опитай пак" : "Запиши") { Task { await save() } }
                    .disabled(count?.body == nil)
                    .accessibilityInputLabels(isUnknown ? A11y.Spoken.retry : A11y.Spoken.record)
            }
        }
    }

    private func form(_ count: FirstCount) -> some View {
        List {
            if let failure = count.failure {
                FormListSection(failure.isUnknown ? "Неясен резултат" : "Не е записано") {
                    StockWriteFailureRow(failure: failure)
                }
            }
            FormListSection("Дневникът приспада от") {
                day(count)
                StockFormNote(count.isAfterWork
                    ? "Въведете колко остава след работата днес."
                    : "Въведете колко сте имали преди работата за деня.")
            }
            FormListSection("Продукти") {
                StockFormNote("Празно поле остава, както е в склада.")
                ForEach(count.products) { FirstCountRow(count: count, product: $0) }
                another(count)
            }
        }
        .formList()
        .pageBackground()
        .scrollDismissesKeyboard(.interactively)
        .disabled(count.saving)
    }

    @ViewBuilder
    private func day(_ count: FirstCount) -> some View {
        @Bindable var count = count
        if count.days.count > 1 {
            Picker("Дневникът приспада от", selection: $count.from) {
                ForEach(count.days, id: \.self) { Text($0 == count.days.last ? "Утре" : "Днес").tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
        } else if let day = BgDate.parseISODay(count.from) {
            Text(BgDate.full(day))
        }
    }

    @ViewBuilder
    private func another(_ count: FirstCount) -> some View {
        let others = count.others(catalogue.items.value ?? [])
        if !others.isEmpty {
            Menu {
                ForEach(others) { item in Button(item.name) { count.add(item) } }
            } label: {
                Label("Друг продукт", systemImage: "plus")
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
            }
            .foregroundStyle(Palette.Gold.text)
            .accessibilityInputLabels(A11y.spokenNames("Друг продукт", "Добави продукт", "Add product"))
        }
    }

    private func load() async {
        guard count == nil else { return }
        failure = nil
        do {
            count = FirstCount(try await InventoryAPI.countView())
        } catch {
            guard !Task.isCancelled else { return }
            failure = UserMessage.text(for: error)
        }
    }

    private func save() async {
        guard let result = await count?.save() else { return }
        onSaved(FirstCount.text(result))
        dismiss()
    }
}

/// One product: its name, what the books say, and what is there.
private struct FirstCountRow: View {
    let count: FirstCount
    let product: StockCountView.Product

    var body: some View {
        @Bindable var count = count
        VStack(alignment: .leading, spacing: 6) {
            Text(product.name)
                .font(.headline)
                .fixedSize(horizontal: false, vertical: true)
            StockFormNote("В склада: \(StockText.amount(product.onHand.value, product.unit.word))")
            FieldRow("Има, \(product.unit.word)", spoken: "\(product.name), има, \(product.unit.word)") {
                TextField("Има", text: $count[product.id].quantity, prompt: .fieldPrompt("Непреброено"))
                    .keyboardType(.decimalPad)
                    .multilineTextAlignment(.trailing)
            }
            if count.asksPrice(product) {
                FieldRow("Цена за 1\(StockText.space)\(product.unit.word), EUR",
                         spoken: "\(product.name), цена за 1 \(product.unit.word)") {
                    TextField("Цена", text: $count[product.id].price, prompt: .fieldPrompt("По избор"))
                        .keyboardType(.decimalPad)
                        .multilineTextAlignment(.trailing)
                }
            }
            if let problem = count.problem(product) {
                Text(problem).font(.footnote).foregroundStyle(Palette.error)
            }
        }
    }
}

/// On «Склад», over the shelves: since when the diary deducts, or that it does
/// not and how to start it.
struct StockUseNotice: View {
    let from: String?
    let start: () -> Void

    var body: some View {
        if let from {
            if let day = BgDate.parseISODay(from) {
                Text("Дневникът приспада от склада от \(BgDate.fullEndingSentence(day))")
                    .font(.footnote)
                    .foregroundStyle(Palette.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
        } else {
            Button(action: start) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Дневникът още не приспада от склада")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Palette.Gold.text)
                    Text("Натиснете и въведете колко имате. След това всяко пръскане и торене ще се приспада само.")
                        .font(.footnote)
                        .foregroundStyle(Palette.secondaryText)
                }
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityInputLabels(A11y.spokenNames("Преброяване", "Преброй", "Count"))
        }
    }
}
