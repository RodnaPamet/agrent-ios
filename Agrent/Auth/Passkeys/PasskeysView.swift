import SwiftUI

/// «Passkey» under «Профил» (agri-saas #3478): the passkeys this person signs
/// in with, «Добави passkey», and «Премахни» for each.
struct PasskeysView: View {
    @State private var store = PasskeysStore()
    @State private var removing: PasskeyAPI.Passkey?
    @State private var confirmingRemoval = false

    var body: some View {
        List {
            switch store.passkeys {
            case .loading:
                ProgressView("Зареждане…").frame(maxWidth: .infinity).pageRow()
            case .failed(let message):
                ErrorState(message: message) { await store.load() }.pageRow()
            case .loaded(let rows, _):
                Section {
                    if rows.isEmpty {
                        Text(PasskeyText.none).foregroundStyle(Palette.secondaryText)
                    }
                    ForEach(rows) { row in
                        PasskeyRow(passkey: row) { askToRemove(row) }
                            .disabled(store.busy)
                    }
                } footer: {
                    SectionFooter(store.failure ?? PasskeyText.intro)
                }
                .pageRow()
                Section {
                    Button(action: add) {
                        HStack {
                            Label(PasskeyText.add, systemImage: "person.badge.key")
                            if store.busy { Spacer(); ProgressView() }
                        }
                    }
                    .disabled(store.busy)
                    .accessibilityInputLabels(A11y.spokenNames(PasskeyText.add, "Add passkey"))
                }
                .pageRow()
            }
        }
        .pageBackground()
        .inlineTitle(PasskeyText.title)
        .refreshable { await PullToRefresh.bounded { await store.load() } }
        .task { await store.load() }
        .alert(PasskeyText.removeTitle, isPresented: $confirmingRemoval, presenting: removing) { passkey in
            Button(PasskeyText.remove, role: .destructive) { Task { await store.remove(passkey.id) } }
            Button("Отказ", role: .cancel) {}
        } message: { _ in
            Text(PasskeyText.removeMessage)
        }
    }

    private func askToRemove(_ passkey: PasskeyAPI.Passkey) {
        removing = passkey
        confirmingRemoval = true
    }

    private func add() {
        Task { await store.add() }
    }
}
