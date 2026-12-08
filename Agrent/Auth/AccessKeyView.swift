import SwiftUI

/// The key screen a new account meets before anything else (agri-saas #3463,
/// owner 2026-12-08) — see `AccessKeyAPI`.
///
/// The whole app until a key is spent, with «Изход» as the other way out,
/// through `SignOutConfirmation` as every Изход is. The terms screen's shape.
struct AccessKeyView: View {
    @Environment(AuthClient.self) private var auth
    @State private var store = AccessKeyStore()
    @State private var confirmingSignOut = false
    @FocusState private var fieldFocused: Bool

    var body: some View {
        @Bindable var store = store
        NavigationStack {
            List {
                Section { Text(AccessKeyText.lead) }.pageRow()

                Section {
                    TextField(AccessKeyText.field, text: $store.key, prompt: .fieldPrompt(AccessKeyText.prompt))
                        .font(.body.monospaced())
                        .textInputAutocapitalization(.characters)
                        .autocorrectionDisabled()
                        .submitLabel(.go)
                        .focused($fieldFocused)
                        .onSubmit { send() }
                    Button(action: send) {
                        if store.sending {
                            ProgressView()
                                .frame(maxWidth: .infinity)
                                // A spinner alone would leave the button
                                // nameless to VoiceOver.
                                .accessibilityLabel(AccessKeyText.sending)
                        } else {
                            Label(AccessKeyText.send, systemImage: "key")
                        }
                    }
                    .disabled(!store.canSend)
                    .accessibilityInputLabels(A11y.spokenNames(AccessKeyText.send, "Continue"))
                } footer: {
                    SectionFooter {
                        if let failure = store.failure { Text(failure) }
                    }
                }
                .pageRow()

                Section {
                    Button(role: .destructive) {
                        confirmingSignOut = true
                    } label: {
                        Label("Изход", systemImage: "rectangle.portrait.and.arrow.right")
                    }
                    .accessibilityInputLabels(A11y.Spoken.signOut)
                    .signOutConfirmation(isPresented: $confirmingSignOut)
                }
                .pageRow()
            }
            .pageBackground()
            .inlineTitle(AccessKeyText.title)
            .onAppear { fieldFocused = true }
            // Said, not only shown: the line appears under a button the
            // VoiceOver focus has already left.
            .onChange(of: store.failure) { _, failure in
                if let failure { AccessibilityNotification.Announcement(failure).post() }
            }
        }
    }

    private func send() {
        fieldFocused = false
        Task { if await store.redeem() { await auth.accessGranted() } }
    }
}
