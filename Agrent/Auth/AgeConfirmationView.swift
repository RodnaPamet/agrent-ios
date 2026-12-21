import SwiftUI

/// The age screen an account made before the 18+ rule meets while the server
/// asks it to declare (agri-saas OD33) — see `AgeConfirmationAPI`.
///
/// The whole app until the declaration is sent, with «Изход» as the other way
/// out, through `SignOutConfirmation` as every Изход is. The key screen's
/// shape.
struct AgeConfirmationView: View {
    @Environment(AuthClient.self) private var auth
    @State private var store = AgeConfirmationStore()
    @State private var confirmingSignOut = false

    var body: some View {
        @Bindable var store = store
        NavigationStack {
            List {
                Section { Text(AgeText.lead) }.pageRow()

                Section {
                    AgeDeclarationToggle(isOn: $store.declared)
                        .disabled(store.sending)
                    Button {
                        Task { if await store.confirm() { await auth.ageConfirmed() } }
                    } label: {
                        if store.sending {
                            ProgressView()
                                .frame(maxWidth: .infinity)
                                // A spinner alone would leave the button
                                // nameless to VoiceOver.
                                .accessibilityLabel(AgeText.sending)
                        } else {
                            Label(AgeText.send, systemImage: "checkmark.seal")
                        }
                    }
                    .disabled(!store.canSend)
                    .accessibilityInputLabels(A11y.spokenNames(AgeText.send, "Continue"))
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
            .inlineTitle(AgeText.title)
            // Said, not only shown: the line appears under a button the
            // VoiceOver focus has already left.
            .onChange(of: store.failure) { _, failure in
                if let failure { AccessibilityNotification.Announcement(failure).post() }
            }
        }
    }
}
