import SwiftUI

/// A laboratory's report, typed as it says it (agri-saas #4012): a new one, or
/// a correction, which also has «Изтрий анализа».
struct SoilAnalysisSheet: View {
    let parcelID: String
    var editing: SoilAnalysis? = nil
    /// Said on top when the form was not opened from the parcel itself.
    var parcelName: String? = nil
    /// A report attached in the conversation, read as soon as this opens.
    var paper: AttachedFile? = nil
    let onSaved: () -> Void

    @State private var draft = SoilAnalysisDraft()
    @State private var original = SoilAnalysisDraft()
    @State private var started = false
    @State private var saving = false
    @State private var confirming = false
    @State private var failure: String?
    @State private var attempt: KeyedAttempt<SoilAnalysisBody>?
    @State private var reader = SoilReportReader()
    /// The paper did not say its day: saving waits until the person has.
    @State private var dayIsUnknown = false
    @Environment(\.dismiss) private var dismiss

    private var unchanged: Bool { draft == original }
    private var problem: String? {
        draft.problem ?? (dayIsUnknown ? "Изберете деня на пробата: протоколът не го казва." : nil)
    }

    var body: some View {
        NavigationStack {
            PageForm {
                if let parcelName { PreparedPlace(name: parcelName) }
                if editing == nil { SoilReportReading(reader: reader, paper: paper) { fill($0) } }
                Section {
                    DatePicker("Проба от", selection: $draft.day, in: ...Date(), displayedComponents: .date)
                        .tint(Palette.DatePill.tint)
                        .onChange(of: draft.day) { dayIsUnknown = false }
                    if dayIsUnknown {
                        // The day shown may be the right one, and then there is nothing to change.
                        Button("Да, пробата е от \(BgDate.full(draft.day))", systemImage: "checkmark") { dayIsUnknown = false }
                    }
                    TextField("Лаборатория", text: $draft.laboratory, prompt: .fieldPrompt("Лаборатория (по избор)"))
                        .onChange(of: draft.laboratory) { _, now in
                            draft.laboratory = String(now.prefix(SoilAnalysisDraft.maxLaboratory))
                        }
                    number("Дълбочина от, см", text: $draft.from, keyboard: .numberPad)
                    number("Дълбочина до, см", text: $draft.to, keyboard: .numberPad)
                } header: {
                    SectionHeader("Проба")
                }
                Section {
                    ForEach(SoilReport.Value.allCases, id: \.self) { kind in
                        number(kind.label, spoken: kind.spoken, text: text(of: kind), keyboard: .decimalPad)
                        if !kind.units.isEmpty { unitPicker(kind) }
                    }
                } header: {
                    InfoHeader("Резултати", explains: "Препишете числата, както са в протокола, със същата мярка. Каквото не е мерено, оставете празно.")
                } footer: {
                    SectionFooter {
                        if let failure {
                            Text(failure).foregroundStyle(Palette.error)
                        } else if !unchanged, let problem {
                            Text(problem)
                        }
                    }
                }
                Section {
                    TextField("Бележка", text: $draft.notes, prompt: .fieldPrompt("Бележка (по избор)"), axis: .vertical)
                        .lineLimit(1...6)
                        .onChange(of: draft.notes) { _, now in
                            draft.notes = String(now.prefix(SoilAnalysisDraft.maxNotes))
                        }
                }
                if editing != nil {
                    Section {
                        Button("Изтрий анализа", role: .destructive) { confirming = true }
                            .disabled(saving)
                    }
                }
            }
            .inlineTitle(editing == nil ? ParcelHistoryCopy.soil : "Промени анализа")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Отказ") { dismiss() }
                        .disabled(saving)
                        .accessibilityInputLabels(A11y.Spoken.cancel)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Запази") { Task { await save() } }
                        .disabled(problem != nil || unchanged || saving)
                        .accessibilityHint(problem ?? "")
                        .accessibilityInputLabels(A11y.Spoken.save)
                }
            }
            .interactiveDismissDisabled(saving || !unchanged || reader.phase == .reading)
            .confirmationDialog("Да изтрия ли анализа от \(editing?.title ?? "")?", isPresented: $confirming,
                                titleVisibility: .visible) {
                Button("Изтрий", role: .destructive) { Task { await remove() } }
                Button("Отказ", role: .cancel) {}
            }
            .onAppear {
                guard !started else { return }
                started = true
                if let editing { draft = SoilAnalysisDraft(editing) }
                original = draft
            }
        }
    }

    private func text(of kind: SoilReport.Value) -> Binding<String> {
        Binding(get: { draft.values[kind] ?? "" }, set: { draft.values[kind] = $0 })
    }

    private func number(_ title: String, spoken: String? = nil, text: Binding<String>,
                        keyboard: UIKeyboardType) -> some View {
        FieldRow(title, spoken: spoken) {
            TextField(title, text: text, prompt: .fieldPrompt("—"))
                .keyboardType(keyboard)
                .multilineTextAlignment(.trailing)
        }
    }

    private func unitPicker(_ kind: SoilReport.Value) -> some View {
        MenuPicker("\(kind.label), мярка", selection: Binding(get: { draft.units[kind] }, set: { draft.units[kind] = $0 }),
                   value: draft.units[kind]?.label ?? "—") {
            Text("—").tag(SoilReport.Unit?.none)
            ForEach(kind.units, id: \.self) { unit in
                Text(unit.label).accessibilityLabel(unit.spoken).tag(SoilReport.Unit?.some(unit))
            }
        }
    }

    private func fill(_ sample: SoilReportScan.Sample) {
        draft.fill(sample.report)
        if let day = sample.day { draft.day = day }
        dayIsUnknown = sample.day == nil
    }

    private func save() async {
        guard problem == nil, !saving else { return }
        saving = true
        failure = nil
        defer { saving = false }
        do {
            if let editing {
                try await ParcelHistoryAPI.updateSoilAnalysis(parcelID: parcelID, analysisID: editing.id, draft.body)
            } else {
                let next = KeyedAttempt.next(for: draft.body, after: attempt)
                attempt = next
                try await ParcelHistoryAPI.createSoilAnalysis(parcelID: parcelID, next.body, idempotencyKey: next.key)
            }
            onSaved()
            dismiss()
        } catch {
            failure = UserMessage.text(for: error)
        }
    }

    private func remove() async {
        guard let editing, !saving else { return }
        saving = true
        failure = nil
        defer { saving = false }
        do {
            try await ParcelHistoryAPI.deleteSoilAnalysis(parcelID: parcelID, analysisID: editing.id)
            onSaved()
            dismiss()
        } catch {
            failure = UserMessage.text(for: error)
        }
    }
}
