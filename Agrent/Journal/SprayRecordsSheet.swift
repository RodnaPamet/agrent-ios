import SwiftUI

/// The year's sprayings as a file for Excel (agri-saas #4141): which year, how
/// many, what is missing from which, and the file through the share sheet. What
/// is missing is said and never stops it.
struct SprayRecordsSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var year = SprayRecordsAPI.years().first
    @State private var summary: SprayRecordsAPI.Summary?
    @State private var failure: String?
    @State private var downloading = false
    @State private var shared: ExportsSheet.SharedFile?

    private let years = SprayRecordsAPI.years().offered

    var body: some View {
        NavigationStack {
            PageForm {
                Section {
                    MenuPicker("Година", selection: $year, value: String(year)) {
                        ForEach(years, id: \.self) { Text(String($0)).tag($0) }
                    }
                } footer: {
                    FoldedNote(SprayRecordsWords.explains, SprayRecordsWords.startTime)
                }

                if let summary {
                    Section {
                        Text(SprayRecordsWords.count(summary.records))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if !summary.incomplete.isEmpty {
                        Section(titled: SprayRecordsWords.incompleteTitle) {
                            ForEach(Array(summary.incomplete.enumerated()), id: \.offset) { _, record in
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(SprayRecordsWords.which(record))
                                    Text(SprayRecordsWords.missing(record))
                                        .font(.footnote)
                                        .foregroundStyle(Palette.warning)
                                }
                                .fixedSize(horizontal: false, vertical: true)
                                .accessibilityElement(children: .combine)
                            }
                        }
                    }
                } else if failure == nil {
                    Section {
                        HStack(spacing: 8) {
                            ProgressView()
                            Text(SprayRecordsWords.counting).foregroundStyle(Palette.secondaryText)
                        }
                    }
                }
                if let failure {
                    Section {
                        Text(failure)
                            .foregroundStyle(Palette.error)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .inlineTitle(SprayRecordsWords.title)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Отказ") { dismiss() }
                        .accessibilityInputLabels(A11y.Spoken.cancel)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        Task { await download() }
                    } label: {
                        if downloading { ProgressView() } else { Text("Изтегли") }
                    }
                    .disabled(downloading || (summary?.records ?? 0) == 0)
                    .accessibilityLabel("Изтегли")
                    .accessibilityInputLabels(A11y.Spoken.download)
                }
            }
            .task(id: year) { await load() }
            .sheet(item: $shared) { ShareSheet(items: [$0.url]) }
        }
        .closesForRoutes()
    }

    private func load() async {
        summary = nil
        failure = nil
        do {
            summary = try await SprayRecordsAPI.summary(year)
        } catch {
            // Another year was chosen: its own read answers.
            guard !Task.isCancelled else { return }
            failure = UserMessage.text(for: error)
        }
    }

    private func download() async {
        guard !downloading else { return }
        downloading = true
        failure = nil
        defer { downloading = false }
        do {
            shared = ExportsSheet.SharedFile(url: try await SprayRecordsAPI.download(year))
        } catch SprayRecordsAPI.Failure.notAFile {
            failure = SprayRecordsWords.notAFile
        } catch {
            failure = UserMessage.text(for: error)
        }
    }
}

enum SprayRecordsWords {
    static let title = "Дневник (Excel)"
    static let explains = "Пръсканията за годината в електронен вид, както ги иска Регламент (ЕС) 2023/564: по един ред за всеки препарат и парцел."
    static let startTime = "Началният час е попълнен само при пръсканията, записани с него. Допълнете го във файла, когато етикетът ограничава времето за пръскане."
    static let counting = "Брои се…"
    static let incompleteTitle = "Липсва нещо"
    static let notAFile = "Сървърът не върна файла. Опитайте отново."

    static func count(_ records: Int) -> String {
        records == 0 ? "Няма записани пръскания за тази година." : Plural.bg(records, "запис", "записа")
    }

    static func which(_ record: SprayRecordsAPI.Incomplete) -> String {
        let day = BgDate.parseISODay(record.day).map(BgDate.full) ?? record.day
        return [day, record.productName, record.field].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", ")
    }

    static func missing(_ record: SprayRecordsAPI.Incomplete) -> String {
        let named = record.missing.compactMap { names[$0] }
        return named.isEmpty ? "Проверете записа." : "Липсва: " + named.joined(separator: ", ")
    }

    static let names = [
        "registrationNo": "разрешение №", "dose": "доза", "dosePerHa": "доза на хектар", "area": "площ",
        "place": "кадастрален № или очертание", "crop": "култура", "cropCode": "код на културата",
    ]
}
