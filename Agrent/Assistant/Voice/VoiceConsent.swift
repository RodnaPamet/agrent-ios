import Foundation
import Observation

/// Whether this person lets their voice go to Google (agri-saas #3902). Apart
/// from the AI agreement: another company and another kind of data.
struct VoiceConsentState: Decodable, Equatable, Sendable {
    /// True: ask before the first recording.
    let required: Bool
    let currentVersion: String
    /// The words the person agreed to: the ones before the AI voice cover
    /// dictation alone.
    var version: String? = nil
}

/// This person's answer, one per session, reset at Изход.
///
/// The server is the gate: it refuses a recording without the agreement, so a
/// stale «yes» here costs one refused recording, which is kept and sent again
/// after they answer.
@MainActor
@Observable
final class VoiceConsent {
    static let shared = VoiceConsent()

    /// The person takes it back. Said before the server is told: a conversation
    /// ends with the tap, whatever the signal.
    nonisolated static let withdrawn = Notification.Name("VoiceConsent.withdrawn")

    /// nil until the server has said.
    private(set) var state: VoiceConsentState?
    private(set) var saving = false
    private(set) var failure: String?

    @ObservationIgnored private let read: @MainActor () async throws -> VoiceConsentState
    @ObservationIgnored private let write: @MainActor (Bool) async throws -> VoiceConsentState

    init(read: @escaping @MainActor () async throws -> VoiceConsentState = {
             try await APIClient.shared.get(VoiceAPI.consentPath, as: VoiceConsentState.self)
         },
         write: @escaping @MainActor (Bool) async throws -> VoiceConsentState = { agree in
             if agree {
                 return try await APIClient.shared.post(
                     VoiceAPI.consentPath, body: Agreement(version: VoiceText.version), as: VoiceConsentState.self)
             }
             let data = try await APIClient.shared.deleteReturningData(VoiceAPI.consentPath)
             return try APIClient.shared.decode(data, as: VoiceConsentState.self)
         }) {
        self.read = read
        self.write = write
    }

    struct Agreement: Encodable, Equatable, Sendable {
        private(set) var agree = true
        /// The words THIS build shows, never the server's version echoed back:
        /// nobody is recorded as agreeing to a text they did not see.
        let version: String
    }

    /// To dictation.
    var given: Bool { state?.required == false }
    /// To the AI voice as well: these words, which say where an answer goes.
    var givenToVoice: Bool { given && state?.version == VoiceText.version }

    /// An answer was refused for want of it. Dictation stands.
    func askAgainForVoice() {
        state = state.map { .init(required: $0.required, currentVersion: $0.currentVersion, version: nil) }
    }

    func refreshIfUnknown() async {
        guard state == nil else { return }
        let epoch = SessionEpoch.current
        guard let answer = try? await read(), SessionEpoch.isCurrent(epoch), state == nil else { return }
        state = answer
    }

    /// A recording was refused for want of the agreement.
    func askAgain() { state = VoiceConsentState(required: true, currentVersion: state?.currentVersion ?? VoiceText.version) }

    /// A write, by the person's tap only. True when the server recorded it.
    @discardableResult
    func set(_ agree: Bool) async -> Bool {
        guard !saving else { return false }
        if !agree { NotificationCenter.default.post(name: Self.withdrawn, object: self) }
        saving = true
        failure = nil
        defer { saving = false }
        let epoch = SessionEpoch.current
        do {
            let answer = try await write(agree)
            guard SessionEpoch.isCurrent(epoch) else { return false }
            state = answer
            return answer.required != agree
        } catch {
            guard SessionEpoch.isCurrent(epoch) else { return false }
            failure = UserMessage.text(for: error)
            return false
        }
    }

    func clearFailure() { failure = nil }

    func reset() {
        state = nil
        failure = nil
    }
}
