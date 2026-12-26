import AVFoundation
import Observation

/// Reads an answer aloud with the phone's own Bulgarian voice (owner,
/// 2026-12-24: Apple's Daria). Nothing leaves the phone for it.
///
/// One for the app: an answer that opens a page closes the chat, and what it
/// was saying goes on over the page.
@MainActor
@Observable
final class AnswerSpeaker: NSObject {
    static let shared = AnswerSpeaker()

    /// The turn being read, for its button.
    private(set) var speaking: UUID?

    @ObservationIgnored private let synthesizer = AVSpeechSynthesizer()
    /// What is being said now: an older one's end must not end a newer one.
    @ObservationIgnored private var utterance: ObjectIdentifier?

    override init() {
        super.init()
        synthesizer.delegate = self
    }

    /// The best Bulgarian voice on this phone, or nil. Never another
    /// language's: Bulgarian read by one is not understood.
    static func voice(among voices: [AVSpeechSynthesisVoice] = AVSpeechSynthesisVoice.speechVoices()) -> AVSpeechSynthesisVoice? {
        voices.filter { $0.language == "bg-BG" }.max { $0.quality.rawValue < $1.quality.rawValue }
    }

    /// Whether answers to spoken questions are read by themselves. The phone's
    /// own setting, on until it is turned off.
    static let offKey = "assistant.speaksBack.off"
    static var speaksBack: Bool {
        get { !UserDefaults.standard.bool(forKey: offKey) }
        set { UserDefaults.standard.set(!newValue, forKey: offKey) }
    }

    func speak(_ text: String, for turn: UUID) {
        stop()
        guard let voice = Self.voice(), !text.isEmpty else { return }
        let session = AVAudioSession.sharedInstance()
        // Heard with the ringer off: the person asked aloud, or pressed.
        try? session.setCategory(.playback, mode: .spokenAudio, options: [.duckOthers])
        try? session.setActive(true)
        let next = AVSpeechUtterance(string: text)
        next.voice = voice
        utterance = ObjectIdentifier(next)
        speaking = turn
        synthesizer.speak(next)
    }

    func stop() {
        guard speaking != nil else { return }
        synthesizer.stopSpeaking(at: .immediate)
        ended()
    }

    private func ended() {
        speaking = nil
        utterance = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    private func finished(_ which: ObjectIdentifier) {
        if which == utterance { ended() }
    }
}

extension AnswerSpeaker: AVSpeechSynthesizerDelegate {
    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        let which = ObjectIdentifier(utterance)
        Task { @MainActor in self.finished(which) }
    }

    /// A call came in: it does not go on by itself afterwards.
    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didPause utterance: AVSpeechUtterance) {
        Task { @MainActor in self.stop() }
    }
}
