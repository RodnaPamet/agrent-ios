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

    var body: some View {
        NavigationStack {
            PageForm { FarmVoiceRows() }
                .inlineTitle(VoiceText.assistantSettings)
                .floatingClose { dismiss() }
        }
        .closesForRoutes()
    }
}

struct AssistantSettingsButton: View {
    @Binding var open: Bool

    var body: some View {
        Button(VoiceText.assistantSettings, systemImage: "gearshape") { open = true }
            .labelStyle(.iconOnly)
            .accessibilityInputLabels(A11y.spokenNames(VoiceText.settings, VoiceText.assistantSettings, "Settings"))
    }
}

/// The farm's two voice switches (owner, 2026-12-26): dictation, on unless
/// turned off, and the AI voice, off until turned on.
struct FarmVoiceRows: View {
    @State private var store = FarmVoiceStore()

    var body: some View {
        Section {
            toggle(VoiceText.farmSwitch, on: store.switches?.enabled ?? false, spoken: ["Диктуване", "Dictation"]) { .dictation($0) }
        } footer: {
            SectionFooter { said(VoiceText.farmNote, for: false) }
        }
        .task { await store.load() }
        .onChange(of: store.failure) { _, failure in
            if let failure { AccessibilityNotification.Announcement(failure).post() }
        }
        if let on = store.switches?.aiVoice {
            Section {
                toggle(VoiceText.aiVoiceSwitch, on: on, spoken: ["Глас на Агрент", "AI voice"]) { .aiVoice($0) }
            } footer: {
                SectionFooter { said(VoiceText.aiVoiceNote, for: true) }
            }
        }
    }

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
        do { switches = try await read() } catch {
            guard !Task.isCancelled else { return }
            failedAIVoice = false
            failure = UserMessage.text(for: error)
        }
    }

    func set(_ change: VoiceAPI.FarmChange) async {
        guard let before = switches, !saving else { return }
        failure = nil
        switch change {
        case .dictation(let on):
            failedAIVoice = false
            switches = .init(enabled: on, aiVoice: before.aiVoice)
        case .aiVoice(let on):
            failedAIVoice = true
            switches = .init(enabled: before.enabled, aiVoice: on)
        }
        saving = true
        defer { saving = false }
        do {
            let after = try await send(change)
            switches = after
            speaker.offer(after.aiVoice == true)
        } catch {
            switches = before
            failure = UserMessage.text(for: error)
        }
    }
}
