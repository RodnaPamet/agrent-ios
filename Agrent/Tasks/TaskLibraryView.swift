import SwiftUI

/// The task library (agrent-ios#824; owner, 2026-12-21): what the + on
/// «Задачи», and on a parcel's «Задачи», opens first. «Празна задача» sits
/// ABOVE everything (owner: «new task is not beneath the standard task list,
/// but above it»), then the farm's own templates («Запази като шаблон»),
/// then the 50 standard tasks, most used first. Choosing one opens
/// «Нова задача» filled; nothing is created here.
struct TaskLibraryView: View {
    let onChoose: (TaskSeed) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var store = TaskLibraryStore()
    @State private var query = ""
    /// The farm template whose «Изтрий» is being asked about.
    @State private var deleting: TaskLibraryAPI.OwnTemplate?
    @State private var askingDelete = false

    static let title = "Библиотека със задачи"
    static let blank = "Празна задача"
    static let blankHint = "Започнете от нищо."
    static let ownTitle = "Шаблони на стопанството"
    static let standardTitle = "Стандартни задачи"
    static let searchPrompt = "Търсете задача…"

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    blankRow
                    SearchField(text: $query, prompt: Self.searchPrompt) {}
                    content
                }
                .padding(20)
            }
            .pageBackground()
            .inlineTitle(Self.title)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Отказ") { dismiss() }
                        .accessibilityInputLabels(A11y.Spoken.cancel)
                }
            }
            .confirmationDialog(
                deleting.map { "Да се изтрие ли шаблонът «\($0.title)»?" } ?? "",
                isPresented: $askingDelete,
                titleVisibility: .visible,
                presenting: deleting
            ) { template in
                Button("Изтрий", role: .destructive) { Task { await store.delete(template) } }
                Button("Отказ", role: .cancel) {}
            }
            .task { await store.load() }
        }
    }

    /// First, and always there: it needs nothing from the server, so a
    /// library that failed to load still opens an empty form.
    private var blankRow: some View {
        Button { onChoose(.blank) } label: {
            VStack(alignment: .leading, spacing: 4) {
                Label(Self.blank, systemImage: "square.and.pencil")
                    .font(.headline)
                    .foregroundStyle(Palette.Gold.text)
                Text(Self.blankHint)
                    .font(.subheadline)
                    .foregroundStyle(Palette.secondaryText)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
            .background(Palette.Surface.card, in: RoundedRectangle(cornerRadius: 12))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityInputLabels(A11y.spokenNames(Self.blank, "Blank task"))
    }

    @ViewBuilder
    private var content: some View {
        switch store.state {
        case .loading:
            ProgressView("Зареждане…").frame(maxWidth: .infinity)
        case .failed(let message):
            ErrorState(message: message) { await store.load() }
        case .loaded(let library, _):
            let own = TaskLibraryFilter.own(library.own, query: query)
            let standard = TaskLibraryFilter.standard(library.standard, query: query)
            FormSections {
                if !own.isEmpty {
                    FormSection(Self.ownTitle) {
                        ForEach(Array(own.enumerated()), id: \.element.id) { index, template in
                            if index > 0 { FormRule() }
                            HStack(alignment: .top) {
                                row(template.title, template.description) { onChoose(TaskSeed(template)) }
                                Button {
                                    deleting = template
                                    askingDelete = true
                                } label: {
                                    Label("Изтрий шаблона «\(template.title)»", systemImage: "trash")
                                        .labelStyle(.iconOnly)
                                        .foregroundStyle(Palette.secondaryText)
                                        .frame(minWidth: 44, minHeight: 44)
                                }
                                .buttonStyle(.plain)
                                .accessibilityInputLabels(A11y.spokenNames("Изтрий шаблона", "Delete template"))
                            }
                        }
                    }
                }
                FormSection(Self.standardTitle) {
                    if standard.isEmpty {
                        Text("Няма задача с това име.")
                            .foregroundStyle(Palette.secondaryText)
                    }
                    ForEach(Array(standard.enumerated()), id: \.element.id) { index, task in
                        if index > 0 { FormRule() }
                        row(task.title.bg, task.description.bg) { onChoose(TaskSeed(task)) }
                    }
                }
            }
        }
    }

    private func row(_ title: String, _ details: String?, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.body.weight(.medium))
                if let details, !details.isEmpty {
                    Text(details)
                        .font(.subheadline)
                        .foregroundStyle(Palette.secondaryText)
                        .lineLimit(2)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 6)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityInputLabels(A11y.spokenNames(title))
    }
}

/// The search over both lists, by title, in Bulgarian's own case rules.
enum TaskLibraryFilter {
    static func standard(_ tasks: [TaskLibraryAPI.StandardTask], query: String) -> [TaskLibraryAPI.StandardTask] {
        let q = normalised(query)
        return q.isEmpty ? tasks : tasks.filter { normalised($0.title.bg).contains(q) }
    }

    static func own(_ templates: [TaskLibraryAPI.OwnTemplate], query: String) -> [TaskLibraryAPI.OwnTemplate] {
        let q = normalised(query)
        return q.isEmpty ? templates : templates.filter { normalised($0.title).contains(q) }
    }

    private static func normalised(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(with: BgDate.locale)
    }
}

/// The library, read when the sheet opens. Never cached: the farm's own
/// templates change under other people's hands.
@MainActor @Observable
final class TaskLibraryStore {
    private(set) var state: LoadState<TaskLibraryAPI.Library> = .loading

    func load() async {
        do {
            state = .loaded(try await TaskLibraryAPI.load(), .fresh)
        } catch {
            state = .failed(UserMessage.text(for: error))
        }
    }

    /// Gone from the list at once; back, with a reload, if the server says no.
    func delete(_ template: TaskLibraryAPI.OwnTemplate) async {
        guard let library = state.value else { return }
        state = .loaded(
            TaskLibraryAPI.Library(standard: library.standard, own: library.own.filter { $0.id != template.id }),
            .fresh
        )
        do {
            try await TaskLibraryAPI.delete(template.id)
        } catch {
            await load()
        }
    }
}

enum TaskLibraryWords {
    static let saveTemplate = "Запази като шаблон"
    static let saved = "Запазено в библиотеката със задачи."
}
