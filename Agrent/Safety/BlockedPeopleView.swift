import SwiftUI

/// «Блокирани потребители» under «Профил» (agrent-ios #755): everyone I
/// blocked, by the name they published, each with «Отблокирай».
struct BlockedPeopleView: View {
    @State private var store = BlockedPeopleStore()

    var body: some View {
        List {
            switch store.blocks {
            case .loading:
                ProgressView("Зареждане…").frame(maxWidth: .infinity).pageRow()
            case .failed(let message):
                ErrorState(message: message) { await store.load() }.pageRow()
            case .loaded(let rows, _):
                Section {
                    if rows.isEmpty {
                        Text(SafetyText.noneBlocked).foregroundStyle(Palette.secondaryText)
                    }
                    ForEach(rows) { row in
                        BlockedPersonRow(block: row, busy: store.unblocking == row.blockedUserId) {
                            Task { await store.unblock(row.blockedUserId) }
                        }
                        .disabled(store.unblocking != nil)
                    }
                } footer: {
                    SectionFooter {
                        if let failure = store.failure {
                            Text(failure)
                        } else {
                            FoldedNote(SafetyText.blockedFooter)
                        }
                    }
                }
                .pageRow()
            }
        }
        .pageBackground()
        .inlineTitle(SafetyText.blockedPeople)
        .refreshable { await PullToRefresh.bounded { await store.load() } }
        .task { await store.load() }
    }
}
