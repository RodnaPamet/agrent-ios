import SwiftUI

/// A diary record named only by id: one the assistant was asked for (#909).
///
/// Read through the LIST's route, not the single-entry one: a treatment is
/// one entry per parcel, and only the list folds them into the one row
/// `JournalDetailView` draws. Any of its entries' ids finds that row.
struct JournalEntryLinkView: View {
    let entryID: String

    @State private var state: LoadState<LogEntry?> = .loading

    var body: some View {
        Group {
            switch state {
            case .loading:
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .accessibilityLabel("Зареждане на записа")
            case .failed(let message):
                ErrorState(message: message) { await load() }
            case .loaded(let entry?, _):
                JournalDetailView(entry: entry)
            case .loaded(nil, _):
                EmptyState("Записът не е намерен", icon: AppSurface.journal.icon,
                           message: "Може вече да е изтрит от Дневника.")
            }
        }
        .task { if case .loading = state { await load() } }
    }

    private func load() async {
        do {
            let data = try await APIClient.shared.data(for: JournalAPI.recordPath(entryID))
            state = .loaded(try await JournalAPI.decodeList(from: data).entries.first, .fresh)
        } catch {
            state = .failed(UserMessage.text(for: error))
        }
    }
}
