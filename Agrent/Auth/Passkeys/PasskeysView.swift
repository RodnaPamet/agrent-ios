import SwiftUI

/// «Passkey» under «Профил» (agri-saas #3478): the passkeys this person signs
/// in with, «Добави passkey», and «Премахни» for each.
struct PasskeysView: View {
    @State private var store = PasskeysStore()
    @State private var removing: PasskeyAPI.Passkey?
    @State private var confirmingRemoval = false
    /// Held only while it is typed: emptied on «Продължи», on «Отказ» and on
    /// leaving the page.
    @State private var password = ""
    @FocusState private var passwordFocused: Bool

    /// Adding, or any change, waits for a new sign-in.
    private var signsInAgain: Bool { store.mustSignIn || store.addProof == .signInAgain }

    var body: some View {
        List {
            switch store.passkeys {
            case .loading:
                ProgressView("Зареждане…").frame(maxWidth: .infinity).pageRow()
            case .failed(let message):
                ErrorState(message: message) { await store.load() }.pageRow()
            case .loaded(let rows, _):
                // First, with the «Изход» it speaks of: it can answer a press
                // on any row, and a line under the list was easy to miss.
                if signsInAgain { SignInAgainSection(hasWayBack: rows.isEmpty ? nil : true) }
                Section {
                    if rows.isEmpty {
                        Text(PasskeyText.none).foregroundStyle(Palette.secondaryText)
                    }
                    ForEach(rows) { row in
                        PasskeyRow(passkey: row) { askToRemove(row) }
                            .disabled(store.busy || store.mustSignIn)
                    }
                } footer: {
                    SectionFooter {
                        // A refusal is read, never folded.
                        if !store.askingForPassword, let failure = store.failure {
                            Text(failure)
                        } else {
                            FoldedNote(PasskeyText.intro)
                        }
                    }
                }
                .pageRow()
                if store.askingForPassword {
                    passwordStep.pageRow()
                } else if !signsInAgain {
                    Section {
                        Button(action: startAdding) {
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
        }
        .onDisappear { password = "" }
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

    /// The account's password again, in the page rather than a sheet: iOS's
    /// own passkey sheet comes up over it next.
    private var passwordStep: some View {
        Section {
            SecureField(PasskeyText.password, text: $password, prompt: .fieldPrompt(PasskeyText.password))
                .textContentType(.password)
                .submitLabel(.continue)
                .focused($passwordFocused)
                .onSubmit { sendPassword() }
                .disabled(store.busy)
                .accessibilityInputLabels(A11y.spokenNames(PasskeyText.password, "Парола", "Password"))
                .onAppear { passwordFocused = true }
            Button(action: sendPassword) {
                HStack {
                    Text(PasskeyText.proceed)
                    if store.busy { Spacer(); ProgressView() }
                }
            }
            .disabled(password.isEmpty || store.busy)
            .accessibilityInputLabels(A11y.Spoken.proceed)
            Button(PasskeyText.cancel) {
                password = ""
                store.stopAskingForPassword()
            }
            .disabled(store.busy)
            .accessibilityInputLabels(A11y.Spoken.cancel)
        } footer: {
            SectionFooter(store.failure ?? PasskeyText.passwordHint)
        }
    }

    private func askToRemove(_ passkey: PasskeyAPI.Passkey) {
        removing = passkey
        confirmingRemoval = true
    }

    private func startAdding() {
        Task { await store.startAdding() }
    }

    private func sendPassword() {
        guard !password.isEmpty, !store.busy else { return }
        let typed = password
        password = ""
        Task { await store.add(password: typed) }
    }
}
