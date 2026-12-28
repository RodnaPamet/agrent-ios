import SwiftUI

/// What the farm expects a crop to yield this harvest year (agri-saas #4085;
/// owner, 2026-12-28): one number for all its land with the crop. The
/// calculator works the harvest out of it; a planting with its own keeps it.
enum ExpectedYieldAPI {
    static var path: String { "\(FarmPath.root)/grain/expected-yields" }

    struct Change: Encodable, Equatable {
        let commodity: String
        /// nil clears it, so it is written as `null` and never left out.
        let kgPerDca: Double?

        enum CodingKeys: String, CodingKey { case commodity, kgPerDca }

        func encode(to encoder: any Encoder) throws {
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode(commodity, forKey: .commodity)
            try container.encode(kgPerDca, forKey: .kgPerDca)
        }
    }

    struct Saved: Decodable, Equatable { let kgPerDca: Double? }

    static func save(_ change: Change) async throws {
        _ = try await APIClient.shared.put(path, body: change, as: Saved.self)
    }
}

enum ExpectedYield {
    static let title = "Очакван добив"
    static let enter = "Въведете"
    /// The server's own ceiling, кг/дка.
    static let most = 20_000.0

    /// What was typed: nil for an empty field, which clears the number.
    static func typed(_ text: String) -> Result<Double?, Problem> {
        let text = text.replacingOccurrences(of: ",", with: ".").filter { !$0.isWhitespace }
        guard !text.isEmpty else { return .success(nil) }
        guard let value = Double(text), value > 0, value <= most else { return .failure(Problem()) }
        return .success(value)
    }

    struct Problem: Error, Equatable {
        var text: String { "Въведете число до 20 000 кг/дка." }
    }

    static func value(_ kgPerDca: Double) -> String { "\(Num.text(kgPerDca)) кг/дка" }
}

struct ExpectedYieldSheet: View {
    let row: CalculatorRow
    let harvestYear: Int
    /// The country's average, to compare with.
    let national: (label: String, value: String)?
    let save: (Double?) async throws -> Void

    @State private var text: String
    @State private var saving = false
    @State private var failure: String?
    @FocusState private var focused: Bool
    @Environment(\.dismiss) private var dismiss

    init(row: CalculatorRow, harvestYear: Int, national: (label: String, value: String)?,
         save: @escaping (Double?) async throws -> Void) {
        self.row = row
        self.harvestYear = harvestYear
        self.national = national
        self.save = save
        _text = State(initialValue: row.farmYieldKgPerDca.map(Num.text) ?? "")
    }

    private var problem: String? {
        if case .failure(let problem) = ExpectedYield.typed(text) { return problem.text }
        return nil
    }

    var body: some View {
        NavigationStack {
            PageForm {
                Section {
                    FieldRow("кг/дка", spoken: "Очакван добив в килограми от декар") {
                        TextField("0", text: $text, prompt: .fieldPrompt("0"))
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                            .focused($focused)
                            .accessibilityIdentifier("expectedYield.field")
                    }
                    if let national {
                        ValueRow(national.label) { Text(national.value) }
                    }
                } header: {
                    InfoHeader(CommodityName.canonical(row.commodity) ?? row.commodity,
                               explains: "За реколтата през \(String(harvestYear)) г., за цялата земя с тази култура. "
                                   + "Насаждение със своя прогноза в „Планиране“ запазва нея. Празно поле изтрива числото.")
                }
                if let message = failure ?? problem {
                    Section { Text(message).foregroundStyle(Palette.error) }
                }
            }
            .inlineTitle(ExpectedYield.title)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Отказ") { dismiss() }
                        .disabled(saving)
                        .accessibilityInputLabels(A11y.Spoken.cancel)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Запази") { Task { await commit() } }
                        .disabled(problem != nil || saving)
                        .accessibilityInputLabels(A11y.Spoken.save)
                }
            }
            .interactiveDismissDisabled(saving)
            .onAppear { focused = true }
        }
    }

    private func commit() async {
        guard !saving, case .success(let value) = ExpectedYield.typed(text) else { return }
        guard value != row.farmYieldKgPerDca else { return dismiss() }
        saving = true
        failure = nil
        defer { saving = false }
        do {
            try await save(value)
            dismiss()
        } catch {
            failure = UserMessage.text(for: error)
        }
    }
}
