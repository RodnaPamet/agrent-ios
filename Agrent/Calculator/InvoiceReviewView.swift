import SwiftUI

/// «От фактура» (#482): an invoice's lines, read by the server, for the
/// person to check and correct, then «Запиши» — the owner's "fill the form,
/// you tap «Запиши»". Nothing is stored before that tap; the save is the
/// ordinary sheet, one expense per line, each pointing at the invoice.
struct InvoiceReviewView: View {
    let onSaved: () -> Void

    @State private var form: InvoiceForm
    @State private var crops: [CropChoice]

    @Environment(\.dismiss) private var dismiss

    init(form: InvoiceForm, crops: [CropChoice], onSaved: @escaping () -> Void) {
        _form = State(initialValue: form)
        _crops = State(initialValue: crops)
        self.onSaved = onSaved
    }

    private var review: InvoiceReview { form.review }

    var body: some View {
        NavigationStack {
            PageForm {
                Section {
                    Text(review.checkFirstText)
                        .font(.subheadline)
                        .fixedSize(horizontal: false, vertical: true)
                    ForEach(review.warnings, id: \.code) { warning in
                        Label(InvoiceReview.text(warning), systemImage: "exclamationmark.triangle")
                            .font(.footnote)
                            .foregroundStyle(Palette.warning)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                if let failure = form.failure {
                    Section(titled: failure.isUnknown ? "Неясен резултат" : "Не е записано") {
                        StockWriteFailureRow(failure: failure)
                    }
                }
                ForEach(Array(review.rows.indices), id: \.self) { index in
                    rowSection(index)
                }
            }
            .inlineTitle(review.title)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Отказ") { dismiss() }
                        .disabled(form.saving)
                        .accessibilityInputLabels(A11y.Spoken.cancel)
                }
                ToolbarItem(placement: .confirmationAction) {
                    if form.saving {
                        ProgressView()
                    } else if form.isUnknown {
                        Button("Опитай пак") { Task { await save() } }
                            .accessibilityInputLabels(A11y.spokenNames("Опитай пак", "Опитай", "Retry"))
                    } else {
                        Button("Запиши") { Task { await save() } }
                            .disabled(!form.maySave)
                            .accessibilityInputLabels(A11y.Spoken.save)
                    }
                }
            }
            .interactiveDismissDisabled(form.saving)
            .task { if crops.isEmpty { await loadCrops() } }
            // With its answer lost it is kept, and opened again as it is.
            .onDisappear { InvoiceForms.shared.putAway(form) }
        }
    }

    @ViewBuilder
    private func rowSection(_ index: Int) -> some View {
        let row = $form.review.rows[index]
        Section(titled: "Ред \(index + 1)") {
            MenuPicker("Вид", selection: row.category, value: row.wrappedValue.category.label) {
                ForEach(CostCategory.selectable, id: \.self) { Text($0.label).tag($0) }
            }
            FieldRow("Сума, EUR") {
                TextField("Сума", text: row.amountText, prompt: .fieldPrompt("0,00"))
                    .keyboardType(.decimalPad)
                    .multilineTextAlignment(.trailing)
            }
            DatePicker("Дата", selection: row.incurredOn, displayedComponents: .date)
                .tint(Palette.DatePill.tint)
            TextField("Доставчик", text: row.supplier, prompt: .fieldPrompt("Доставчик"))
            TextField("Бележка", text: row.note, prompt: .fieldPrompt("Бележка"), axis: .vertical)
            MenuPicker("За", selection: row.attribution, value: InvoiceReview.label(row.wrappedValue.attribution)) {
                Text(InvoiceReview.farmLabel).tag(InvoiceReview.Attribution.farm)
                ForEach(crops) { crop in
                    Text(crop.name).tag(InvoiceReview.Attribution.crop(crop.id))
                }
            }
            if let problem = review.problems.first(where: { Self.row(of: $0) == index }) {
                Text(InvoiceReview.text(problem))
                    .font(.footnote)
                    .foregroundStyle(Palette.error)
            }
            if review.rows.count > 1 {
                Button("Премахни реда", role: .destructive) {
                    form.review.rows.remove(at: index)
                }
                .disabled(form.locked)
                .accessibilityInputLabels(A11y.spokenNames("Премахни реда", "Премахни"))
            }
        }
        .disabled(form.locked)
    }

    static func row(of problem: InvoiceReview.Problem) -> Int? {
        switch problem {
        case .noLines: nil
        case .categoryMissing(let row), .amountUnreadable(let row), .amountOutOfRange(let row): row
        }
    }

    /// The crops with land, as «Нов разход» offers them, read here when the
    /// review was opened from somewhere that had none («Документи»).
    private func loadCrops() async {
        guard let data = try? await APIClient.shared.data(for: CalculatorAPI.path),
              let payload = try? await CalculatorAPI.decode(from: data) else { return }
        crops = CropChoice.from(payload.rows)
    }

    private func save() async {
        guard await form.save() else { return }
        onSaved()
        dismiss()
    }
}
