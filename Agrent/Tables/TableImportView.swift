import SwiftUI

/// «От таблица» on the phone (#934): what was understood of the file, what is
/// wrong beside each row, and the rows that are on, saved.
struct TableImportView: View {
    let file: DocumentUpload
    let onSaved: () -> Void

    @State private var form: TableImport
    @State private var showsColumns = false
    @Environment(\.dismiss) private var dismiss

    init(file: DocumentUpload, onSaved: @escaping () -> Void = {}) {
        self.file = file
        self.onSaved = onSaved
        _form = State(initialValue: TableImport(file))
    }

    var body: some View {
        NavigationStack {
            Group {
                if let table = form.table {
                    list(table)
                } else if let failure = form.failure {
                    ErrorState(message: failure) { await form.read() }
                } else {
                    ProgressView(TableText.reading).frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .pageBackground()
            .inlineTitle(TableText.title)
            .toolbar { bar }
        }
        .interactiveDismissDisabled(form.busy == .saving)
        // A link or a notification closes it to show where it leads (#714).
        .closesForRoutes()
        .task { if form.table == nil { await form.read() } }
    }

    @ToolbarContentBuilder
    private var bar: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) {
            Button(form.savedCount > 0 ? "Готово" : "Отказ") { dismiss() }
                .disabled(form.busy == .saving)
                .accessibilityInputLabels(A11y.Spoken.cancel)
        }
        ToolbarItem(placement: .confirmationAction) {
            if form.busy != nil, form.table != nil {
                ProgressView().accessibilityLabel(form.busy == .saving ? "Записва се" : TableText.reading)
            } else {
                Button(TableText.save(form.waiting.count)) { Task { if await form.save() { onSaved() } } }
                    .disabled(form.waiting.isEmpty)
                    .accessibilityInputLabels(A11y.Spoken.record)
            }
        }
    }

    private func list(_ table: TableRead) -> some View {
        List {
            if let failure = form.failure {
                FormListSection("Не е завършено") {
                    Text(failure).foregroundStyle(Palette.warning).fixedSize(horizontal: false, vertical: true)
                }
            }
            if form.savedCount > 0 {
                FormListSection("Записано") {
                    Label(TableText.saved(form.savedCount), systemImage: "checkmark.circle.fill")
                        .foregroundStyle(Palette.success)
                }
            }
            FormListSection("Таблица") { choices(table) }
            FormListSection("Редове") {
                StockFormNote("Готови за запис: \(form.waiting.count) от \(table.rows.count).")
                ForEach(table.rows) { row($0, of: table) }
            }
        }
        .formList()
        .pageBackground()
    }

    // MARK: - What the table is

    @ViewBuilder
    private func choices(_ table: TableRead) -> some View {
        Picker("Какво има в таблицата", selection: Binding(get: { table.kind }, set: { kind in
            Task { await form.choose(kind: kind) }
        })) {
            ForEach(TableRead.Kind.allCases) { Text($0.title).tag($0) }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .disabled(form.locked)
        if !table.missing.isEmpty {
            Text("Изберете колона за: \(table.missing.map(TableText.field).joined(separator: ", ")).")
                .foregroundStyle(Palette.warning)
                .fixedSize(horizontal: false, vertical: true)
        }
        if table.asks.contains("DAY_ORDER") {
            chooser(TableText.askDayOrder, chosen: table.dayOrder, options: [("DMY", "5 юни"), ("MDY", "6 май")]) { order in
                await form.choose { $0.dayOrder = order }
            }
        }
        if table.asks.contains("CATEGORY") {
            chooser(table.kind == .costs ? "Вид на разходите без категория" : "Вид на новите продукти",
                    chosen: form.choices.category, options: table.kind.categories.map { ($0, TableText.category($0)) }) { category in
                await form.choose { $0.category = category }
            }
        }
        DisclosureGroup("Колони", isExpanded: $showsColumns) {
            ForEach(table.kind.fields, id: \.self) { field in
                chooser(TableText.field(field), chosen: table.columns[field].map(String.init) ?? "",
                        options: [("", TableText.noColumn)] + table.headings.enumerated().map { index, heading in
                            ("\(index)", heading.isEmpty ? "Колона \(index + 1)" : heading)
                        }) { await form.choose(column: Int($0), for: field) }
            }
        }
        if table.leftOut.totalRows > 0 {
            StockFormNote("Пропуснати редове с общи суми: \(table.leftOut.totalRows).")
        }
        if table.leftOut.personalColumns + table.leftOut.personalCells > 0 { StockFormNote(TableText.personal) }
    }

    private func chooser(_ title: String, chosen: String?, options: [(key: String, name: String)],
                         choose: @escaping @MainActor (String) async -> Void) -> some View {
        Picker(title, selection: Binding(get: { chosen }, set: { key in
            guard let key, key != chosen else { return }
            Task { await choose(key) }
        })) {
            if chosen == nil { Text("Изберете").tag(String?.none) }
            ForEach(options, id: \.key) { Text($0.name).tag(String?.some($0.key)) }
        }
        .pickerStyle(.menu)
        .disabled(form.locked)
    }

    // MARK: - Its rows

    private func row(_ row: TableRead.Row, of table: TableRead) -> some View {
        let shown = table.kind.fields.compactMap { field in row.values[field].map { (field, TableText.value($0, of: field)) } }
        let title = shown.first.map(\.1) ?? "Ред \(row.line)"
        let rest = shown.dropFirst().map { "\(TableText.field($0.0)): \($0.1)" }.joined(separator: " · ")
        let result = form.result(of: row)
        let canSwitch = row.save != nil && result?.isDone != true
        let isOn = canSwitch && !form.off.contains(row.line)
        let label = HStack(alignment: .firstTextBaseline, spacing: 12) {
            Image(systemName: result?.isDone == true ? "checkmark.circle.fill"
                : isOn ? "checkmark.circle.fill" : canSwitch ? "circle" : "exclamationmark.circle")
                .foregroundStyle(result?.isDone == true ? AnyShapeStyle(Palette.success)
                    : isOn ? Palette.Gold.text : AnyShapeStyle(canSwitch ? Palette.secondaryText : Palette.warning))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.body.weight(.semibold))
                if !rest.isEmpty { Text(rest).font(.footnote).foregroundStyle(Palette.secondaryText) }
                state(row, result)
            }
            .fixedSize(horizontal: false, vertical: true)
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .contentShape(Rectangle())
        return Group {
            // Not a dimmed button: what is wrong with a row is there to be read.
            if canSwitch, form.busy == nil {
                Button { form.toggle(row) } label: { label }.buttonStyle(.plain)
            } else {
                label
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityValue(result?.isDone == true ? "Записан" : canSwitch ? (isOn ? "Ще се запише" : "Няма да се запише") : "С проблем")
        .accessibilityInputLabels(A11y.spokenNames(title, "Ред \(row.line)", "Row \(row.line)"))
    }

    @ViewBuilder
    private func state(_ row: TableRead.Row, _ result: SavedTableRow?) -> some View {
        if let result {
            Text(result.result == "refused" ? TableText.refused(result.code) : result.result == "already" ? "Вече е записан" : "Записан")
                .font(.footnote)
                .foregroundStyle(result.isDone ? Palette.success : Palette.error)
        } else if !row.problems.isEmpty {
            Text("Ред \(row.line): " + row.problems.map(TableText.problem).joined(separator: " "))
                .font(.footnote)
                .foregroundStyle(Palette.warning)
        } else if let hint = row.hint.flatMap(TableText.hint) {
            Text(hint).font(.footnote).foregroundStyle(Palette.secondaryText)
        }
    }
}
