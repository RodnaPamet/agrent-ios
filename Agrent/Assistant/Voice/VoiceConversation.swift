import AVFoundation
import Observation
import UIKit

/// «Разговор» (#913; owner, 2026-12-27: build it): the microphone opens by itself
/// after each answer, so a person with their hands full only talks.
///
/// Started by a tap each time, only while the chat is on the screen, and ended by
/// a tap, by «край», by nine seconds of silence, by a call, by lost headphones,
/// by an error, or by whatever covers or closes the chat. It never says why less
/// than it knows. Saving is by tap, as everywhere.
///
/// It listens after the answer, not during: the phone would hear itself. «Прекъсни»
/// stops the answer and listens at once.
@MainActor
@Observable
final class VoiceConversation {
    enum Phase: Equatable { case listening, thinking, speaking }

    private(set) var on = false
    /// Why the last one ended, when it was not the person's own doing.
    private(set) var ended: String?
    /// The agreement to the AI voice stands before the first one.
    var asking = false

    let dictation: VoiceDictation
    @ObservationIgnored private let speaker: AnswerSpeaker
    @ObservationIgnored private let consent: VoiceConsent
    @ObservationIgnored private let breath: Duration
    @ObservationIgnored private let keepsAwake: @MainActor (Bool) -> Void
    /// Recordings in a row in which the server heard no words.
    @ObservationIgnored private var unheard = 0
    @ObservationIgnored private var watch: Watch?
    @ObservationIgnored private var next: Task<Void, Never>?

    init(dictation: VoiceDictation? = nil, speaker: AnswerSpeaker? = nil, consent: VoiceConsent? = nil,
         breath: Duration = .milliseconds(300),
         keepsAwake: @escaping @MainActor (Bool) -> Void = { UIApplication.shared.isIdleTimerDisabled = $0 }) {
        let dictation = dictation ?? VoiceDictation()
        self.dictation = dictation
        self.speaker = speaker ?? .shared
        self.consent = consent ?? .shared
        self.breath = breath
        self.keepsAwake = keepsAwake
        dictation.nobodySpoke = { [weak self] in self?.end(VoiceText.endedInSilence) }
        let center = NotificationCenter.default
        watch = Watch([
            center.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] note in
                let began = (note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt) == AVAudioSession.InterruptionType.began.rawValue
                if began { MainActor.assumeIsolated { self?.endForACall() } }
            },
            center.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main) { [weak self] note in
                let gone = (note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt)
                    == AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue
                if gone { MainActor.assumeIsolated { self?.end(VoiceText.endedByHeadphones) } }
            },
        ])
    }

    /// Stops watching when the conversation goes.
    private final class Watch {
        private let tokens: [NSObjectProtocol]
        init(_ tokens: [NSObjectProtocol]) { self.tokens = tokens }
        deinit { for token in tokens { NotificationCenter.default.removeObserver(token) } }
    }

    /// Where it can be: both the ear and the voice, and VoiceOver not talking
    /// over them.
    static func isOffered(dictation: VoiceDictation, voiceOver: Bool = UIAccessibility.isVoiceOverRunning) -> Bool {
        dictation.offered && !dictation.farmIsOff && dictation.speaks && !voiceOver
    }

    func phase(answering: Bool) -> Phase {
        if speaker.speaking != nil { return .speaking }
        return dictation.phase == .recording ? .listening : .thinking
    }

    /// Asked for from outside the chat (`ConversationCall`). There is no button
    /// here to be missing, so what stands in the way is said.
    func start(calledWithVoiceOver voiceOver: Bool = UIAccessibility.isVoiceOverRunning) async {
        guard Self.isOffered(dictation: dictation, voiceOver: voiceOver) else {
            ended = voiceOver ? VoiceText.noConversationOverVoiceOver : VoiceText.noConversation
            return
        }
        await start()
    }

    /// The person's tap.
    func start() async {
        guard !on else { return }
        ended = nil
        await consent.refreshIfUnknown()
        guard consent.givenToVoice else { asking = true; return }
        on = true
        unheard = 0
        keepsAwake(true)
        await listen()
    }

    func end(_ why: String? = nil) {
        guard on else { return }
        on = false
        ended = why
        next?.cancel()
        next = nil
        keepsAwake(false)
        dictation.cancel()
        speaker.stop()
    }

    /// Only words that were being said are lost with it.
    private func endForACall() { end(dictation.busy ? VoiceText.endedByCallMidWord : VoiceText.endedByCall) }

    /// The chat closed for the page an answer opened. The answer is heard to its
    /// end there, and nothing listens after it.
    func leave() {
        guard on else { return }
        on = false
        next?.cancel()
        next = nil
        keepsAwake(false)
        dictation.cancel()
    }

    /// Another question, or the chat was reopened: it is old news.
    func forgetWhy() { ended = nil }

    private func listen() async {
        guard on, !dictation.busy else { return }
        await dictation.speak(untilQuiet: true)
        // Refused by the phone, or something stands in the way: said there.
        if on, dictation.phase != .recording { end() }
    }

    private func listenSoon() {
        next?.cancel()
        next = Task { [weak self, breath] in
            try? await Task.sleep(for: breath)
            guard !Task.isCancelled else { return }
            await self?.listen()
        }
    }

    /// For the tests: the next listening has begun, or will not.
    func settled() async { await next?.value }

    /// What was heard: a question to ask, or the word that ends it.
    func isQuestion(_ heard: String) -> Bool {
        guard on else { return true }
        unheard = 0
        guard Self.isFarewell(heard) else { return true }
        end()
        return false
    }

    /// The recording came to nothing.
    func dictationFailed(_ phase: VoiceDictation.Phase) {
        guard on else { return }
        // Noise that was not words, once: it asks again. Twice is no conversation.
        if dictation.heardNothing, unheard == 0 {
            unheard += 1
            dictation.cancel()
            return listenSoon()
        }
        switch phase {
        case .failed, .denied:
            // Its own notice says why, and offers to send it again.
            on = false
            next?.cancel()
            keepsAwake(false)
            speaker.stop()
        case .idle, .recording, .working: break
        }
    }

    /// The answer is whole. Without words there is nothing to go on from, and the
    /// screen says why.
    func answered(_ words: String?, turn: UUID) {
        guard on else { return }
        guard let words, !words.isEmpty else { return end(VoiceText.endedWithoutAnswer) }
        speaker.speak(words, for: turn)
        if speaker.speaking == nil { end(VoiceText.endedWithoutVoice) }
    }

    func stoppedSpeaking() {
        guard on, !dictation.busy else { return }
        if speaker.failure != nil { return end(VoiceText.endedWithoutVoice) }
        listenSoon()
    }

    /// «Прекъсни»: enough of the answer.
    func interrupt() { speaker.stop() }

    /// The whole of what was said, and only that: «край на жътвата» is a question.
    nonisolated static func isFarewell(_ heard: String) -> Bool {
        let words = heard.lowercased().filter { $0.isLetter || $0 == " " }.trimmingCharacters(in: .whitespaces)
        return ["край", "стоп", "спри", "това е", "това е всичко", "край на разговора", "благодаря", "благодаря това е"].contains(words)
    }

    /// What is said of an answer here: its words, and then what it prepared, read
    /// from the draft itself and not from the model's account of it.
    static func words(_ aloud: String?, prepared: [AssistantProposal]) -> String? {
        let forms = prepared.map { proposal -> String in
            guard OneTap(proposal) != nil else { return VoiceText.formIsReady }
            let title = OneTapWords.title[proposal.kind] ?? ""
            let facts = OneTapWords.facts(proposal).map { "\($0.name): \($0.value)." }
            return SpokenAnswer.said(([title + "."] + facts + [VoiceText.tapToSave]).joined(separator: " "))
        }
        // «Формата е готова» once, however many there are.
        let said = forms.reduce(into: [String]()) { if $0.last != $1 { $0.append($1) } }
        return ([aloud].compactMap(\.self) + said).joined(separator: "\n").recorded
    }
}
