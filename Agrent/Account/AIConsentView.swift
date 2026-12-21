import SwiftUI

/// The question itself (#852): who the provider is, what is sent, what the
/// provider may not do with it, and the two answers. Sections only, so the
/// same words sit in a sheet of their own (`AIConsentSheet`) and in place of
/// an AI feature's own sheet (`AIConsentGate`).
///
/// «Съгласен съм» is the one write, and only the person's tap sends it.
/// «Не сега» sends nothing: the AI features stay off and the question comes
/// back the next time the person reaches for one.
struct AIConsentSections: View {
    /// After the server recorded the agreement.
    var agreed: () -> Void = {}
    let notNow: () -> Void

    @State private var consent = AIConsent.shared

    var body: some View {
        Section {
            Text(AIConsentText.intro(consent.provider))
        }
        Section {
            Text(AIConsentText.sentBody)
        } header: {
            SectionHeader(AIConsentText.sentTitle)
        }
        Section {
            Text(AIConsentText.training(consent.provider))
            Text(AIConsentText.askedOnce)
            Link(destination: PolicyPage.privacy.url) {
                Label(AIConsentText.privacyLink, systemImage: PolicyPage.privacy.icon)
            }
            .accessibilityInputLabels(PolicyPage.privacy.spokenNames)
        }
        Section {
            Button {
                Task { if await consent.agree() { agreed() } }
            } label: {
                if consent.saving {
                    ProgressView()
                        .frame(maxWidth: .infinity)
                        // A spinner alone would leave the button nameless.
                        .accessibilityLabel(AIConsentText.agree)
                } else {
                    Label(AIConsentText.agree, systemImage: "checkmark.circle")
                }
            }
            .disabled(consent.saving)
            .accessibilityInputLabels(A11y.Spoken.aiAgree)
            Button {
                consent.clearFailure()
                notNow()
            } label: {
                Label(AIConsentText.notNow, systemImage: "xmark.circle")
            }
            .disabled(consent.saving)
            .accessibilityInputLabels(A11y.Spoken.aiNotNow)
        } footer: {
            SectionFooter {
                if let failure = consent.failure {
                    Text(failure).foregroundStyle(Palette.error)
                }
            }
        }
        // Said, not only shown: the line appears under a button the
        // VoiceOver focus has already left.
        .onChange(of: consent.failure) { _, failure in
            if let failure { AccessibilityNotification.Announcement(failure).post() }
        }
    }
}

/// The question in a sheet of its own, for a feature that is a button rather
/// than a sheet: reading an invoice, the field briefing, Профил's switch.
struct AIConsentSheet: View {
    let agreed: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var consent = AIConsent.shared

    var body: some View {
        NavigationStack {
            PageForm {
                AIConsentSections(agreed: {
                    agreed()
                    dismiss()
                }, notNow: { dismiss() })
            }
            .inlineTitle(AIConsentText.title)
            .floatingClose { dismiss() }
        }
        .interactiveDismissDisabled(consent.saving)
        // A link or a notification closes it to show where it leads (#714).
        .closesForRoutes()
    }
}

/// An AI feature's own sheet that asks first: the question in its place while
/// the person has not agreed, and the feature the moment they do — the
/// assistant (with «Анализ на риска» and a past conversation, which are the
/// assistant's sheet) and «Подсказка по снимка». A refusal from the server
/// while the sheet is open turns it into the question the same way.
struct AIConsentGate<Content: View>: View {
    @ViewBuilder let content: Content

    @Environment(\.dismiss) private var dismiss
    @State private var consent = AIConsent.shared

    var body: some View {
        ZStack {
            if consent.needsConsent {
                NavigationStack {
                    PageForm {
                        AIConsentSections(notNow: { dismiss() })
                    }
                    .inlineTitle(AIConsentText.title)
                    .floatingClose { dismiss() }
                }
                .interactiveDismissDisabled(consent.saving)
            } else {
                content
            }
        }
        .task { await consent.refreshIfUnknown() }
    }
}

private struct AsksAIConsent: ViewModifier {
    @Binding var isPresented: Bool
    let then: () -> Void
    @State private var agreed = false

    func body(content: Content) -> some View {
        content.sheet(isPresented: $isPresented, onDismiss: {
            AIConsent.shared.clearFailure()
            // After the sheet has gone, so what follows — the scanner's
            // full-screen cover — is not a second presentation in flight.
            if agreed {
                agreed = false
                then()
            }
        }) {
            AIConsentSheet { agreed = true }
        }
    }
}

extension View {
    /// The question in a sheet; `then` once the person has agreed and the
    /// sheet has gone.
    func asksAIConsent(isPresented: Binding<Bool>, then: @escaping () -> Void = {}) -> some View {
        modifier(AsksAIConsent(isPresented: isPresented, then: then))
    }
}

/// «Функции с изкуствен интелект» in Профил: where the person stands, and the
/// way to change it — «Оттегляне на съгласието» is never refused, and turns
/// every AI feature off for them on the next request.
struct AIConsentSettings: View {
    @State private var consent = AIConsent.shared
    @State private var asking = false

    var body: some View {
        Group {
            if let state = consent.state {
                Section {
                    if state.required {
                        Text(AIConsentText.offDescription(state.provider))
                        Button {
                            asking = true
                        } label: {
                            Label(AIConsentText.enable, systemImage: "sparkles")
                        }
                        .accessibilityInputLabels(A11y.Spoken.aiEnable)
                    } else {
                        Text(AIConsentText.onDescription(date: state.consentedOn, provider: state.provider))
                        Button(role: .destructive) {
                            Task {
                                if await consent.withdraw() {
                                    AccessibilityNotification.Announcement(AIConsentText.withdrawn).post()
                                }
                            }
                        } label: {
                            if consent.saving {
                                ProgressView()
                                    .frame(maxWidth: .infinity)
                                    .accessibilityLabel(AIConsentText.withdraw)
                            } else {
                                Label(AIConsentText.withdraw, systemImage: "hand.raised")
                            }
                        }
                        .disabled(consent.saving)
                        .accessibilityInputLabels(A11y.Spoken.aiWithdraw)
                    }
                } header: {
                    SectionHeader(AIConsentText.settingsTitle)
                } footer: {
                    SectionFooter {
                        // The sheet says its own failure; this is the switch's.
                        if !asking, let failure = consent.failure {
                            Text(failure).foregroundStyle(Palette.error)
                        }
                    }
                }
                .asksAIConsent(isPresented: $asking)
            }
        }
        .task { await consent.refreshIfUnknown() }
    }
}
