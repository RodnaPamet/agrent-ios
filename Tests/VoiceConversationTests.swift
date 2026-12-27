import XCTest
@testable import Agrent

/// The hands-free conversation (#913). Nothing records, sends or plays: the
/// microphone, the server and the agreement are stand-ins.
@MainActor
final class VoiceConversationTests: XCTestCase {

    // MARK: - When somebody has finished speaking

    /// Runs a course of loudness, 80 ms at a time, and says when it ended.
    private func hears(_ course: [(seconds: Double, level: Float)]) -> (verdict: SpeechEnd.Verdict, at: Double) {
        var end = SpeechEnd(), time = 0.0
        for part in course {
            let until = time + part.seconds
            while time < until {
                time += 0.08
                let verdict = end.hear(part.level, at: time)
                if verdict != .listening { return (verdict, time) }
            }
        }
        return (.listening, time)
    }

    func testItEndsAfterTheQuietAndNotInAPause() {
        let sentence: [(Double, Float)] = [(0.6, -48), (1.5, -18), (1.1, -47), (1.2, -20), (3, -48)]
        let heard = hears(sentence)
        XCTAssertEqual(heard.verdict, .finished)
        XCTAssertEqual(heard.at, 4.4 + SpeechEnd.pause, accuracy: 0.3, "a second's pause inside a sentence is not its end")
    }

    /// In a cab the engine stays loud under the voice and after it.
    func testAnEngineIsNotAVoiceAndDoesNotHideItsEnd() {
        let cab = hears([(1, -24), (2, -10), (3, -24)])
        XCTAssertEqual(cab.verdict, .finished)
        XCTAssertEqual(cab.at, 3 + SpeechEnd.pause, accuracy: 0.4)
        XCTAssertEqual(hears([(12, -24)]).verdict, .nobody, "an engine alone says nothing")
    }

    func testNobodyIsSaidInTimeAndADoorIsNotAWord() {
        let nobody = hears([(12, -50)])
        XCTAssertEqual(nobody.verdict, .nobody)
        XCTAssertEqual(nobody.at, SpeechEnd.patience, accuracy: 0.2)
        XCTAssertEqual(hears([(2, -50), (0.16, -10), (10, -50)]).verdict, .nobody)
    }

    /// Someone who talks for long is not cut off: the gaps keep the floor down.
    func testALongSentenceIsHeardToItsEnd() {
        let words = (0..<30).flatMap { _ in [(seconds: 0.7, level: Float(-20)), (seconds: 0.2, level: Float(-45))] }
        XCTAssertEqual(hears([(0.4, -46)] + words).verdict, .listening)
    }

    // MARK: - The loop

    private final class Microphone: DictationRecorder {
        var state: VoiceNoteRecorder.State = .idle
        var elapsed: TimeInterval = 3
        var endedByItself: (() -> Void)?
        var onLevel: ((Float, TimeInterval) -> Void)?
        var comesTo: VoiceNoteRecorder.State = .recording
        var started = 0
        func start() async { state = comesTo; started += 1 }
        func stop() { if state == .recording { state = .recorded(durationMs: 3000) } }
        func sound() -> Data? { state == .idle ? nil : Data("sound".utf8) }
        func discard() { state = .idle }
        /// A word and the quiet after it.
        func says() {
            for step in 1...40 { onLevel?(step > 6 && step < 14 ? -12 : -50, Double(step) * 0.08) }
        }
    }

    private struct Scene {
        let microphone: Microphone
        let talk: VoiceConversation
        let speaker: AnswerSpeaker
        let awake: () -> [Bool]
    }

    private func scene(answers: [Result<VoiceAPI.Transcript, any Error>] = [], agreed: Bool = true) async -> Scene {
        let microphone = Microphone()
        var left = answers, awake: [Bool] = []
        let consent = VoiceConsent(
            read: { VoiceConsentState(required: !agreed, currentVersion: VoiceText.version, version: agreed ? VoiceText.version : nil) },
            write: { VoiceConsentState(required: !$0, currentVersion: VoiceText.version, version: VoiceText.version) })
        let dictation = VoiceDictation(
            recorder: microphone, consent: consent, available: { .init(available: true, reason: nil, speaks: true) },
            transcribe: { _ in try left.removeFirst().get() })
        await dictation.check(flagOn: true, mayManage: false)
        // Its sound never comes, so it «speaks» until it is stopped.
        let speaker = AnswerSpeaker { _ in try await Task.sleep(for: .seconds(60)); return Data() }
        speaker.offer(true)
        let talk = VoiceConversation(dictation: dictation, speaker: speaker, consent: consent, breath: .zero) { awake.append($0) }
        return Scene(microphone: microphone, talk: talk, speaker: speaker, awake: { awake })
    }

    private func said(_ text: String) -> Result<VoiceAPI.Transcript, any Error> { .success(.init(text: text, heard: true, message: nil)) }

    func testItListensAsksSpeaksAndListensAgain() async {
        let s = await scene(answers: [said("Колко карбамид имам?")])
        XCTAssertTrue(VoiceConversation.isOffered(dictation: s.talk.dictation, voiceOver: false))
        XCTAssertFalse(VoiceConversation.isOffered(dictation: s.talk.dictation, voiceOver: true))
        await s.talk.start()
        XCTAssertTrue(s.talk.on)
        XCTAssertEqual(s.talk.phase(answering: false), .listening)

        // The person stops talking, and nobody presses anything.
        s.microphone.says()
        await s.talk.dictation.settled()
        XCTAssertTrue(s.talk.isQuestion(try! XCTUnwrap(s.talk.dictation.takeHeard())))
        XCTAssertEqual(s.talk.phase(answering: true), .thinking)

        s.talk.answered("Имате 250 килограма.", turn: UUID())
        XCTAssertEqual(s.talk.phase(answering: false), .speaking)
        s.talk.interrupt()
        s.talk.stoppedSpeaking()
        await s.talk.settled()
        XCTAssertEqual(s.microphone.started, 2)
        XCTAssertEqual(s.talk.phase(answering: false), .listening)
        s.talk.end()
        XCTAssertFalse(s.talk.on)
        XCTAssertEqual(s.microphone.state, .idle, "the ear is not left open")
        XCTAssertNil(s.talk.ended, "the person knows why")
        XCTAssertEqual(s.awake(), [true, false])
    }

    func testTheWordThatEndsItIsNotAQuestion() async {
        for word in ["Край.", "стоп", "Благодаря!", "Това е всичко."] { XCTAssertTrue(VoiceConversation.isFarewell(word), word) }
        for question in ["Край на жътвата кога е?", "Спри поливането на Юг 1", "Благодаря, а утре?"] {
            XCTAssertFalse(VoiceConversation.isFarewell(question), question)
        }
        let s = await scene()
        await s.talk.start()
        XCTAssertFalse(s.talk.isQuestion("Край"))
        XCTAssertFalse(s.talk.on)
        XCTAssertTrue(s.talk.isQuestion("Край"), "said into the field by hand it is only a word")
    }

    func testSilenceEndsItAndSendsNothing() async {
        let s = await scene()
        await s.talk.start()
        for step in 1...130 { s.microphone.onLevel?(-50, Double(step) * 0.08) }
        XCTAssertFalse(s.talk.on)
        XCTAssertEqual(s.talk.ended, VoiceText.endedInSilence)
        XCTAssertEqual(s.talk.dictation.phase, .idle)
    }

    /// Noise that was no words is asked again once, and not for ever.
    func testWordsNotHeardAreAskedForOnceMore() async {
        let nothing: Result<VoiceAPI.Transcript, any Error> = .success(.init(text: "", heard: false, message: "Не ви чух. Кажете го пак."))
        let s = await scene(answers: [nothing, nothing])
        await s.talk.start()
        for round in 1...2 {
            s.microphone.says()
            await s.talk.dictation.settled()
            s.talk.dictationFailed(s.talk.dictation.phase)
            await s.talk.settled()
            XCTAssertEqual(s.talk.on, round == 1, "\(round)")
        }
        XCTAssertEqual(s.microphone.started, 2)
    }

    /// A lost signal ends it and keeps what was said, to be sent again.
    func testALostSignalKeepsTheWords() async {
        let s = await scene(answers: [.failure(URLError(.notConnectedToInternet))])
        await s.talk.start()
        s.microphone.says()
        await s.talk.dictation.settled()
        s.talk.dictationFailed(s.talk.dictation.phase)
        XCTAssertFalse(s.talk.on)
        guard case .failed(_, again: true) = s.talk.dictation.phase else { return XCTFail("the words are gone") }
        XCTAssertNotNil(s.microphone.sound())
    }

    func testAnswerlessAndVoicelessEndItWithAReason() async {
        var s = await scene()
        await s.talk.start()
        s.talk.answered(nil, turn: UUID())
        XCTAssertEqual(s.talk.ended, VoiceText.endedWithoutAnswer)
        s = await scene()
        await s.talk.start()
        s.speaker.offer(false)
        s.talk.answered("Имате 250 килограма.", turn: UUID())
        XCTAssertEqual(s.talk.ended, VoiceText.endedWithoutVoice)
    }

    /// Asked for before the first word, never recorded without it.
    func testTheAgreementComesFirst() async {
        let s = await scene(agreed: false)
        await s.talk.start()
        XCTAssertTrue(s.talk.asking)
        XCTAssertFalse(s.talk.on)
        XCTAssertEqual(s.microphone.started, 0)
    }

    func testWithoutAMicrophoneThereIsNoConversation() async {
        let s = await scene()
        s.microphone.comesTo = .denied
        await s.talk.start()
        XCTAssertFalse(s.talk.on)
        XCTAssertEqual(s.awake(), [true, false])
    }

    /// What will be saved is said from the draft, and that saving is a tap.
    func testAPreparedTaskIsReadBackFromItself() throws {
        let json = #"{"kind":"task","draft":{"title":"Оран на Юг 1","farmTaskType":"TILLAGE","dueOn":"2026-12-30","chosenParcels":[{"id":"p1","label":"Юг 1"}]}}"#
        let proposal = try APIClientTestDecoder.decode(AssistantProposal.self, from: json)
        let words = try XCTUnwrap(VoiceConversation.words("Подготвих задачата.", prepared: [proposal]))
        for said in ["Подготвих задачата.", "Нова задача.", "Какво: Оран на Юг 1.", "Срок: 30 декември 2026", SpokenAnswer.said(VoiceText.tapToSave)] {
            XCTAssertTrue(words.contains(said), "\(said) is not in: \(words)")
        }
        XCTAssertNil(VoiceConversation.words(nil, prepared: []))
    }
}
