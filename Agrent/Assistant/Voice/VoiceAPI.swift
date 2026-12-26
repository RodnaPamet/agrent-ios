import Foundation

/// Dictation and the AI voice (#912, #913; agri-saas #3902): a recording goes to the server, which
/// sends it to Google and answers the text. Nothing is asked and nothing is
/// recorded by it: the text it answers is asked as the person's question.
enum VoiceAPI {
    /// The runtime flag. Without it the routes are a 404, so nothing is asked.
    static let flag = "assistant.voice"

    static var transcribePath: String { "\(FarmPath.root)/assistant/transcribe" }
    static var speakPath: String { "\(FarmPath.root)/assistant/speak" }
    static var farmPath: String { "\(FarmPath.root)/admin/voice" }
    static let consentPath = "/api/account/voice-consent"

    struct Availability: Decodable, Equatable, Sendable {
        let available: Bool
        /// Why not: `farm_off`, or no service on this installation.
        let reason: String?
        /// The farm has the AI voice on. Nil from a server before it.
        var speaks: Bool? = nil

        var farmIsOff: Bool { !available && reason == "farm_off" }
    }

    struct Transcript: Decodable, Equatable, Sendable {
        let text: String
        let heard: Bool
        /// The server's sentence when nobody was heard.
        let message: String?
    }

    /// The farm's own switches, its owner's and administrators'.
    struct FarmSwitches: Decodable, Equatable, Sendable {
        /// Dictation: on unless they turn it off.
        let enabled: Bool
        /// The AI voice: off until they turn it on. Nil from a server before it.
        var aiVoice: Bool? = nil
        /// Whose voice it is. Nil from a server before the choice, and for a
        /// voice this build does not know.
        var voice: Voice? = nil

        private enum CodingKeys: String, CodingKey { case enabled, aiVoice, voice }

        init(enabled: Bool, aiVoice: Bool? = nil, voice: Voice? = nil) {
            self.enabled = enabled
            self.aiVoice = aiVoice
            self.voice = voice
        }

        init(from decoder: any Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            enabled = try c.decode(Bool.self, forKey: .enabled)
            aiVoice = try c.decodeIfPresent(Bool.self, forKey: .aiVoice)
            voice = try c.decodeIfPresent(String.self, forKey: .voice).flatMap(Voice.init(rawValue:))
        }
    }

    /// The voices to choose from (owner, 2026-12-26), by the server's names.
    enum Voice: String, CaseIterable, Sendable {
        case sulafat, kore, charon

        var label: String {
            switch self {
            case .sulafat: "Сулафат, жена"
            case .kore: "Кора, жена"
            case .charon: "Харон, мъж"
            }
        }
    }

    /// One of the three; what is not named stays as it is.
    enum FarmChange: Encodable, Equatable, Sendable {
        case dictation(Bool), aiVoice(Bool), voice(Voice)

        private enum CodingKeys: String, CodingKey { case enabled, aiVoice, voice }

        func encode(to encoder: any Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            switch self {
            case .dictation(let on): try c.encode(on, forKey: .enabled)
            case .aiVoice(let on): try c.encode(on, forKey: .aiVoice)
            case .voice(let voice): try c.encode(voice.rawValue, forKey: .voice)
            }
        }
    }

    static func availability() async throws -> Availability {
        try await APIClient.shared.get(transcribePath, as: Availability.self)
    }

    /// SENDS THE PERSON'S VOICE to the server and on to Google: only for a
    /// recording they made and ended themselves, after they agreed to it.
    static func transcribe(_ sound: Data) async throws -> Transcript {
        let data = try await APIClient.shared.postSound(transcribePath, body: sound)
        return try await APIClient.shared.decode(data, as: Transcript.self)
    }

    /// SENDS AN ANSWER'S TEXT to the server and on to Google, which makes the
    /// sound of it: only on a farm that has the AI voice on, after the person
    /// agreed. An MP3.
    static func speak(_ text: String) async throws -> Data {
        struct Body: Encodable { let text: String }
        return try await APIClient.shared.postReturningData(speakPath, body: Body(text: text), idempotencyKey: nil)
    }

    static func farmSwitches() async throws -> FarmSwitches {
        try await APIClient.shared.get(farmPath, as: FarmSwitches.self)
    }

    /// A write, by the person's tap only.
    static func set(_ change: FarmChange) async throws -> FarmSwitches {
        try await APIClient.shared.put(farmPath, body: change, as: FarmSwitches.self)
    }
}
