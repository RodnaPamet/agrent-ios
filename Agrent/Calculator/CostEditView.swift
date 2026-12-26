import SwiftUI

/// «Промени разхода» (#907): the amount, the kind, the day, the supplier and
/// the note of one expense. What it was split over, and the invoice it came
/// from, are not on the form and are not sent.
struct CostEditView: View {
    let cost: CostEntry
    let onSaved: () -> Void
    @State private var edit: CostEdit

    init(cost: CostEntry, proposed: [AssistantProposal.FieldChange] = [], onSaved: @escaping () -> Void) {
        self.cost = cost
        self.onSaved = onSaved
        _edit = State(initialValue: CostEdit(cost, proposed: proposed))
    }

    static let title = "Промени разхода"

    private var problem: String? { edit.problem ?? (edit.patch.isEmpty ? "Няма промени за запазване." : nil) }

    var body: some View {
        RecordEditSheet(title: Self.title, lines: edit.proposed.all, problem: problem,
                        message: { UserMessage.text(for: $0) }, save: save) {
            Section {
                FieldRow("Сума, \(cost.currency)") {
                    TextField("Сума", text: $edit.amountText, prompt: .fieldPrompt("0,00"))
                        .keyboardType(.decimalPad)
                        .multilineTextAlignment(.trailing)
                }
                MenuPicker("Вид", selection: $edit.category, value: edit.category.label) {
                    // A kind this build does not know stays what it is
                    // until another is picked.
                    if cost.category == .unknown { Text(cost.category.label).tag(cost.category) }
                    ForEach(CostCategory.selectable, id: \.self) { Text($0.label).tag($0) }
                }
                DatePicker("Дата", selection: $edit.day, displayedComponents: .date)
                    .tint(Palette.DatePill.tint)
                TextField("Доставчик", text: $edit.supplier, prompt: .fieldPrompt("Доставчик"))
                TextField("Бележка", text: $edit.details, prompt: .fieldPrompt("Бележка"), axis: .vertical)
            } header: {
                SectionHeader("Разход")
            }
        }
    }

    private func save() async throws {
        try await CostsAPI.update(cost.id, edit.patch)
        CostChanges.shared.changed()
        onSaved()
    }
}

/// The expense read first, then its form, with the assistant's changes in it
/// when there are any. Read by hand too (#921): the list leaves out the note.
struct PreparedCostEdit: View {
    let recordID: String
    var changes: [AssistantProposal.FieldChange] = []
    let onSaved: () -> Void

    var body: some View {
        PreparedRecord(title: CostEditView.title) {
            try await CostsAPI.entry(recordID)
        } form: { cost in
            CostEditView(cost: cost, proposed: changes, onSaved: onSaved)
        }
    }
}

/// The expense opened by itself, with nothing prepared in it and so nothing to
/// report back to a conversation.
struct CostEditByHand: View {
    let recordID: String

    var body: some View {
        PreparedCostEdit(recordID: recordID, onSaved: {})
    }
}
