import SwiftUI
import Observation

/// Агрент's settings, behind the gear on its page (owner, 2026-12-26; the
/// switches stood in Админ before). For an owner or administrator, whose
/// switches they are.
struct AssistantSettingsSheet: View {
    @Environment(\.dismiss) private var dismiss

    /// Whether this person has anything to set: the server refuses the rest.
    static func isOffered(flagOn: Bool, person: CurrentUser?) -> Bool {
        flagOn && person?.permissions?.canAdmin == true
    }

    static func gear(_ open: Binding<Bool>) -> BarAction {
        BarAction(VoiceText.assistantSettings, systemImage: "gearshape",
                  spoken: A11y.spokenNames(VoiceText.settings, VoiceText.assistantSettings, "Settings")) {
            open.wrappedValue = true
        }
    }

    var body: some View {
        NavigationStack {
            PageForm { FarmVoiceRows() }
                .inlineTitle(VoiceText.assistantSettings)
                .floatingClose { dismiss() }
        }
        .closesForRoutes()
    }
}

/// The farm's two voice switches (owner, 2026-12-26): dictation, on unless
/// turned off, and the AI voice, off until turned on.
struct FarmVoiceRows: View {
    @State private var store = FarmVoiceStore()
    @State private var speaker = AnswerSpeaker.shared
    @State private var consent = VoiceConsent.shared
    @State private var asking = false
    /// The sample's own place among the answers that are read.
    private static let sample = UUID()

    var body: some View {
        Section {
            toggle(VoiceText.farmSwitch, on: store.switches?.enabled ?? false, spoken: ["Диктуване", "Dictation"]) { .dictation($0) }
        } footer: {
            SectionFooter { said(VoiceText.farmNote, for: false) }
        }
        .task { await store.load() }
        .task { await consent.refreshIfUnknown() }
        .onDisappear { if speaker.speaking == Self.sample { speaker.stop() } }
        .onChange(of: store.failure) { _, failure in
            if let failure { AccessibilityNotification.Announcement(failure).post() }
        }
        if let on = store.switches?.aiVoice {
            Section {
                toggle(VoiceText.aiVoiceSwitch, on: on, spoken: ["Глас на Агрент", "AI voice"]) { .aiVoice($0) }
                if on, let voice = store.switches?.voice { choice(voice) }
            } footer: {
                SectionFooter { said(VoiceText.aiVoiceNote, for: true) }
            }
        }
    }

    /// Whose voice, heard as soon as it is chosen, and again by «Чуй гласа».
    @ViewBuilder
    private func choice(_ voice: VoiceAPI.Voice) -> some View {
        MenuPicker(VoiceText.whichVoice, selection: Binding(get: { voice }, set: { chosen in
            Task { if await store.set(.voice(chosen)), consent.givenToVoice { speaker.speak(VoiceText.voiceSample, for: Self.sample) } }
        }), value: voice.label) {
            ForEach(VoiceAPI.Voice.allCases, id: \.self) { Text($0.label).tag($0) }
        }
        .disabled(store.saving)
        let playing = speaker.speaking == Self.sample
        Button(playing ? VoiceText.stopReading : VoiceText.hearVoice, systemImage: playing ? "stop.circle" : "speaker.wave.2") {
            if playing { speaker.stop() } else if consent.givenToVoice { hear() } else { asking = true }
        }
        .buttonStyle(.borderless)
        .disabled(store.saving)
        .accessibilityInputLabels(A11y.spokenNames(playing ? VoiceText.stopReading : VoiceText.hearVoice, playing ? "Stop" : "Play"))
        // The sample goes to Google as an answer does: agreed to first, once.
        .sheet(isPresented: $asking) { VoiceConsentSheet { hear() } }
        if let failure = speaker.failure, failure.turn == Self.sample {
            Text(failure.text)
                .font(.footnote)
                .foregroundStyle(Palette.warning)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func hear() { speaker.speak(VoiceText.voiceSample, for: Self.sample) }

    private func toggle(_ title: String, on: Bool, spoken: [String],
                        change: @escaping (Bool) -> VoiceAPI.FarmChange) -> some View {
        Toggle(title, isOn: Binding(get: { on }, set: { value in Task { await store.set(change(value)) } }))
            .disabled(store.switches == nil || store.saving)
            .accessibilityInputLabels(A11y.spokenNames(title, spoken[0], spoken[1]))
    }

    /// A refusal is said under the switch it is of.
    private func said(_ note: String, for aiVoice: Bool) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(note)
            if store.failedAIVoice == aiVoice, let failure = store.failure {
                Text(failure).foregroundStyle(Palette.error)
            }
        }
    }
}

/// Shown at once, and put back with the reason if the server refuses.
@MainActor
@Observable
final class FarmVoiceStore {
    private(set) var switches: VoiceAPI.FarmSwitches?
    private(set) var saving = false
    private(set) var failure: String?
    private(set) var failedAIVoice = false

    @ObservationIgnored private let read: @MainActor () async throws -> VoiceAPI.FarmSwitches
    @ObservationIgnored private let send: @MainActor (VoiceAPI.FarmChange) async throws -> VoiceAPI.FarmSwitches
    @ObservationIgnored private let speaker: AnswerSpeaker

    init(read: @escaping @MainActor () async throws -> VoiceAPI.FarmSwitches = { try await VoiceAPI.farmSwitches() },
         send: @escaping @MainActor (VoiceAPI.FarmChange) async throws -> VoiceAPI.FarmSwitches = { try await VoiceAPI.set($0) },
         speaker: AnswerSpeaker? = nil) {
        self.read = read
        self.send = send
        self.speaker = speaker ?? .shared
    }

    func load() async {
        do {
            let read = try await read()
            switches = read
            speaker.offer(read.aiVoice == true)
        } catch {
            guard !Task.isCancelled else { return }
            failedAIVoice = false
            failure = UserMessage.text(for: error)
        }
    }

    /// Whether the server took it.
    @discardableResult
    func set(_ change: VoiceAPI.FarmChange) async -> Bool {
        guard let before = switches, !saving else { return false }
        failure = nil
        switch change {
        case .dictation(let on):
            failedAIVoice = false
            switches = .init(enabled: on, aiVoice: before.aiVoice, voice: before.voice)
        case .aiVoice(let on):
            failedAIVoice = true
            switches = .init(enabled: before.enabled, aiVoice: on, voice: before.voice)
        case .voice(let voice):
            failedAIVoice = true
            switches = .init(enabled: before.enabled, aiVoice: before.aiVoice, voice: voice)
        }
        saving = true
        defer { saving = false }
        do {
            let after = try await send(change)
            switches = after
            if case .voice = change { speaker.voiceChanged() }
            speaker.offer(after.aiVoice == true)
            return true
        } catch {
            switches = before
            failure = UserMessage.text(for: error)
            return false
        }
    }
}
