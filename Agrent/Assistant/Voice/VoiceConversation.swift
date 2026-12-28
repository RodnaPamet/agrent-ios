import AVFoundation
import Observation
import UIKit

/// «Разговор» (#913; owner, 2026-12-27: build it): the microphone opens by itself
/// after each answer, so a person with their hands full only talks.
///
/// Started by a tap each time, only while the app is on the screen, and ended by
/// a tap, by «край», by nine seconds of silence, by a call, by lost headphones,
/// by an error, or by a form over it. It never says why less than it knows.
/// Saving is by tap, as everywhere.
///
/// A page an answer opens closes the chat, and the conversation goes on over it
/// (`ConversationStrip`): the farm's one is held beside its questions, in
/// `MainTabView`, and `ConversationDriver` moves it on wherever the person is.
/// Where no sign of it can be seen, it ends: nobody is listened to unawares.
///
/// It listens after the answer, not during: the phone would hear itself. «Прекъсни»
/// stops the answer and listens at once.
///
/// ── Beside VoiceOver ──
///
/// VoiceOver talks through the same loudspeaker, and iOS does not say when it
/// is talking: only that it moved, and when an announcement ended. So the
/// microphone opens once what it moved to must have been read, after a short
/// tone in place of a spoken «Слушам». If it moves while the microphone is open,
/// what was recorded may be VoiceOver's own words: that is thrown away, never
/// sent, and the person says when to listen again.
@MainActor
@Observable
final class VoiceConversation {
    enum Phase: Equatable {
        case listening, thinking, speaking
        /// Between the answer and the microphone.
        case soon
        /// VoiceOver spoke into it: closed until the person asks.
        case waiting
    }

    private(set) var on = false
    /// Why the last one ended, when it was not the person's own doing.
    private(set) var ended: String?
    /// The agreement to the AI voice stands before the first one.
    var asking = false
    /// It goes on over a page: the chat has closed for it.
    private(set) var outside = false
    /// The chat is up, whatever covers it.
    private(set) var chatIsUp = false
    /// The page the chat was opened from, for the questions asked in it.
    @ObservationIgnored private(set) var context: AssistantPageContext?
    /// Waits for the person's word before it listens again.
    private(set) var waitsForPerson = false

    let dictation: VoiceDictation
    @ObservationIgnored private let speaker: AnswerSpeaker
    @ObservationIgnored private let consent: VoiceConsent
    @ObservationIgnored private let breath: Duration
    @ObservationIgnored private let keepsAwake: @MainActor (Bool) -> Void
    @ObservationIgnored private let voiceOver: @MainActor () -> Bool
    @ObservationIgnored private let tone: @MainActor (ListeningTone) async -> Void
    /// Gives the phone's sound back: music the microphone stopped goes on.
    @ObservationIgnored private let release: @MainActor () -> Void
    /// Until when VoiceOver is taken to be talking.
    @ObservationIgnored private var voiceOverUntil = Date.distantPast
    /// The microphone is on its way to being open.
    @ObservationIgnored private var opening = false
    /// Moves with every opening and closing, so one overtaken does nothing.
    @ObservationIgnored private var ear = 0
    /// The microphone it waits to be asked for: not for ever.
    @ObservationIgnored private var givingUp: Task<Void, Never>?
    /// What shows the person the state of it, wherever it is drawn.
    @ObservationIgnored let signs = NSHashTable<UIView>.weakObjects()
    /// Recordings in a row in which the server heard no words.
    @ObservationIgnored private var unheard = 0
    @ObservationIgnored private var watch: Watch?
    @ObservationIgnored private var next: Task<Void, Never>?

    init(dictation: VoiceDictation? = nil, speaker: AnswerSpeaker? = nil, consent: VoiceConsent? = nil,
         breath: Duration = .milliseconds(300),
         voiceOver: @escaping @MainActor () -> Bool = { UIAccessibility.isVoiceOverRunning },
         tone: @escaping @MainActor (ListeningTone) async -> Void = { await $0.play() },
         release: @escaping @MainActor () -> Void = {
             try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
         },
         keepsAwake: @escaping @MainActor (Bool) -> Void = { UIApplication.shared.isIdleTimerDisabled = $0 }) {
        let dictation = dictation ?? VoiceDictation()
        self.dictation = dictation
        self.speaker = speaker ?? .shared
        self.consent = consent ?? .shared
        self.breath = breath
        self.keepsAwake = keepsAwake
        self.voiceOver = voiceOver
        self.tone = tone
        self.release = release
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
            center.addObserver(forName: VoiceNoteRecorder.begins, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.end(VoiceText.endedByVoiceNote) }
            },
            // The person's own doing, so no reason is given.
            center.addObserver(forName: VoiceConsent.withdrawn, object: self.consent, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.end() }
            },
            center.addObserver(forName: UIAccessibility.elementFocusedNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.voiceOverMoved() }
            },
            // Somebody else's announcement («Записано»), or VoiceOver itself coming on.
            center.addObserver(forName: UIAccessibility.announcementDidFinishNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.voiceOverSpoke(characters: 0, moved: false) }
            },
            center.addObserver(forName: UIAccessibility.voiceOverStatusDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.voiceOverSpoke(characters: nil, moved: false) }
            },
        ])
    }

    /// Stops watching when the conversation goes.
    private final class Watch {
        private let tokens: [NSObjectProtocol]
        init(_ tokens: [NSObjectProtocol]) { self.tokens = tokens }
        deinit { for token in tokens { NotificationCenter.default.removeObserver(token) } }
    }

    /// Where it can be: both the ear and the voice.
    static func isOffered(dictation: VoiceDictation) -> Bool {
        dictation.offered && !dictation.farmIsOff && dictation.speaks
    }

    func phase(answering: Bool) -> Phase {
        // First: an open microphone is never called anything else.
        if dictation.phase == .recording { return .listening }
        if speaker.speaking != nil { return .speaking }
        if waitsForPerson { return .waiting }
        return answering || dictation.phase == .working ? .thinking : .soon
    }

    /// Asked for from outside the chat (`ConversationCall`). There is no button
    /// here to be missing, so what stands in the way is said.
    func startForCall() async {
        guard !on else { return }
        guard Self.isOffered(dictation: dictation) else {
            ended = VoiceText.noConversation
            return
        }
        await start()
    }

    /// The person's tap.
    func start() async {
        guard !on else { return }
        ended = nil
        let asked = ear
        await consent.refreshIfUnknown()
        // The chat was closed while the server was asked, or it was pressed twice.
        guard !on, asked == ear else { return }
        guard consent.givenToVoice else { asking = true; return }
        on = true
        unheard = 0
        keepsAwake(true)
        speaker.stop()
        if voiceOver() {
            // It is about to say where the tap has taken it.
            voiceOverUntil = max(voiceOverUntil, Date().addingTimeInterval(Self.afterATap))
            listenSoon()
        } else {
            await listen()
        }
    }

    func end(_ why: String? = nil) {
        guard on else { return }
        shut()
        ended = why
        dictation.cancel()
        speaker.stop()
        // After both: a session in use is not let go.
        release()
    }

    /// The app was left, or its farm: a recording that could not be sent goes
    /// too. The chat that would send it may never be opened again.
    func stopForGood() {
        end()
        dictation.cancel()
    }

    private func shut() {
        on = false
        next?.cancel()
        next = nil
        givingUp?.cancel()
        givingUp = nil
        waitsForPerson = false
        opening = false
        ear += 1
        keepsAwake(false)
    }

    /// Only words that were being said are lost with it.
    private func endForACall() { end(dictation.busy ? VoiceText.endedByCallMidWord : VoiceText.endedByCall) }

    /// A form went up over the conversation. The answer is heard to its end
    /// there, and nothing listens after it.
    func leave(_ why: String? = nil) {
        guard on else { return }
        shut()
        ended = why
        dictation.cancel()
        if speaker.speaking == nil { release() }
    }

    /// The server has answered whether the voice is on, or could not be asked:
    /// then nothing has changed (`VoiceDictation.check`).
    func voiceChecked() {
        if on, !Self.isOffered(dictation: dictation) { end(VoiceText.endedSwitchedOff) }
    }

    /// Another question, or the chat was reopened: it is old news.
    func forgetWhy() { ended = nil }

    // MARK: - Where it is

    func chatOpened(from page: AssistantPageContext?) {
        chatIsUp = true
        outside = false
        context = page
    }

    /// Closed: over the page it opened the conversation goes on, and nowhere else.
    func chatClosed(forPage: Bool) {
        // One about to start is not started with nothing to show it.
        if !on { ear += 1 }
        chatIsUp = false
        outside = forPage && on
        if !forPage { end() }
    }

    /// The answer prepared something, and what is said of it («докоснете „Запази“»)
    /// is true only in the chat, which is closed.
    func needsChat(_ store: AssistantStore) -> Bool { on && !chatIsUp && store.hasPrepared }

    /// Why it ended, or why what was said was not sent, for the strip.
    var trouble: String? { on ? nil : ended ?? dictation.trouble }

    var showsOutside: Bool { outside && (on || trouble != nil) }

    /// The reason was read. What could not be sent is still in the chat.
    func putAway() {
        outside = false
        ended = nil
    }

    /// Whatever hides the strip ends the conversation: the microphone is never
    /// open where nothing shows it.
    func endUnseen() {
        if isWatched { end(VoiceText.endedUnseen) }
    }

    /// Something stands over the sign itself. In the chat too: a cover nobody
    /// told it of, under which an answer being read is still heard to its end.
    func endCovered() {
        if isWatched { endUnseen() } else { leave(VoiceText.endedUnseen) }
    }

    /// Its sign is the strip's, not the chat's.
    var isWatched: Bool { on && (outside || !chatIsUp) }

    // MARK: - Listening

    private func listen() async {
        // Read aloud now: the end of that listens.
        guard on, !opening, !dictation.busy, speaker.speaking == nil else { return }
        waitsForPerson = false
        givingUp?.cancel()
        ear += 1
        let mine = ear
        opening = true
        defer { if mine == ear { opening = false } }
        if voiceOver() {
            await tone(.opened)
            guard on, mine == ear, !Task.isCancelled else { return }
        }
        await dictation.speak(untilQuiet: true)
        guard on, mine == ear, dictation.phase != .recording else { return }
        // Refused by the phone, or something stands in the way: said there, so
        // nothing of it is cleared here.
        shut()
        release()
        if outside, dictation.trouble == nil { ended = VoiceText.noConversation }
    }

    private func listenSoon() {
        next?.cancel()
        givingUp?.cancel()
        waitsForPerson = false
        next = Task { [weak self, breath] in
            try? await Task.sleep(for: breath)
            while !Task.isCancelled, let left = self?.voiceOverStillTalks() {
                guard left <= Self.longestWait else { self?.waitForPerson(); return }
                try? await Task.sleep(for: .seconds(left))
            }
            guard !Task.isCancelled else { return }
            await self?.listen()
        }
    }

    /// The one large button, and VoiceOver's two-finger double tap: what the
    /// person can do now.
    func act() {
        switch phase(answering: false) {
        case .listening: dictation.finish()
        case .speaking: interrupt()
        case .waiting: if on { listenSoon() }
        case .thinking, .soon: break
        }
    }

    // MARK: - VoiceOver

    /// The bar replaces the button that was tapped, and VoiceOver says so.
    static let afterATap: TimeInterval = 1.5
    /// More than this is a page being read: the person says when it is over.
    static let longestWait: TimeInterval = 10
    /// As long as the Action button's press stands (`ConversationCall`).
    static let patience: Duration = .seconds(60)

    /// How long VoiceOver takes over so many letters, at a slow speed. Unknown is
    /// taken for a sentence.
    nonisolated static func reading(_ characters: Int?) -> TimeInterval { 2 + Double(characters ?? 60) / 8 }

    private func voiceOverStillTalks() -> TimeInterval? {
        let left = voiceOverUntil.timeIntervalSinceNow
        return voiceOver() && left > 0 ? left : nil
    }

    private func voiceOverMoved() {
        guard on, voiceOver() else { return }
        let element = UIAccessibility.focusedElement(using: .notificationVoiceOver) as? NSObject
        let words = [element?.accessibilityLabel, element?.accessibilityValue, element?.accessibilityHint].compactMap(\.self)
        voiceOverSpoke(characters: words.isEmpty ? nil : words.reduce(0) { $0 + $1.count })
    }

    /// `moved`: what it was reading before is cut off. An announcement's end can
    /// arrive in the middle of a longer reading, and does not shorten that.
    func voiceOverSpoke(characters: Int?, moved: Bool = true) {
        guard on, voiceOver() else { return }
        let until = Date().addingTimeInterval(Self.reading(characters))
        voiceOverUntil = moved ? until : max(voiceOverUntil, until)
        guard opening || dictation.phase == .recording else { return }
        waitForPerson()
        // They may be talking to it: heard, where the words on the screen are not.
        Task { [tone] in await tone(.closed) }
    }

    private func waitForPerson() {
        next?.cancel()
        ear += 1
        opening = false
        waitsForPerson = true
        dictation.cancel()
        givingUp?.cancel()
        givingUp = Task { [weak self] in
            try? await Task.sleep(for: Self.patience)
            guard !Task.isCancelled else { return }
            self?.end(VoiceText.endedInSilence)
        }
    }

    // MARK: - What moves it on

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

    /// What was heard is asked at once, from the page the person is on. Words begun
    /// by hand in the field stay there.
    func ask(_ store: AssistantStore, from page: AssistantPageContext?) {
        guard on, let words = dictation.takeHeard() else { return }
        _ = dictation.takeDictated()
        guard isQuestion(words) else { return }
        guard !store.asking, store.otherFarm == nil else {
            // It would not be taken now. Not a word is lost for that.
            store.keep(spoken: words)
            return end(VoiceText.endedWithWordsKept)
        }
        store.send(spoken: words, context: page)
    }

    /// The answer to it, with what it prepared.
    func answerCame(_ store: AssistantStore) {
        // An older question's, over what is being said now: it is on the screen.
        guard on, !dictation.busy, !opening else { return }
        guard let turn = store.turns.last else { return end() }
        answered(Self.words(turn.aloud, prepared: turn.prepared.map(\.proposal)), turn: turn.id)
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
            shut()
            speaker.stop()
        case .idle, .recording, .working: break
        }
    }

    /// The answer is whole. Without words there is nothing to go on from, and the
    /// screen says why.
    func answered(_ words: String?, turn: UUID) {
        guard on else { return }
        guard let words, !words.isEmpty else { return end(VoiceText.endedWithoutAnswer) }
        givingUp?.cancel()
        waitsForPerson = false
        speaker.speak(words, for: turn)
        if speaker.speaking == nil { end(VoiceText.endedWithoutVoice) }
    }

    /// «Прочети на глас» was pressed while it listened. The microphone would take
    /// the answer for a question: what it has is thrown away, and the end of the
    /// reading listens again.
    func startedSpeaking() {
        guard on, opening || dictation.phase == .recording else { return }
        next?.cancel()
        ear += 1
        opening = false
        dictation.cancel()
    }

    func stoppedSpeaking() {
        guard on, !dictation.busy, !opening else { return }
        if speaker.failure != nil { return end(VoiceText.endedWithoutVoice) }
        // The words of its state have just changed, and may be read.
        if voiceOver() { voiceOverUntil = max(voiceOverUntil, Date().addingTimeInterval(Self.reading(0))) }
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
