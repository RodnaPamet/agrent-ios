import Foundation

/// Dictation (#912; agri-saas #3902): a recording goes to the server, which
/// sends it to Google and answers the text. Nothing is asked and nothing is
/// recorded by it: the text it answers is asked as the person's question.
enum VoiceAPI {
    /// The runtime flag. Without it the routes are a 404, so nothing is asked.
    static let flag = "assistant.voice"

    static var transcribePath: String { "\(FarmPath.root)/assistant/transcribe" }
    static var farmPath: String { "\(FarmPath.root)/admin/voice" }
    static let consentPath = "/api/account/voice-consent"

    struct Availability: Decodable, Equatable, Sendable {
        let available: Bool
        /// Why not: `farm_off`, or no service on this installation.
        let reason: String?

        var farmIsOff: Bool { !available && reason == "farm_off" }
    }

    struct Transcript: Decodable, Equatable, Sendable {
        let text: String
        let heard: Bool
        /// The server's sentence when nobody was heard.
        let message: String?
    }

    /// The farm's own switch, its owner's and administrators'.
    struct FarmSwitch: Codable, Equatable, Sendable {
        let enabled: Bool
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

    static func farmSwitch() async throws -> FarmSwitch {
        try await APIClient.shared.get(farmPath, as: FarmSwitch.self)
    }

    /// A write, by the person's tap only.
    static func setFarmSwitch(_ on: Bool) async throws -> FarmSwitch {
        try await APIClient.shared.put(farmPath, body: FarmSwitch(enabled: on), as: FarmSwitch.self)
    }
}
