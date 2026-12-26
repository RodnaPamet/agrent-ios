import SwiftUI

/// The question before the first recording: to whom the voice goes, what goes
/// with it and that nothing is kept.
struct VoiceConsentSheet: View {
    let agreed: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var consent = VoiceConsent.shared

    var body: some View {
        NavigationStack {
            PageForm {
                Section {
                    // One block: the two answers stay above the round close button.
                    VStack(alignment: .leading, spacing: 10) {
                        Text(VoiceText.lead)
                        ForEach(VoiceText.sent, id: \.self) { line in
                            Label { Text(line) } icon: { Image(systemName: "circle.fill").font(.system(size: 5)) }
                        }
                        Text(VoiceText.change)
                    }
                    .font(.subheadline)
                    Link(destination: PolicyPage.privacy.url) {
                        Label(AIConsentText.privacyLink, systemImage: PolicyPage.privacy.icon)
                    }
                    .accessibilityInputLabels(PolicyPage.privacy.spokenNames)
                }
                .fixedSize(horizontal: false, vertical: true)
                Section {
                    Button {
                        Task {
                            guard await consent.set(true) else { return }
                            dismiss()
                            agreed()
                        }
                    } label: {
                        if consent.saving {
                            ProgressView().frame(maxWidth: .infinity).accessibilityLabel(VoiceText.agree)
                        } else {
                            Label(VoiceText.agree, systemImage: "checkmark.circle")
                        }
                    }
                    .disabled(consent.saving)
                    .accessibilityInputLabels(A11y.spokenNames(VoiceText.agree, "Съгласие", "Agree"))
                    Button { dismiss() } label: { Label(VoiceText.notNow, systemImage: "xmark.circle") }
                        .disabled(consent.saving)
                        .accessibilityInputLabels(A11y.spokenNames(VoiceText.notNow, "Not now"))
                } footer: {
                    SectionFooter { if let failure = consent.failure { Text(failure).foregroundStyle(Palette.error) } }
                }
            }
            .inlineTitle(VoiceText.title)
            .floatingClose { dismiss() }
        }
        .interactiveDismissDisabled(consent.saving)
        .closesForRoutes()
        .onChange(of: consent.failure) { _, failure in
            if let failure { AccessibilityNotification.Announcement(failure).post() }
        }
        .onDisappear { consent.clearFailure() }
    }
}

/// «Диктуване с глас» in Профил: how the person takes the agreement back.
/// Draws nothing until the server has said; Профил's own `.task` asks.
struct VoiceConsentSettings: View {
    @State private var speaksBack = AnswerSpeaker.speaksBack
    @State private var consent = VoiceConsent.shared
    @State private var flags = FeatureFlags.shared
    @State private var asking = false

    var body: some View {
        if flags.isOn(VoiceAPI.flag), consent.state != nil {
            Section {
                Toggle(VoiceText.personSwitch, isOn: Binding(
                    get: { consent.given },
                    set: { on in if on { asking = true } else { Task { await consent.set(false) } } }))
                    .accessibilityInputLabels(A11y.spokenNames(VoiceText.personSwitch, "Диктуване", "Dictation"))
                if AnswerSpeaker.voice() != nil {
                    Toggle(VoiceText.speaksBack, isOn: $speaksBack)
                        .onChange(of: speaksBack) { _, on in AnswerSpeaker.speaksBack = on }
                        .accessibilityInputLabels(A11y.spokenNames(VoiceText.speaksBack, "Отговаряй с глас", "Speak back"))
                }
            } footer: {
                SectionFooter {
                    if !asking, let failure = consent.failure { Text(failure).foregroundStyle(Palette.error) }
                }
            }
            .disabled(consent.saving)
            .sheet(isPresented: $asking) { VoiceConsentSheet {} }
            .onDisappear { consent.clearFailure() }
        }
    }
}

/// «Диктуване в стопанството» in Админ: the farm's own switch.
struct FarmVoiceRow: View {
    @State private var on: Bool?
    @State private var saving = false
    @State private var failure: String?

    var body: some View {
        Section {
            Toggle(VoiceText.farmSwitch, isOn: Binding(get: { on ?? false }, set: { set($0) }))
                .disabled(on == nil || saving)
                .accessibilityInputLabels(A11y.spokenNames(VoiceText.farmSwitch, "Диктуване", "Dictation"))
        } footer: {
            SectionFooter {
                VStack(alignment: .leading, spacing: 4) {
                    Text(VoiceText.farmNote)
                    if let failure { Text(failure).foregroundStyle(Palette.error) }
                }
            }
        }
        .task {
            do { on = try await VoiceAPI.farmSwitch().enabled } catch where !Task.isCancelled {
                failure = UserMessage.text(for: error)
            } catch {}
        }
        .onChange(of: failure) { _, failure in
            if let failure { AccessibilityNotification.Announcement(failure).post() }
        }
    }

    private func set(_ value: Bool) {
        let before = on
        on = value
        saving = true
        failure = nil
        Task {
            defer { saving = false }
            do { on = try await VoiceAPI.setFarmSwitch(value).enabled } catch {
                on = before
                failure = UserMessage.text(for: error)
            }
        }
    }
}
