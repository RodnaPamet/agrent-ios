import SwiftUI

/// «Промени продукта» (#907): its name, when to warn that it is running out,
/// and how long a sprayed field waits.
struct ProductEditView: View {
    let product: ProductDetail
    let unitSymbol: String?
    let onSaved: () -> Void
    @State private var edit: ProductEdit

    init(product: ProductDetail, proposed: [AssistantProposal.FieldChange] = [], unitSymbol: String? = nil,
         onSaved: @escaping () -> Void) {
        self.product = product
        self.unitSymbol = unitSymbol
        self.onSaved = onSaved
        _edit = State(initialValue: ProductEdit(product, proposed: proposed, unitSymbol: unitSymbol))
    }

    static let title = "Промени продукта"

    private var problem: String? { edit.problem ?? (edit.patch.isEmpty ? "Няма промени за запазване." : nil) }

    private var minimumLabel: String {
        unitSymbol.map { "Минимална наличност, \(StockUnits.word($0))" } ?? "Минимална наличност"
    }

    var body: some View {
        RecordEditSheet(title: Self.title, lines: edit.proposed.all, problem: problem,
                        message: { StockWriteFailure($0, after: nil).message }, save: save) {
            Section {
                TextField("Име", text: $edit.name, prompt: .fieldPrompt("Име"), axis: .vertical)
                FieldRow(minimumLabel) {
                    TextField("Минимална наличност", text: $edit.minimumText, prompt: .fieldPrompt("0"))
                        .keyboardType(.decimalPad)
                        .multilineTextAlignment(.trailing)
                }
                if edit.asksQuarantine {
                    FieldRow("Карантинен срок, дни") {
                        TextField("Карантинен срок", text: $edit.quarantineText, prompt: .fieldPrompt("0"))
                            .keyboardType(.numberPad)
                            .multilineTextAlignment(.trailing)
                    }
                }
            } header: {
                SectionHeader("Продукт")
            }
        }
    }

    private func save() async throws {
        try await InventoryAPI.update(product: product.id, edit.patch)
        StockChanges.shared.changed()
        onSaved()
    }
}

/// The product read first, then its form with the assistant's changes in it.
struct PreparedProductEdit: View {
    let fields: AssistantProposal.ChangeFields
    let onSaved: () -> Void

    var body: some View {
        PreparedRecord(title: ProductEditView.title) {
            try await InventoryAPI.product(fields.recordID)
        } form: { product in
            ProductEditView(product: product, proposed: fields.changes, unitSymbol: fields.unitSymbol, onSaved: onSaved)
        }
    }
}

/// «Промени» on a product's own page (#921). Its unit is read with it: a
/// minimum of 500 means nothing without one.
struct ProductEditByHand: View {
    let recordID: String

    var body: some View {
        PreparedRecord(title: ProductEditView.title) {
            async let units = LocationsAPI.decodeUnits(from: APIClient.shared.data(for: InventoryAPI.unitsPath))
            let product = try await InventoryAPI.product(recordID)
            // Without the units the form still opens, and names none.
            let unit = (try? await units)?.first { $0.id == product.defaultUnitID }
            return Opened(product: product, unitSymbol: unit?.symbol)
        } form: { opened in
            ProductEditView(product: opened.product, unitSymbol: opened.unitSymbol, onSaved: {})
        }
    }

    private struct Opened: Sendable {
        let product: ProductDetail
        let unitSymbol: String?
    }
}

/// «Преброй» with the figure already said in it, over the lot as it is now.
struct PreparedStockCount: View {
    let fields: AssistantProposal.ChangeFields
    let onSaved: () -> Void

    private var counted: Decimal? { fields.changes.first { $0.field == "quantity" }?.to?.number }

    var body: some View {
        PreparedRecord(title: "Преброй") {
            try await InventoryAPI.lot(fields.recordID)
        } form: { lot in
            StockCountSheet(lot: lot, counted: counted, onSaved: onSaved)
        }
    }
}
