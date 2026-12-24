import SwiftUI

/// The key screen a new account meets before anything else (agri-saas #3463,
/// owner 2026-12-08) — see `AccessKeyAPI`.
///
/// The whole app until a key is spent, with «Изход» as the other way out,
/// through `SignOutConfirmation` as every Изход is. The terms screen's shape.
///
/// It also asks, as it appears and on every return to the app, whether the
/// account is still held (#898): once registration opens to everybody nobody
/// needs a key, and this screen would otherwise go on asking for one.
struct AccessKeyView: View {
    @Environment(AuthClient.self) private var auth
    @Environment(\.scenePhase) private var scenePhase
    @State private var store = AccessKeyStore()
    @State private var foreground = ForegroundReturn()
    @State private var confirmingSignOut = false
    @FocusState private var fieldFocused: Bool

    var body: some View {
        @Bindable var store = store
        NavigationStack {
            List {
                Section { Text(AccessKeyText.lead) }.pageRow()

                RelayAccountNotice()

                // Only when nobody answered: offline, the lead above may be
                // out of date, and the person can ask again once there is
                // signal without leaving the app.
                if let failure = auth.accessRecheck.failure {
                    Section {
                        Text(failure).foregroundStyle(Palette.secondaryText)
                        Button { recheck(byHand: true) } label: {
                            if auth.accessRecheck.checking {
                                ProgressView()
                                    .frame(maxWidth: .infinity)
                                    .accessibilityLabel(AccessKeyText.checking)
                            } else {
                                Label(AccessKeyText.checkAgain, systemImage: "arrow.clockwise")
                            }
                        }
                        .disabled(auth.accessRecheck.checking)
                        .accessibilityInputLabels(A11y.spokenNames(AccessKeyText.checkAgain, "Check again"))
                    }
                    .pageRow()
                }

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
            .onAppear {
                fieldFocused = true
                // Swapped in while the app was in the background: this view
                // never saw that phase, and the first return would not count.
                if scenePhase == .background { _ = foreground.isReturn(to: .background) }
                recheck()
            }
            .onChange(of: scenePhase) { _, phase in
                if foreground.isReturn(to: phase) { recheck() }
            }
            // Said, not only shown: the line appears under a button the
            // VoiceOver focus has already left.
            .onChange(of: store.failure) { _, failure in
                if let failure { AccessibilityNotification.Announcement(failure).post() }
            }
        }
    }

    /// Not while a key is on its way: its answer decides, and `sending`
    /// stays true once it lands.
    private func recheck(byHand: Bool = false) {
        guard !store.sending else { return }
        let before = auth.accessRecheck.failure
        Task {
            await auth.recheckAccess(byHand: byHand)
            // Said again after a press even when nothing changed, or the
            // press would seem to do nothing.
            if let failure = auth.accessRecheck.failure, byHand || failure != before {
                AccessibilityNotification.Announcement(failure).post()
            }
        }
    }

    private func send() {
        fieldFocused = false
        Task { if await store.redeem() { await auth.accessGranted() } }
    }
}
