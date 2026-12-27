import AVFoundation
import Observation
import UIKit

/// Reads an answer aloud in the AI voice (owner, 2026-12-26), on a farm whose
/// owner or administrator turned it on. The phone's own Bulgarian voice, which
/// did it for a day, was not good enough and is gone.
///
/// The text goes to the server and on to Google, so it is asked for only while
/// the server says the farm has it on, and after the person agreed.
///
/// One for the app: an answer that opens a page closes the chat, and what it
/// was saying goes on over the page.
@MainActor
@Observable
final class AnswerSpeaker: NSObject {
    static let shared = AnswerSpeaker()

    /// The farm has the AI voice on. Unknown is no.
    private(set) var offered = false
    /// The turn being read, or about to be, for its button.
    private(set) var speaking: UUID?
    /// Why the last one was not read, for the turn it was of.
    private(set) var failure: (turn: UUID, text: String)?

    @ObservationIgnored private let fetch: @MainActor (String) async throws -> Data
    @ObservationIgnored private var player: AVAudioPlayer?
    @ObservationIgnored private var reading: Task<Void, Never>?
    @ObservationIgnored private var partEnded: CheckedContinuation<Void, Never>?
    /// The last answer's sound, so that hearing it again costs nothing. In
    /// memory, and one answer.
    @ObservationIgnored private var kept: (text: String, parts: [Int: Data])?
    @ObservationIgnored private var interruption: NSObjectProtocol?

    init(fetch: @escaping @MainActor (String) async throws -> Data = { try await VoiceAPI.speak($0) }) {
        self.fetch = fetch
        super.init()
        // A call came in: it does not go on by itself afterwards.
        interruption = NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification, object: nil, queue: .main
        ) { [weak self] _ in MainActor.assumeIsolated { self?.stop() } }
    }

    /// Whether answers to spoken questions are read by themselves. The phone's
    /// own setting, on until it is turned off.
    static let offKey = "assistant.speaksBack.off"
    static var speaksBack: Bool {
        get { !UserDefaults.standard.bool(forKey: offKey) }
        set { UserDefaults.standard.set(!newValue, forKey: offKey) }
    }

    func offer(_ on: Bool) {
        offered = on
        if !on { stop() }
    }

    /// Another voice from now on: the sound kept of the last answer is the old
    /// one's.
    func voiceChanged() {
        stop()
        kept = nil
    }

    func speak(_ text: String, for turn: UUID) {
        stop()
        let parts = Self.parts(of: text)
        guard offered, !parts.isEmpty else { return }
        if kept?.text != text { kept = (text, [:]) }
        failure = nil
        speaking = turn
        reading = Task { [weak self] in await self?.read(parts, for: turn) }
    }

    func stop() {
        reading?.cancel()
        reading = nil
        player?.stop()
        player = nil
        partEnded?.resume()
        partEnded = nil
        guard speaking != nil else { return }
        speaking = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    /// At the session's end: another person's farm may have it off.
    func reset() {
        stop()
        offered = false
        failure = nil
        kept = nil
    }

    /// For the tests: it has been read, or could not be.
    func settled() async { await reading?.value }

    private func read(_ parts: [String], for turn: UUID) async {
        do {
            var next = Task { try await self.sound(0, of: parts) }
            for index in parts.indices {
                let data = try await next.value
                guard !Task.isCancelled else { return }
                // The one after is made while this one is heard.
                if index + 1 < parts.count { next = Task { try await self.sound(index + 1, of: parts) } }
                try await play(data)
                guard !Task.isCancelled else { return }
            }
            stop()
        } catch {
            guard !Task.isCancelled, speaking == turn else { return }
            if case APIClient.APIError.http(_, "VOICE_CONSENT_REQUIRED"?, _, _, _) = error { VoiceConsent.shared.askAgainForVoice() }
            if case APIClient.APIError.http(_, "SPEAK_DISABLED_FOR_FARM"?, _, _, _) = error { offered = false }
            stop()
            failure = (turn, UserMessage.text(for: error))
        }
    }

    private func sound(_ index: Int, of parts: [String]) async throws -> Data {
        if let ready = kept?.parts[index] { return ready }
        let text = kept?.text
        let data = try await fetch(parts[index])
        if kept?.text == text { kept?.parts[index] = data }
        return data
    }

    private func play(_ data: Data) async throws {
        let session = AVAudioSession.sharedInstance()
        // Heard with the ringer off: the person asked aloud, or pressed.
        try? session.setCategory(.playback, mode: .spokenAudio, options: [.duckOthers])
        try? session.setActive(true)
        let player = try AVAudioPlayer(data: data)
        player.delegate = self
        self.player = player
        guard player.play() else { return }
        await withCheckedContinuation { partEnded = $0 }
    }

    // MARK: - Parts

    /// The server takes 2,000 characters.
    nonisolated static let longest = 1_500
    /// The first is short, so the voice begins at once.
    nonisolated static let first = 250

    /// The answer in parts that end where a sentence does. Nothing is left out.
    nonisolated static func parts(of text: String) -> [String] {
        var parts: [String] = []
        var part = ""
        func room() -> Int { parts.isEmpty ? first : longest }
        for sentence in sentences(of: text) {
            if !part.isEmpty, part.count + 1 + sentence.count > room() {
                parts.append(part)
                part = ""
            }
            part = part.isEmpty ? sentence : "\(part) \(sentence)"
        }
        if !part.isEmpty { parts.append(part) }
        return parts
    }

    private nonisolated static func sentences(of text: String) -> [String] {
        var found: [String] = []
        for line in text.split(separator: "\n") {
            line.enumerateSubstrings(in: line.startIndex..., options: .bySentences) { sentence, _, _, _ in
                var left = Substring((sentence ?? "").trimmingCharacters(in: .whitespaces))
                // One with no end in sight is cut at a word.
                while left.count > longest {
                    let edge = left.index(left.startIndex, offsetBy: longest)
                    let cut = left[..<edge].lastIndex(of: " ") ?? edge
                    found.append(String(left[..<cut]))
                    left = left[cut...].drop { $0 == " " }
                }
                if !left.isEmpty { found.append(String(left)) }
            }
        }
        return found
    }
}

extension AnswerSpeaker: AVAudioPlayerDelegate {
    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        let which = ObjectIdentifier(player)
        Task { @MainActor in self.ended(which) }
    }

    /// Only of the part being heard: an older one's end must not cut a newer.
    private func ended(_ which: ObjectIdentifier) {
        guard let player, ObjectIdentifier(player) == which else { return }
        partEnded?.resume()
        partEnded = nil
    }
}
