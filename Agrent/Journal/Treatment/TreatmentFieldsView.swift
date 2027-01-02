import SwiftUI

/// «Ново мероприятие», step one: what was done (agrent-ios#293).
///
/// Every field the ДНЕВНИК prints for the kind, all required, and «Напред»
/// only once they are filled. The parts that are not typed say so: the
/// earliest harvest date is computed from the date and the quarantine
/// period, and the treated area comes from the parcels chosen next.
///
/// The product field is the parcel sheet's — typed, matched against the
/// farm's catalogue, with its suggestions — so a product is named the same
/// way wherever it is recorded.
struct TreatmentFieldsView: View {
    @Binding var draft: TreatmentDraft
    /// The farm's crops, and the one chosen: here since agri-saas #4123, with
    /// its growth stage under it. Its parcels are the next step's.
    @Binding var cropKey: String?
    let crops: LoadState<[TreatmentPlace.Crop]>
    let reference: OperationReferenceStore
    let onNext: () -> Void
    @State private var register = RegisterProductsStore()

    private var catalogue: [InputItem]? { reference.items.value }
    private var units: [Unit] { reference.units.value ?? [] }
    private var typed: TypedProduct { draft.typed(in: catalogue) }
    private var crop: TreatmentPlace.Crop? { crops.value?.first { $0.key == cropKey } }
    /// A list that did not load, or is empty, is said on the next step, where
    /// it can be read again: it does not hold the person here.
    private var problems: [TreatmentDraft.Problem] {
        let asksCrop = crop == nil && crops.value?.isEmpty == false
        return (asksCrop ? [.cropMissing] : []) + draft.problems(catalogue: catalogue)
    }
    private var hasStage: Bool { draft.activity == nil && draft.kind != .seed }
    private var asksStartTime: Bool { draft.activity == nil && draft.kind == .spray }

    private var suggestions: [InputItem] {
        TypedProduct.suggestions(for: draft.productText, use: draft.kind.use,
                                 in: catalogue ?? [])
    }

    var body: some View {
        PageForm {
            Section {
                // A menu, not segments: five kinds don't fit one row in
                // Bulgarian. Spraying and fertilising first, then other work
                // (#439), which records no product or dose.
                MenuPicker("Вид", selection: $draft.entryKind, value: draft.entryKind.label) {
                    ForEach(EntryKind.all) { Text($0.label).tag($0) }
                }
                DatePicker("Дата", selection: $draft.date, in: ...Date(), displayedComponents: .date)
                    .tint(Palette.DatePill.tint)
                if asksStartTime { StartTimeRows(time: $draft.startTime) }
                if crops.value?.isEmpty != true {
                    MenuPicker("Култура", english: "Crop", selection: $cropKey, value: crop?.label ?? cropPrompt) {
                        Text("—").tag(String?.none)
                        ForEach(crops.value ?? []) { Text("\($0.label) (\($0.parcelCount))").tag(String?.some($0.key)) }
                    }
                    .disabled(crops.value == nil)
                    if hasStage {
                        GrowthStageRows(text: $draft.phenophaseText, stages: crop?.stages ?? [], waitsForCrop: crop == nil)
                    }
                }
            } footer: {
                SectionFooter { if hasStage { Text(asksStartTime ? Self.bothOptional : Self.phenophaseOptional) } }
            }

            // A treatment's own fields; other work has none of them (#439).
            if draft.activity == nil {
                productSection

                if draft.kind == .spray {
                    Section(titled: "Вредител") {
                        TextField("Вредител", text: $draft.pestText,
                                  prompt: .fieldPrompt(Self.pestExample), axis: .vertical)
                            .promptRoom(Self.pestExample)
                    }
                }

                Section(titled: draft.kind.doseWord) {
                    FieldRow("Количество") {
                        TextField("0", text: $draft.doseText, prompt: .fieldPrompt("0"))
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                    }
                    MenuPicker("Мерна единица", selection: $draft.doseUnit, value: draft.doseUnit?.symbol ?? "—") {
                        Text("—").tag(Unit?.none)
                        ForEach(units) { Text($0.symbol).tag(Unit?.some($0)) }
                    }
                }

                if draft.kind == .spray {
                    Section {
                        // The unit in the prompt, not the title, as on the parcel
                        // sheet: «Карантинен срок, дни» was cut at the default size.
                        FieldRow("Карантинен срок", spoken: "Карантинен срок в дни") {
                            TextField("дни", text: $draft.quarantineText, prompt: .fieldPrompt("дни"))
                                .keyboardType(.numberPad)
                                .multilineTextAlignment(.trailing)
                        }
                        ValueRow("Най-ранна дата за прибиране") {
                            Text(draft.earliestHarvest.map(BgDate.full) ?? "—")
                                .accessibilityLabel(draft.earliestHarvest.map(BgDate.full) ?? "не е изчислена")
                        }
                    } header: {
                        InfoHeader("Карантинен срок", explains: Self.harvestNote)
                    }

                    Section {
                        MenuPicker("Техника", selection: $draft.technique, value: draft.technique.label) {
                            ForEach(ApplicationTechnique.allCases) { Text($0.label).tag($0) }
                        }
                    }
                }
            }

            if draft.activity == .harvest {
                Section {
                    FieldRow("Количество", spoken: "Прибрано количество в килограми") {
                        TextField("кг", text: $draft.harvestText, prompt: .fieldPrompt("кг"))
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                    }
                } header: {
                    InfoHeader("Прибрано, кг", explains: Self.harvestKgNote)
                }
            }

            Section {
                if let problem = problems.first {
                    Text(problem.text)
                        .font(.footnote)
                        .foregroundStyle(Palette.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    FoldedNote(Self.areaNote)
                }
            }
        }
        .inlineTitle("Ново мероприятие")
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Напред", action: onNext)
                    .disabled(!problems.isEmpty)
                    // Why it is dimmed, where the dimmed button is: the
                    // reason itself is the last row of a long form.
                    .accessibilityHint(problems.first?.text ?? "")
                    .accessibilityInputLabels(A11y.Spoken.next)
            }
        }
        .onChange(of: typed) { _, now in draft.prefill(from: now, units: units) }
        .onChange(of: units) { _, now in
            draft.prefill(from: typed, units: now)
            // After the product's default, so the unit said in the chat wins.
            draft.applySaidUnit(units: now)
        }
        .task { await reference.load() }
        .task { await register.load() }
    }

    private var cropPrompt: String {
        switch crops {
        case .loading: "Зарежда се…"
        case .failed: "На следващата стъпка"
        case .loaded: "Изберете"
        }
    }

    /// The register's names for what is typed so far (agri-saas #4037). None once
    /// the text is one of them, or a product the farm has.
    private var hints: [RegisterProduct] {
        guard draft.kind == .spray, draft.activity == nil else { return [] }
        if case .existing = typed { return [] }
        let found = RegisterProduct.hints(for: draft.productText, in: register.products)
        return found.contains { $0.name == draft.productText } ? [] : found
    }

    private func take(_ product: RegisterProduct) {
        draft.productText = product.name
        draft.registrationText = product.number
    }

    @ViewBuilder
    private var productSection: some View {
        Section(titled: draft.kind.inputLabel) {
            TextField(draft.kind.productField, text: $draft.productText,
                      prompt: .fieldPrompt(draft.kind.productField))
                .autocorrectionDisabled()

            if !hints.isEmpty { RegisterHintsRow(hints: hints, onPick: take) }

            // The farm's own products the typed text is part of — a tap takes
            // the stored name rather than a near-copy.
            ForEach(suggestions) { item in
                Button(item.name) { draft.productText = item.name }
                    .accessibilityHint("Попълва това наименование")
            }

            switch typed {
            case .existing:
                note("Продуктът е в каталога на стопанството.")
            case .new where draft.kind == .spray:
                // Not for a name taken from the list, which brings its number
                // (owner, 2026-12-31).
                if !draft.isFromRegister(register.products) {
                    note("Нов препарат — ДНЕВНИКЪТ изисква регистрационния му номер. "
                         + "Номерът се въвежда само веднъж и се пази към препарата.")
                }
                FieldRow("Рег. № по ЗЗР", spoken: "Регистрационен номер по ЗЗР") {
                    TextField("Номер", text: $draft.registrationText, prompt: .fieldPrompt("Номер"))
                        .autocorrectionDisabled()
                        .multilineTextAlignment(.trailing)
                }
            case .new where draft.kind == .seed:
                note("Нов сорт — ще бъде добавен в каталога на стопанството.")
            case .new:
                note("Нов тор — ще бъде добавен в каталога на стопанството.")
            case .empty, .wrongKind, .sample:
                EmptyView()
            }

            // `.value == nil` is true for a failure as well as a load in
            // progress, so this is matched on the state.
            if case .failed(let message) = reference.items {
                VStack(alignment: .leading, spacing: 6) {
                    note(message)
                    Button("Опитайте отново") { Task { await reference.load() } }
                        .font(.footnote)
                }
            }
        }
    }

    private func note(_ text: String) -> some View {
        Text(text)
            .font(.footnote)
            .foregroundStyle(Palette.secondaryText)
            .fixedSize(horizontal: false, vertical: true)
    }

    static let pestExample = "напр. Листни въшки"
    /// One stage in both spellings: «братене» (tillering) is BBCH 21–29.
    /// It read «BBCH 31 или братене» until the owner asked (2026-11-15), and
    /// 31 is the start of «вретенене», a different stage.
    static let phenophaseExample = "напр. BBCH 25 или братене"
    /// In sight: nothing else on the form says a field may stay empty.
    static let phenophaseOptional = "Фенофазата е по избор."
    static let bothOptional = "Фенофазата и началният час са по избор. Часът е нужен, когато етикетът ограничава времето за пръскане."
    /// Where it goes, as the farmer will see it on the printed sheet
    /// (agri-saas #2089): not in the chemical table, which has no such
    /// column, but in the scouting table's «Фенофаза/BBCH», on a row marked
    /// as derived from the treatment rather than a separate inspection.
    static let phenophaseNote = "В ДНЕВНИКА се отпечатва в таблицата за обследване, "
        + "на ред, отбелязан като изведен от мероприятието."
    static let harvestNote =
        "Най-ранната дата за прибиране е датата на третирането плюс карантинния срок."
    /// One total for the harvest, never split by parcel (owner, 2026-10-25).
    static let harvestKgNote = "Общото прибрано количество от всички избрани парцели."
    private static let areaNote =
        "На следващата стъпка изберете културата и парцелите. Площта се изчислява от тях."
}
