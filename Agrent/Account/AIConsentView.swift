import SwiftUI

/// The question itself (#852): who the provider is, what is sent, what the
/// provider may not do with it, and the two switches (owner, 2026-12-22).
/// Sections only, so the same words sit in a sheet of their own
/// (`AIConsentSheet`) and in place of an AI feature's own sheet
/// (`AIConsentGate`).
///
/// BOTH SWITCHES START OFF, never set for the person: an answer is what they
/// turn on. The second can be turned on only while the first is, and turning
/// the first off turns the second off with it.
///
/// «Запазване» is the one write, only on the person's tap, and only with the
/// first switch on. «Не сега» sends nothing: the AI features stay off and the
/// question comes back the next time the person reaches for one.
struct AIConsentSections: View {
    /// After the server recorded the agreement.
    var agreed: () -> Void = {}
    let notNow: () -> Void

    @State private var consent = AIConsent.shared
    @State private var aiOn = false
    @State private var farmDataOn = false

    var body: some View {
        Section {
            Text(AIConsentText.intro(consent.provider))
        }
        // In the web's order: each switch above what it lets go.
        Section {
            Toggle(AIConsentText.aiSwitch, isOn: $aiOn)
                .accessibilityInputLabels(A11y.Spoken.aiSwitch)
                .onChange(of: aiOn) { _, on in if !on { farmDataOn = false } }
            VStack(alignment: .leading, spacing: 6) {
                Text(AIConsentText.aiLead)
                ForEach(AIConsentText.sent, id: \.self) { line in
                    Label { Text(line) } icon: { Image(systemName: "circle.fill").font(.system(size: 5)) }
                        .labelStyle(.titleAndIcon)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .disabled(consent.saving)
        Section {
            Toggle(AIConsentText.farmDataSwitch, isOn: $farmDataOn)
                .disabled(!aiOn)
                .accessibilityInputLabels(A11y.Spoken.aiFarmData)
                .accessibilityHint(aiOn ? "" : AIConsentText.farmDataNeedsAI)
            Text(AIConsentText.farmDataBody(consent.provider))
                .fixedSize(horizontal: false, vertical: true)
        } footer: {
            SectionFooter {
                if !aiOn { Text(AIConsentText.farmDataNeedsAI) }
            }
        }
        .disabled(consent.saving)
        Section {
            Text(AIConsentText.training(consent.provider))
            Text(AIConsentText.change)
            Link(destination: PolicyPage.privacy.url) {
                Label(AIConsentText.privacyLink, systemImage: PolicyPage.privacy.icon)
            }
            .accessibilityInputLabels(PolicyPage.privacy.spokenNames)
        }
        Section {
            Button {
                Task { if await consent.agree(farmData: farmDataOn) { agreed() } }
            } label: {
                if consent.saving {
                    ProgressView()
                        .frame(maxWidth: .infinity)
                        // A spinner alone would leave the button nameless.
                        .accessibilityLabel(AIConsentText.save)
                } else {
                    Label(AIConsentText.save, systemImage: "checkmark.circle")
                }
            }
            .disabled(consent.saving || !aiOn)
            .accessibilityInputLabels(A11y.Spoken.aiSave)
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
    /// The feature's own settings, where it has any: what a farm allows its
    /// people is its administrator's to change, whatever they agreed to
    /// themselves.
    var settings: Binding<Bool>? = nil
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
                    .toolbar {
                        if let settings {
                            ToolbarItem(placement: .primaryAction) { AssistantSettingsButton(open: settings) }
                        }
                    }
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

/// Where the app itself would write farm facts into a question — «Анализ на
/// риска» — and the second answer is not yes: the question waits, and this
/// asks for that answer instead. Switch 1 alone covers what the person sends
/// themselves; facts the app gathers from the farm are what switch 2 is for,
/// so they never leave on switch 1 alone.
///
/// The switch itself, here, rather than a way to Профил: the setting is the
/// same one (`agreeFarmData`), and the sheet would have to close to reach it.
/// What it allows is shown in full above the button, as the web does — never
/// a switch turned on from a sentence about one field. Where it lives is
/// said, so it can be found to turn off.
struct AssistantFarmDataAsk: View {
    /// The answer could not be read — the check before sending, or the
    /// first read of all: the button tries the read again instead, under
    /// the web's «Настройката не можа да се зареди…». Said here, from this
    /// view's own state, never through the shared `failure`, which Профил
    /// would show later as an error of its own.
    var checkAgain: (() -> Void)? = nil

    @State private var consent = AIConsent.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(AIConsentText.farmDataAsk)
                .fixedSize(horizontal: false, vertical: true)
            if let checkAgain {
                Text(AIConsentText.loadFailed)
                    .font(.footnote)
                    .foregroundStyle(Palette.error)
                    .fixedSize(horizontal: false, vertical: true)
                Button(action: checkAgain) {
                    Label(AIConsentText.retry, systemImage: "arrow.clockwise")
                }
                .buttonStyle(.bordered)
                .accessibilityInputLabels(A11y.Spoken.aiRetry)
            } else {
                FarmDataSwitchText()
                Button {
                    Task { await consent.agreeFarmData() }
                } label: {
                    if consent.saving {
                        ProgressView().accessibilityLabel(AIConsentText.farmDataSwitch)
                    } else {
                        Label(AIConsentText.farmDataEnable, systemImage: "sparkles")
                    }
                }
                .buttonStyle(.bordered)
                .disabled(consent.saving)
                .accessibilityInputLabels(A11y.Spoken.aiFarmDataEnable)
            }
            Text(AIConsentText.farmDataWhere)
                .font(.footnote)
                .foregroundStyle(Palette.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
            if let failure = consent.failure {
                Text(failure)
                    .font(.footnote)
                    .foregroundStyle(Palette.error)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        // `initial`: the failure may be there before this view is, and would
        // otherwise never be said.
        .onChange(of: consent.failure, initial: true) { _, failure in
            if let failure { AccessibilityNotification.Announcement(failure).post() }
        }
        .onChange(of: checkAgain != nil, initial: true) { _, unread in
            if unread { AccessibilityNotification.Announcement(AIConsentText.loadFailed).post() }
        }
        .onDisappear { consent.clearFailure() }
    }
}

/// What the second switch allows, under its name: the same words as the
/// consent sheet, wherever the switch can be turned on from (owner via the
/// coordinator, 2026-12-22: never a switch without what it allows).
struct FarmDataSwitchText: View {
    @State private var consent = AIConsent.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(AIConsentText.farmDataSwitch)
                .font(.subheadline.weight(.semibold))
            Text(AIConsentText.farmDataBody(consent.provider))
                .font(.footnote)
                .foregroundStyle(Palette.secondaryText)
        }
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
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

/// «Функции с изкуствен интелект» in Профил: the same two switches, each
/// changeable at any time (owner, 2026-12-22).
///
/// - The first on opens the question, so the words are read before anything
///   is recorded; off withdraws both answers, never refused by the server.
/// - The second sends its own write, on or off, and only while the first is
///   on: the person read what it means when they agreed to this wording.
///
/// Draws nothing until the state is known, so it reads nothing itself: a
/// `.task` on a view that can be empty never runs (`EmptyGroupTaskTests`).
/// Профил's own `.task` asks (`AIConsent.refreshIfUnknown`).
struct AIConsentSettings: View {
    @State private var consent = AIConsent.shared
    @State private var asking = false

    var body: some View {
        if let state = consent.state {
            Section {
                Toggle(AIConsentText.aiSwitch, isOn: Binding(
                    get: { !state.required },
                    set: { on in
                        if on {
                            asking = true
                        } else {
                            Task {
                                if await consent.withdraw() {
                                    AccessibilityNotification.Announcement(AIConsentText.withdrawn).post()
                                }
                            }
                        }
                    }))
                    .accessibilityInputLabels(A11y.Spoken.aiSwitch)
                Toggle(AIConsentText.farmDataSwitch, isOn: Binding(
                    get: { state.farmDataOn },
                    set: { on in
                        Task {
                            if on { await consent.agreeFarmData() } else { await consent.withdrawFarmData() }
                        }
                    }))
                    .disabled(state.required)
                    .accessibilityInputLabels(A11y.Spoken.aiFarmData)
                    .accessibilityHint(state.required ? AIConsentText.farmDataNeedsAIFirst : "")
                // What the second switch allows, under it, as on the web:
                // it is turned on from here with no other text in between.
                Text(AIConsentText.farmDataBody(state.provider))
                    .font(.footnote)
                    .foregroundStyle(Palette.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            } header: {
                SectionHeader(AIConsentText.settingsTitle)
            } footer: {
                SectionFooter {
                    VStack(alignment: .leading, spacing: 4) {
                        if state.required {
                            Text(AIConsentText.offDescription(state.provider))
                            Text(AIConsentText.farmDataNeedsAIFirst)
                        } else {
                            Text(AIConsentText.onDescription(date: state.consentedOn))
                            Text(state.farmDataOn ? AIConsentText.farmDataOnDescription(date: state.farmDataConsentedOn)
                                 : AIConsentText.farmDataOff)
                        }
                        // The sheet says its own failure; this is the switches'.
                        if !asking, let failure = consent.failure {
                            Text(failure).foregroundStyle(Palette.error)
                        }
                    }
                }
            }
            .disabled(consent.saving)
            .asksAIConsent(isPresented: $asking)
            // Said, not only shown: the line appears in a footer the
            // VoiceOver focus is not on.
            .onChange(of: consent.failure) { _, failure in
                if !asking, let failure { AccessibilityNotification.Announcement(failure).post() }
            }
            // The failure is shared: it must not greet the person on «Дом».
            .onDisappear { consent.clearFailure() }
        }
    }
}
