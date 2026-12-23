import SwiftUI

/// «Ключове за достъп» on the phone (owner, 2026-12-08; agri-saas #3463):
/// the platform farm's owner or admins make keys, share them, see who used
/// each and when, and revoke unused ones. The web page's twin.
struct AccessKeysAdminView: View {
    @State private var store = AccessKeysStore()
    @State private var making = false
    @State private var confirmingRevoke: AccessKeysAdminAPI.Key?

    var body: some View {
        List {
            Section {
                Text(AccessKeysText.intro)
                    .font(.footnote)
                    .foregroundStyle(Palette.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .pageRow()
            if let failure = store.failure {
                Section { Text(failure).foregroundStyle(Palette.error) }.pageRow()
            }
            switch store.keys {
            case .loading:
                ProgressView().frame(maxWidth: .infinity, minHeight: 80).pageRow()
            case .failed(let message):
                ErrorState(message: message) { await store.load() }.pageRow()
            case .loaded(let keys, _):
                AccessKeysList(keys: keys, revoking: $confirmingRevoke)
            }
        }
        .pageBackground()
        .inlineTitle(AccessKeysText.title)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { making = true } label: { Label(AccessKeysText.new, systemImage: "plus") }
                    .accessibilityInputLabels(A11y.spokenNames(AccessKeysText.new, "New keys"))
            }
        }
        .task { await store.load() }
        .refreshable {
            await APIClient.shared.tryRefreshAgain()
            await store.load()
        }
        .sheet(isPresented: $making) {
            AccessKeysMakeSheet(store: store)
        }
        .confirmationDialog(AccessKeysText.revokeQuestion, isPresented: Binding(
            get: { confirmingRevoke != nil }, set: { if !$0 { confirmingRevoke = nil } }
        ), titleVisibility: .visible, presenting: confirmingRevoke) { key in
            Button(AccessKeysText.revoke, role: .destructive) { Task { await store.revoke(key) } }
        } message: { _ in
            Text(AccessKeysText.revokeMessage)
        }
    }

}

/// The keys: a summary with «Сподели свободните», then the free ones (share,
/// revoke) and the rest.
private struct AccessKeysList: View {
    let keys: [AccessKeysAdminAPI.Key]
    @Binding var revoking: AccessKeysAdminAPI.Key?

    var body: some View {
        if keys.isEmpty {
            Section { Text(AccessKeysText.empty).foregroundStyle(Palette.secondaryText) }.pageRow()
        } else {
            let free = keys.filter { $0.status == .free }
            let rest = keys.filter { $0.status != .free }
            Section {
                Text(AccessKeysText.summary(free: free.count,
                                            used: rest.filter { $0.status == .used }.count,
                                            revoked: rest.filter { $0.status == .revoked }.count))
                    .font(.subheadline)
                    .foregroundStyle(Palette.secondaryText)
                if !free.isEmpty {
                    ShareLink(item: AccessKeysRules.freeList(keys)) {
                        Label(AccessKeysText.shareFree, systemImage: "square.and.arrow.up")
                    }
                    .accessibilityInputLabels(A11y.spokenNames(AccessKeysText.shareFree, "Share unused"))
                }
            }
            .pageRow()
            if !free.isEmpty {
                Section {
                    ForEach(free) { key in
                        AccessKeyRow(key: key)
                            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                Button(role: .destructive) { revoking = key } label: {
                                    Label(AccessKeysText.revoke, systemImage: "xmark.circle")
                                }
                                .accessibilityInputLabels(A11y.spokenNames(AccessKeysText.revoke, "Revoke"))
                            }
                            .swipeActions(edge: .leading) {
                                ShareLink(item: key.code) {
                                    Label(AccessKeysText.share, systemImage: "square.and.arrow.up")
                                }
                                .tint(Palette.accent)
                            }
                            .pageRow()
                    }
                } header: {
                    SectionHeader(AccessKeysText.freeTitle)
                }
            }
            if !rest.isEmpty {
                Section {
                    ForEach(rest) { key in AccessKeyRow(key: key).pageRow() }
                } header: {
                    SectionHeader(AccessKeysText.usedTitle)
                }
            }
        }
    }
}

/// One key: its code, what became of it, and the note.
private struct AccessKeyRow: View {
    let key: AccessKeysAdminAPI.Key

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(key.code)
                    .font(.body.monospaced())
                    .textSelection(.enabled)
                Spacer()
                Text(statusText)
                    .font(.footnote)
                    .foregroundStyle(key.status == .free ? Palette.Gold.text : AnyShapeStyle(Palette.secondaryText))
            }
            if let usedAt = key.usedAt {
                Text(AccessKeysText.usedBy(key.usedByEmail, on: usedAt))
                    .font(.footnote)
                    .foregroundStyle(Palette.secondaryText)
            }
            if let note = key.note {
                Text(note)
                    .font(.footnote)
                    .foregroundStyle(Palette.secondaryText)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var statusText: String {
        switch key.status {
        case .free: AccessKeysText.free
        case .used: AccessKeysText.used
        case .revoked: AccessKeysText.revoked
        }
    }
}

/// «Нови ключове»: how many, and who they are for.
private struct AccessKeysMakeSheet: View {
    let store: AccessKeysStore
    @Environment(\.dismiss) private var dismiss
    @State private var count = 10
    @State private var note = ""

    var body: some View {
        NavigationStack {
            PageForm {
                Stepper(value: $count, in: 1...AccessKeysAdminAPI.batchMax) {
                    HStack {
                        Text(AccessKeysText.count)
                        Spacer()
                        Text("\(count)").monospacedDigit()
                    }
                }
                TextField(AccessKeysText.note, text: $note, prompt: .fieldPrompt(AccessKeysText.note))
                if let failure = store.failure {
                    Text(failure).foregroundStyle(Palette.error)
                }
            }
            .inlineTitle(AccessKeysText.new)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(AccessKeysText.cancel) { dismiss() }
                        .accessibilityInputLabels(A11y.spokenNames(AccessKeysText.cancel, "Cancel"))
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(AccessKeysText.create, action: create)
                        .disabled(store.creating)
                    .accessibilityInputLabels(A11y.spokenNames(AccessKeysText.create, "Create"))
                }
            }
        }
        .presentationDetents([.medium])
    }

    private func create() {
        Task { if await store.create(count: count, note: note) { dismiss() } }
    }
}
