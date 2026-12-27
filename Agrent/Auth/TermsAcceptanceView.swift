import SwiftUI

/// The terms screen a brand-new account meets before anything else
/// (agrent-ios#193) — see `TermsAPI` for why it exists and why the version
/// shown is the version sent.
///
/// Before it, nothing of a farm or a person can be read: the server's terms
/// gate answers 403 to all of it. So this is the whole app until it is done,
/// with «Изход» as the other way out — through `SignOutConfirmation`, the one
/// question any Изход asks.
struct TermsAcceptanceView: View {
    @Environment(AuthClient.self) private var auth
    @State private var store = TermsStore()
    @State private var confirmingSignOut = false

    var body: some View {
        @Bindable var store = store
        NavigationStack {
            List {
                // Which of the two it is comes with the terms, so neither is
                // said before them.
                if store.state != .loading {
                    Section {
                        if store.isChange {
                            Text(TermsText.changedTitle)
                                .font(.headline)
                                .accessibilityAddTraits(.isHeader)
                            Text(TermsText.changedWhy)
                        } else {
                            Text(TermsText.lead)
                        }
                    }
                    .pageRow()
                }

                RelayAccountNotice()

                switch store.state {
                case .loading:
                    Section {
                        ProgressView()
                            .frame(maxWidth: .infinity)
                            .accessibilityLabel("Зареждане на условията")
                    }
                    .pageRow()
                case .failed(let message):
                    Section {
                        Button("Опитай пак") { Task { await store.load() } }
                    } footer: {
                        SectionFooter(message)
                    }
                    .pageRow()
                case .ready(let terms):
                    Section {
                        if let page = terms.page {
                            Link(destination: page) {
                                Label(TermsText.read, systemImage: "doc.text")
                            }
                        }
                        // Declared, not checked: no date of birth is asked
                        // (agri-saas OD33). The acceptance waits for it.
                        AgeDeclarationToggle(isOn: $store.ageDeclared)
                            .disabled(store.accepting)
                        Button {
                            Task { if await store.accept() { await auth.termsAccepted() } }
                        } label: {
                            if store.accepting {
                                ProgressView()
                                    .frame(maxWidth: .infinity)
                                    // A spinner alone would leave the button
                                    // nameless to VoiceOver.
                                    .accessibilityLabel(TermsText.accepting)
                            } else {
                                Label(TermsText.accept, systemImage: "checkmark.seal")
                            }
                        }
                        .disabled(store.accepting || !store.ageDeclared)
                        .accessibilityInputLabels(A11y.spokenNames(TermsText.accept, "Accept"))
                    } footer: {
                        SectionFooter {
                            if let failure = store.acceptFailure { Text(failure) }
                        }
                    }
                    .pageRow()
                }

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
            .inlineTitle(TermsText.title)
            .task { await store.load() }
            // Said, not only shown: the line appears under a button that a
            // VoiceOver user's focus has already left.
            .onChange(of: store.acceptFailure) { _, failure in
                if let failure { AccessibilityNotification.Announcement(failure).post() }
            }
        }
    }
}
