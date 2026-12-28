import Foundation
import Observation

/// What records the voice: `VoiceNoteRecorder`, or a stand-in in the tests.
@MainActor
protocol DictationRecorder: AnyObject {
    var state: VoiceNoteRecorder.State { get }
    var elapsed: TimeInterval { get }
    /// Called when the recording ended by itself: a minute has passed, or a
    /// call came in.
    var endedByItself: (() -> Void)? { get set }
    /// How loud it is, in decibels under full scale, and the second it is. Only
    /// measured while somebody asks.
    var onLevel: ((Float, TimeInterval) -> Void)? { get set }
    func start() async
    func stop()
    func sound() -> Data?
    func discard()
}

/// Speaking instead of typing (#912): one recording at a time, from the
/// microphone's tap to the question.
///
/// A recording that could not be sent is kept until it is sent or thrown away,
/// so nobody has to say it twice for a lost signal. It is thrown away when it
/// was read, refused for what it is, cancelled, or left with the conversation.
@MainActor
@Observable
final class VoiceDictation {
    enum Phase: Equatable {
        case idle
        case recording
        case working
        /// `again`: the recording is still here to be sent.
        case failed(String, again: Bool)
        case denied
    }

    /// Under the server's minute, which it measures itself.
    static let limit: TimeInterval = 58

    private(set) var phase: Phase = .idle
    /// The microphone is drawn: the flag, the farm's switch and a service. For
    /// somebody who may turn the farm's switch on it is drawn before that too:
    /// the owner looked for it and nothing said why it was missing.
    private(set) var offered = false
    private(set) var farmIsOff = false
    /// The farm has the AI voice on: a switch of its own, whatever dictation is.
    private(set) var speaks = false
    /// Asked whether to turn dictation on for the farm.
    var askingFarm = false
    private(set) var savingFarm = false
    /// The question in the field was spoken, so its answer is.
    private(set) var dictated = false
    /// The agreement stands in the way of the recording just asked for.
    var asking = false
    /// The last recording had no words in it.
    private(set) var heardNothing = false
    /// What was heard, for the field. Taken once.
    private(set) var heard: String?

    var elapsed: TimeInterval { recorder.elapsed }
    var busy: Bool { phase == .recording || phase == .working }

    @ObservationIgnored private let recorder: any DictationRecorder
    @ObservationIgnored private let consent: VoiceConsent
    @ObservationIgnored private let available: @MainActor () async throws -> VoiceAPI.Availability
    @ObservationIgnored private let turnFarmOn: @MainActor () async throws -> Bool
    @ObservationIgnored private let transcribe: @MainActor (Data) async throws -> VoiceAPI.Transcript
    @ObservationIgnored private var sending: Task<Void, Never>?
    /// Nobody began to speak, in a recording that ends by itself. It was thrown away.
    @ObservationIgnored var nobodySpoke: (() -> Void)?
    @ObservationIgnored private var end: SpeechEnd?
    /// Moves with every start and cancel, so what a cancelled one brings back
    /// is dropped.
    @ObservationIgnored private var round = 0

    init(recorder: (any DictationRecorder)? = nil, consent: VoiceConsent? = nil,
         available: @escaping @MainActor () async throws -> VoiceAPI.Availability = { try await VoiceAPI.availability() },
         turnFarmOn: @escaping @MainActor () async throws -> Bool = { try await VoiceAPI.set(.dictation(true)).enabled },
         transcribe: @escaping @MainActor (Data) async throws -> VoiceAPI.Transcript = { try await VoiceAPI.transcribe($0) }) {
        self.recorder = recorder ?? VoiceNoteRecorder(limit: Self.limit)
        self.consent = consent ?? .shared
        self.available = available
        self.turnFarmOn = turnFarmOn
        self.transcribe = transcribe
        self.recorder.endedByItself = { [weak self] in self?.finish() }
    }

    /// The end of what the person says, by the quiet after it (#913).
    private func listenForTheEnd(_ on: Bool) {
        end = on ? SpeechEnd() : nil
        recorder.onLevel = !on ? nil : { [weak self] level, time in
            guard let self, self.phase == .recording, let verdict = self.end?.hear(level, at: time) else { return }
            switch verdict {
            case .listening: break
            case .finished: self.finish()
            case .nobody:
                self.cancel()
                self.nobodySpoke?()
            }
        }
    }

    /// Asked when the conversation opens. Unknown is no microphone, except while
    /// somebody is talking: `talking` keeps what is there until the server itself
    /// says that it is off, for a weak signal cut the answer off mid-sentence.
    func check(flagOn: Bool, mayManage: Bool, talking: @MainActor () -> Bool = { false }) async {
        let said: VoiceAPI.Availability?
        do {
            said = try await flagOn ? available() : nil
        } catch {
            if talking(), !Self.isRefusal(error) { return }
            said = nil
        }
        guard let answer = said else {
            offered = false
            speaks = false
            return
        }
        speaks = answer.speaks == true
        farmIsOff = answer.farmIsOff
        offered = answer.available || (farmIsOff && mayManage)
        if offered || speaks { await consent.refreshIfUnknown() }
    }

    /// The server's own «not for you», and not a lost signal or a page of the
    /// network's that was no answer at all.
    private static func isRefusal(_ error: any Error) -> Bool {
        if case APIClient.APIError.http(let status, _, _, _, _) = error { return status == 403 || status == 404 }
        return false
    }

    /// The microphone's tap. The agreement first, and the phone's own
    /// permission after it, each asked once. `untilQuiet`: it ends when the
    /// person has, without «Готово».
    func speak(untilQuiet: Bool = false) async {
        guard !busy else { return }
        guard !farmIsOff else { askingFarm = true; return }
        await consent.refreshIfUnknown()
        guard consent.given else { asking = true; return }
        round += 1
        let mine = round
        heardNothing = false
        listenForTheEnd(untilQuiet)
        await recorder.start()
        // Left while iOS was asking.
        guard mine == round else { recorder.discard(); return }
        switch recorder.state {
        case .recording: phase = .recording
        case .denied: phase = .denied
        default: phase = .failed(VoiceText.failed, again: false)
        }
    }

    /// «Включи за стопанството»: a write, by the tap of its owner or an
    /// administrator. Then on to what they were about to say.
    func enableForFarm() async {
        guard !savingFarm else { return }
        savingFarm = true
        defer { savingFarm = false }
        do {
            farmIsOff = !(try await turnFarmOn())
        } catch {
            phase = .failed(UserMessage.text(for: error), again: false)
            return
        }
        if !farmIsOff { await speak() }
    }

    /// «Готово», the minute's end, or «Изпрати пак».
    func finish() {
        guard phase != .working else { return }
        recorder.stop()
        guard let sound = recorder.sound() else {
            recorder.discard()
            phase = .failed(VoiceText.failed, again: false)
            return
        }
        phase = .working
        let mine = round
        sending = Task { [weak self, transcribe] in
            let outcome: Result<VoiceAPI.Transcript, any Error>
            do { outcome = .success(try await transcribe(sound)) } catch { outcome = .failure(error) }
            guard let self, mine == self.round, !Task.isCancelled else { return }
            self.take(outcome)
        }
    }

    /// For the tests: the request in flight has been answered.
    func settled() async { await sending?.value }

    private func take(_ outcome: Result<VoiceAPI.Transcript, any Error>) {
        switch outcome {
        case .success(let answer):
            recorder.discard()
            let text = answer.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard answer.heard, !text.isEmpty else {
                heardNothing = true
                phase = .failed(answer.message ?? VoiceText.notHeard, again: false)
                return
            }
            heard = text
            phase = .idle
        case .failure(let error):
            if case APIClient.APIError.http(_, "VOICE_CONSENT_REQUIRED"?, _, _, _) = error {
                // Kept: it goes as soon as they agree.
                consent.askAgain()
                phase = .failed(UserMessage.text(for: error), again: true)
                asking = true
                return
            }
            let again = Self.mayGoAgain(after: error)
            if !again { recorder.discard() }
            phase = .failed(UserMessage.text(for: error), again: again)
        }
    }

    /// Not the recording's fault: the signal, or the service.
    static func mayGoAgain(after error: any Error) -> Bool {
        if case APIClient.APIError.http(let status, _, _, _, _) = error { return status >= 500 || status == 429 }
        return error is URLError
    }

    /// The person agreed: what they were about to say, or what they said.
    func agreed() async {
        asking = false
        if case .failed(_, again: true) = phase { finish() } else { await speak() }
    }

    func takeHeard() -> String? {
        defer { heard = nil }
        if heard != nil { dictated = true }
        return heard
    }

    /// The question left the field, sent or wiped: whether it was spoken.
    func takeDictated() -> Bool {
        defer { dictated = false }
        return dictated
    }

    /// Thrown away: «Откажи записа», the conversation closed, the app left.
    func cancel() {
        round += 1
        sending?.cancel()
        sending = nil
        recorder.discard()
        phase = .idle
        asking = false
    }

    /// A question that was only spoken is asked at once (owner, 2026-12-26). One
    /// begun by hand waits for the hand: what was said is a part of it.
    /// Nothing is saved either way: a record opens as a form.
    static func goesByItself(over draft: String) -> Bool {
        draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// The field's words with what was heard after them.
    static func joined(_ draft: String, _ heard: String) -> String {
        let before = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        return before.isEmpty ? heard : "\(before) \(heard)"
    }
}
