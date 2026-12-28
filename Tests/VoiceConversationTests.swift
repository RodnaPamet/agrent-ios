import AVFoundation
import SwiftUI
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
        let consent: VoiceConsent
        let awake: () -> [Bool]
        let released: () -> Int
    }

    private func scene(answers: [Result<VoiceAPI.Transcript, any Error>] = [], agreed: Bool = true, voiceOver: Bool = false,
                       available: @escaping @MainActor () async throws -> VoiceAPI.Availability = {
                           .init(available: true, reason: nil, speaks: true)
                       },
                       tone: @escaping @MainActor (ListeningTone) async -> Void = { _ in }) async -> Scene {
        let microphone = Microphone()
        var left = answers, awake: [Bool] = [], released = 0
        let consent = VoiceConsent(
            read: { VoiceConsentState(required: !agreed, currentVersion: VoiceText.version, version: agreed ? VoiceText.version : nil) },
            write: { VoiceConsentState(required: !$0, currentVersion: VoiceText.version, version: VoiceText.version) })
        let dictation = VoiceDictation(
            recorder: microphone, consent: consent, available: available,
            transcribe: { _ in try left.removeFirst().get() })
        await dictation.check(flagOn: true, mayManage: false)
        // Its sound never comes, so it «speaks» until it is stopped.
        let speaker = AnswerSpeaker { _ in try await Task.sleep(for: .seconds(60)); return Data() }
        speaker.offer(true)
        let talk = VoiceConversation(dictation: dictation, speaker: speaker, consent: consent, breath: .zero,
                                     voiceOver: { voiceOver }, tone: tone, release: { released += 1 }) { awake.append($0) }
        return Scene(microphone: microphone, talk: talk, speaker: speaker, consent: consent, awake: { awake }, released: { released })
    }

    private func said(_ text: String) -> Result<VoiceAPI.Transcript, any Error> { .success(.init(text: text, heard: true, message: nil)) }

    func testItListensAsksSpeaksAndListensAgain() async {
        let s = await scene(answers: [said("Колко карбамид имам?")])
        XCTAssertTrue(VoiceConversation.isOffered(dictation: s.talk.dictation))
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
        XCTAssertEqual(s.talk.dictation.trouble, VoiceText.denied, "the chat says why")
    }

    // MARK: - Over a page

    private func answering(_ text: String, preparing proposal: AssistantProposal? = nil,
                           opening page: AssistantScreenTarget? = nil, after wait: Duration = .zero) -> AssistantStore {
        AssistantStore(ask: { _ in
            try await Task.sleep(for: wait)
            return AsyncThrowingStream { stream in
                stream.yield(.answer(text: text, links: [], proposal: proposal, promotions: [], documents: [], open: page, choices: [], proposals: []))
                stream.yield(.done(truncatedAny: false, partialAny: false))
                stream.finish()
            }
        }, keepAlive: AssistantKeepAlive(application: nil))
    }

    /// The page an answer opens closes the chat, and the next question is asked
    /// and answered over it.
    func testItGoesOnOverThePageAnAnswerOpened() async throws {
        let s = await scene(answers: [said("Колко карбамид имам?")])
        let store = answering("Имате 250 килограма.")
        s.talk.chatOpened(from: .surface(.journal))
        await s.talk.start()
        XCTAssertFalse(s.talk.showsOutside, "the chat has its own bar")
        s.talk.chatClosed(forPage: true)
        XCTAssertTrue(s.talk.on)
        XCTAssertTrue(s.talk.showsOutside)
        XCTAssertEqual(s.microphone.state, .recording)

        s.microphone.says()
        await s.talk.dictation.settled()
        s.talk.ask(store, from: .surface(.inventory))
        XCTAssertEqual(store.turns.last?.question, "Колко карбамид имам?", "what was said is in the chat")
        XCTAssertFalse(s.talk.dictation.dictated)
        await store.settled()
        s.talk.answerCame(store)
        XCTAssertEqual(s.talk.phase(answering: false), .speaking)

        // Back in the chat it is the same conversation.
        s.talk.chatOpened(from: nil)
        XCTAssertTrue(s.talk.on)
        XCTAssertFalse(s.talk.showsOutside)
        s.talk.chatClosed(forPage: false)
        XCTAssertFalse(s.talk.on, "put away by the person")
        XCTAssertEqual(s.microphone.state, .idle)
    }

    private func task() throws -> AssistantProposal {
        let json = #"{"kind":"task","draft":{"title":"Оран на Юг 1","farmTaskType":"TILLAGE","dueOn":"2026-12-30","chosenParcels":[{"id":"p1","label":"Юг 1"}]}}"#
        return try APIClientTestDecoder.decode(AssistantProposal.self, from: json)
    }

    /// Hosted, for what the views themselves do. The caller hides the window.
    private func host(_ view: some View) throws -> UIWindow {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = UIHostingController(rootView: view)
        window.makeKeyAndVisible()
        window.layoutIfNeeded()
        return window
    }

    private func eventually(_ what: String, _ holds: () -> Bool) async {
        for _ in 0..<60 where !holds() { try? await Task.sleep(for: .milliseconds(50)) }
        XCTAssertTrue(holds(), what)
    }

    /// Over a page the voice says «докоснете „Запази“», and that is in the chat.
    func testWhatWasPreparedOverAPageBringsTheChatBack() async throws {
        let proposal = try task()
        for prepares in [true, false] {
            let s = await scene()
            let store = answering("Подготвих задачата.", preparing: prepares ? proposal : nil, after: .milliseconds(200))
            var shown = 0
            s.talk.chatOpened(from: nil)
            await s.talk.start()
            s.talk.chatClosed(forPage: true)
            // Its question has been heard, and the microphone is closed.
            s.talk.dictation.cancel()
            // With its strip: a conversation that cannot be seen ends.
            let strip = ConversationStrip(conversation: s.talk, answering: false, open: {})
            let window = try host(strip.modifier(ConversationDriver(
                conversation: s.talk, store: store, page: { nil }, showChat: { shown += 1 })))
            await eventually("the strip is on the screen") { s.talk.isSeen }
            store.send(spoken: "Задача за оран на Юг 1", context: nil)
            await eventually("the answer is said") { s.talk.phase(answering: store.asking) == .speaking }
            XCTAssertEqual(shown, prepares ? 1 : 0)
            XCTAssertTrue(s.talk.on, "it goes on in the chat")
            window.isHidden = true
            s.talk.chatOpened(from: nil)
            XCTAssertFalse(s.talk.needsChat(store), "it is there")
            s.talk.end()
        }
    }

    @MainActor
    @Observable
    final class Stage { var phase = ScenePhase.active }

    private struct OnStage<Content: View>: View {
        let stage: Stage
        let content: Content
        var body: some View { content.environment(\.scenePhase, stage.phase) }
    }

    /// What could not be sent is not left on the phone, the strip put away or not.
    func testLeavingTheAppOrTheFarmThrowsAwayWhatWasNotSent() async throws {
        for leavesTheApp in [true, false] {
            let s = await scene(answers: [.failure(URLError(.notConnectedToInternet))])
            await s.talk.start()
            s.talk.chatClosed(forPage: true)
            s.microphone.says()
            await s.talk.dictation.settled()
            s.talk.dictationFailed(s.talk.dictation.phase)
            s.talk.putAway()
            XCTAssertNotNil(s.microphone.sound(), "positive control")
            if leavesTheApp {
                let stage = Stage()
                let driver = ConversationDriver(conversation: s.talk, store: answering("Нищо."), page: { nil })
                let window = try host(OnStage(stage: stage, content: Color.clear.modifier(driver)))
                stage.phase = .background
                await eventually("the recording is gone") { s.microphone.sound() == nil }
                window.isHidden = true
            } else {
                s.talk.stopForGood()
                XCTAssertNil(s.microphone.sound())
            }
        }
    }

    /// «Прочети на глас» while it listens: nothing said over it is a question.
    func testReadingAloudClosesTheMicrophone() async {
        let s = await scene()
        await s.talk.start()
        s.speaker.speak("Имате 250 килограма.", for: UUID())
        XCTAssertEqual(s.talk.phase(answering: false), .listening, "an open microphone is never called speaking")
        s.talk.startedSpeaking()
        XCTAssertEqual(s.microphone.state, .idle)
        XCTAssertNil(s.talk.dictation.heard)
        XCTAssertEqual(s.talk.phase(answering: false), .speaking)
        s.speaker.stop()
        s.talk.stoppedSpeaking()
        await s.talk.settled()
        XCTAssertEqual(s.microphone.started, 2, "and then it listens again")
        s.talk.end()
    }

    /// In the chat as well: a document over it, or anything nobody listed.
    func testACoverOverTheChatEndsIt() async throws {
        let s = await scene()
        s.talk.chatOpened(from: nil)
        await s.talk.start()
        let bar = ConversationBar(conversation: s.talk, answering: false)
        let window = try host(bar.modifier(ConversationDriver(
            conversation: s.talk, store: answering("Нищо."), page: { nil })))
        defer { window.isHidden = true }
        await eventually("the bar is on the screen") { s.talk.isSeen }
        try await Task.sleep(for: .seconds(2))
        XCTAssertTrue(s.talk.on, "seen, it goes on")
        window.rootViewController?.present(UIViewController(), animated: false)
        await eventually("nobody sees that it listens") { !s.talk.on }
        XCTAssertEqual(s.microphone.state, .idle)
        XCTAssertEqual(s.talk.ended, VoiceText.endedUnseen)
        window.rootViewController?.dismiss(animated: false)
    }

    /// The strip, drawn: it is there to be seen, and hidden by a sheet it is not.
    func testTheStripIsSeenUntilSomethingCoversIt() async throws {
        let s = await scene()
        await s.talk.start()
        s.talk.chatClosed(forPage: true)
        XCTAssertFalse(s.talk.isSeen, "not drawn yet")
        let window = try host(VStack {
            Spacer()
            ConversationStrip(conversation: s.talk, answering: false, open: {})
        })
        defer { window.isHidden = true }
        await eventually("the strip is on the screen") { s.talk.isSeen }
        let strip = try XCTUnwrap(s.talk.signs.allObjects.first)
        XCTAssertGreaterThanOrEqual(strip.bounds.height, 56, "large enough for a glove")
        XCTAssertLessThanOrEqual(strip.bounds.width, window.bounds.width)

        window.rootViewController?.present(UIViewController(), animated: false)
        await eventually("a sheet hides it") { !s.talk.isSeen }
        s.talk.endUnseen()
        XCTAssertEqual(s.talk.trouble, VoiceText.endedUnseen)
        window.rootViewController?.dismiss(animated: false)
    }

    /// Where an answer's page opens with the chat closed.
    func testThePageAnAnswerOpensWithTheChatClosed() async throws {
        func opened(_ target: AssistantScreenTarget, preparing: AssistantProposal? = nil) async -> (AppRouter, AssistantStore) {
            let router = AppRouter(bar: [.dashboard, .journal], presented: { 0 }, later: { _ in })
            let store = answering("Ето.", preparing: preparing, opening: target)
            store.send(spoken: "Отвори го", context: nil)
            await store.settled()
            XCTAssertEqual(store.pageToOpen, target)
            router.openFromConversation(target, store: store, farm: "test-farm")
            return (router, store)
        }
        let diary = AssistantScreenTarget(destination: .diary, label: "Отвори Дневник", mode: .now)
        var (router, store) = await opened(diary)
        XCTAssertEqual(router.tab, .journal)
        XCTAssertNil(router.fileSheet)
        XCTAssertNil(store.pageToOpen, "once")
        XCTAssertTrue(store.isAway)

        // The website's and an expense open over the chat, which opens them itself.
        for target in [AssistantScreenTarget(destination: nil, label: "Отвори Аренда", mode: .now, web: "/rent"),
                       AssistantScreenTarget(destination: .cost, label: "Отвори разход", id: "c1", mode: .now)] {
            (router, store) = await opened(target)
            XCTAssertEqual(router.fileSheet?.page, router.pageInSight, "the next question is asked from there")
            XCTAssertNotNil(router.fileSheet?.page, target.label)
            XCTAssertEqual(store.pageToOpen, target)
            XCTAssertEqual(router.tab, .dashboard)
        }

        // «Борса» is not on this person's bar.
        (router, store) = await opened(AssistantScreenTarget(destination: .exchange, label: "Отвори Борса", mode: .now))
        XCTAssertEqual(router.tab, .dashboard)
        XCTAssertNil(store.pageToOpen)

        // The card is in the chat: nothing leads away from it.
        (router, store) = await opened(diary, preparing: try task())
        XCTAssertEqual(router.tab, .dashboard)
        XCTAssertNil(store.pageToOpen)
        XCTAssertFalse(store.isAway)
    }

    /// Back in the chat on a weak signal: it goes on. The server's «no» ends it.
    func testOnlyTheServerTurnsARunningConversationOff() async {
        @MainActor
        final class Server {
            var answer: Result<VoiceAPI.Availability, any Error> = .success(.init(available: true, reason: nil, speaks: true))
        }
        let server = Server()
        let s = await scene(available: { try server.answer.get() })
        await s.talk.start()
        func check() async {
            await s.talk.dictation.check(flagOn: true, mayManage: false, talking: { s.talk.on })
            s.talk.voiceChecked()
        }
        server.answer = .failure(URLError(.timedOut))
        await check()
        XCTAssertTrue(s.talk.on)
        XCTAssertTrue(s.talk.dictation.speaks)
        XCTAssertEqual(s.microphone.state, .recording, "not a word is cut")

        server.answer = .success(.init(available: true, reason: nil, speaks: false))
        await check()
        XCTAssertFalse(s.talk.on)
        XCTAssertEqual(s.talk.ended, VoiceText.endedSwitchedOff)
        XCTAssertEqual(s.microphone.started, 1, "its end does not open the microphone")

        server.answer = .failure(URLError(.timedOut))
        await check()
        XCTAssertFalse(s.talk.dictation.offered, "with nobody talking, unknown is no microphone")
    }

    /// «Диктуване с глас» turned off in «Профил», over which it goes on.
    func testTakingTheAgreementBackEndsItAtOnce() async {
        let s = await scene()
        await s.talk.start()
        s.talk.chatClosed(forPage: true)
        await s.consent.set(false)
        XCTAssertFalse(s.talk.on)
        XCTAssertEqual(s.microphone.state, .idle)
        XCTAssertFalse(s.talk.showsOutside, "the person knows why")
    }

    /// Music the microphone stopped goes on, and an answer still being heard is not cut.
    func testThePhonesSoundIsGivenBack() async {
        var s = await scene()
        await s.talk.start()
        XCTAssertEqual(s.released(), 0)
        s.talk.end()
        XCTAssertEqual(s.released(), 1, "ended while it listened")

        s = await scene()
        await s.talk.start()
        s.talk.dictation.cancel()
        s.talk.answered("Имате 250 килограма.", turn: UUID())
        s.talk.leave()
        XCTAssertEqual(s.released(), 0, "the answer is heard to its end")
        XCTAssertNotNil(s.speaker.speaking)
        s.speaker.stop()
    }

    func testOneTapEndsItOverAPage() async {
        let s = await scene()
        await s.talk.start()
        s.talk.chatClosed(forPage: true)
        s.talk.end()
        XCTAssertFalse(s.talk.showsOutside)
        XCTAssertEqual(s.microphone.state, .idle)
    }

    /// Never listened to where nothing shows it.
    func testHiddenByAFormOrTheKeyboardItEndsAndSaysSo() async {
        let s = await scene()
        s.talk.chatOpened(from: nil)
        await s.talk.start()
        s.talk.endUnseen()
        XCTAssertTrue(s.talk.on, "in the chat its bar stands over the keyboard")
        s.talk.chatClosed(forPage: true)
        s.talk.endUnseen()
        XCTAssertFalse(s.talk.on)
        XCTAssertEqual(s.microphone.state, .idle)
        XCTAssertEqual(s.talk.trouble, VoiceText.endedUnseen)
        XCTAssertTrue(s.talk.showsOutside, "the reason stands where the strip was")
        s.talk.putAway()
        XCTAssertFalse(s.talk.showsOutside)
    }

    /// Over a page a lost signal is said there, and the words are kept.
    func testALostSignalOverAPageIsSaidThere() async {
        let s = await scene(answers: [.failure(URLError(.notConnectedToInternet))])
        await s.talk.start()
        s.talk.chatClosed(forPage: true)
        s.microphone.says()
        await s.talk.dictation.settled()
        s.talk.dictationFailed(s.talk.dictation.phase)
        XCTAssertTrue(s.talk.showsOutside)
        XCTAssertNotNil(s.talk.trouble)
        s.talk.putAway()
        XCTAssertNotNil(s.microphone.sound(), "«Изпрати пак» is still in the chat")
    }

    func testAVoiceNoteEndsIt() async {
        let s = await scene()
        await s.talk.start()
        NotificationCenter.default.post(name: VoiceNoteRecorder.begins, object: nil)
        XCTAssertFalse(s.talk.on)
        XCTAssertEqual(s.talk.ended, VoiceText.endedByVoiceNote)
    }

    /// Words begun by hand are neither sent nor lost.
    func testWhatWasTypedStaysInTheField() async {
        let s = await scene(answers: [said("А утре?")])
        let store = answering("Нищо.")
        store.draft = "Купи"
        await s.talk.start()
        s.microphone.says()
        await s.talk.dictation.settled()
        s.talk.ask(store, from: nil)
        XCTAssertEqual(store.turns.last?.question, "А утре?")
        XCTAssertEqual(store.draft, "Купи")
        await store.settled()
    }

    // MARK: - Beside VoiceOver

    func testVoiceOverIsWaitedForAndATonePrecedesTheMicrophone() async {
        var order: [ListeningTone] = []
        let s = await scene(voiceOver: true, tone: { order.append($0) })
        await s.talk.start()
        XCTAssertEqual(s.microphone.started, 0, "VoiceOver is saying where the tap has taken it")
        XCTAssertEqual(s.talk.phase(answering: false), .soon)
        await s.talk.settled()
        XCTAssertEqual(order, [.opened])
        XCTAssertEqual(s.microphone.started, 1)
        s.talk.end()
    }

    /// What VoiceOver said into the microphone is never sent as the person's.
    func testWhatVoiceOverSaidIsThrownAway() async {
        let s = await scene(voiceOver: true)
        await s.talk.start()
        await s.talk.settled()
        XCTAssertEqual(s.talk.phase(answering: false), .listening)
        s.talk.voiceOverSpoke(characters: 0)
        XCTAssertTrue(s.talk.on)
        XCTAssertEqual(s.talk.phase(answering: false), .waiting)
        XCTAssertEqual(s.microphone.state, .idle, "the recording is gone")
        XCTAssertNil(s.talk.dictation.heard)
        // The person's word opens it again.
        s.talk.act()
        await s.talk.settled()
        XCTAssertEqual(s.microphone.started, 2)
        XCTAssertEqual(s.talk.phase(answering: false), .listening)
        s.talk.end()
    }

    /// A page being read is not waited out: nobody knows how long it is.
    func testALongReadingLeavesItToThePerson() async {
        let s = await scene(voiceOver: true)
        await s.talk.start()
        s.talk.voiceOverSpoke(characters: 900)
        await s.talk.settled()
        XCTAssertEqual(s.talk.phase(answering: false), .waiting)
        XCTAssertEqual(s.microphone.started, 0)
        s.talk.end()
        XCTAssertGreaterThan(VoiceConversation.reading(100), VoiceConversation.reading(10))
        XCTAssertEqual(VoiceConversation.reading(nil), VoiceConversation.reading(60))
    }

    /// An announcement that ends inside a longer reading does not shorten it.
    func testAnAnnouncementsEndDoesNotCutTheWait() async {
        let s = await scene(voiceOver: true)
        await s.talk.start()
        s.talk.voiceOverSpoke(characters: 900)
        s.talk.voiceOverSpoke(characters: 0, moved: false)
        await s.talk.settled()
        XCTAssertEqual(s.microphone.started, 0)
        XCTAssertEqual(s.talk.phase(answering: false), .waiting)
        s.talk.end()
    }

    /// Closed while the server was being asked: it does not start after that.
    func testAChatClosedBeforeItBeganStartsNothing() async {
        let gate = AsyncStream<Void>.makeStream(), asked = AsyncStream<Void>.makeStream()
        let microphone = Microphone()
        let consent = VoiceConsent(read: {
            asked.continuation.yield()
            for await _ in gate.stream { break }
            return VoiceConsentState(required: false, currentVersion: VoiceText.version, version: VoiceText.version)
        }, write: { _ in throw URLError(.badURL) })
        let talk = VoiceConversation(dictation: VoiceDictation(recorder: microphone, consent: consent),
                                     consent: consent, voiceOver: { false }, keepsAwake: { _ in })
        talk.chatOpened(from: nil)
        let start = Task { await talk.start() }
        for await _ in asked.stream { break }
        talk.chatClosed(forPage: false)
        gate.continuation.yield()
        await start.value
        XCTAssertFalse(talk.on)
        XCTAssertEqual(microphone.started, 0)
    }

    func testTheStripLeavesTheWayBackFree() {
        let size = CGSize(width: 393, height: 760)
        let corner = AssistantSpot.Place(under: nil, in: size, bottomChrome: 49)
        XCTAssertEqual(corner.trailing, AssistantSpot.edgeInset)
        XCTAssertEqual(corner.bottom, 49 + AssistantSpot.bottomGap)
        XCTAssertGreaterThan(corner.stripBottom, corner.bottom + AssistantSpot.diameter)
        XCTAssertNil(corner.stripTop)
        let spot = CGRect(x: 329, y: 120, width: 64, height: 64)
        XCTAssertEqual(AssistantSpot.Place(under: spot, in: size, bottomChrome: 49).stripTop, spot.maxY + AssistantSpot.gapBelow)
    }

    func testWithoutVoiceOverNothingWaits() async {
        let s = await scene(tone: { _ in XCTFail("no tone without VoiceOver") })
        await s.talk.start()
        s.talk.voiceOverSpoke(characters: 900)
        XCTAssertEqual(s.talk.phase(answering: false), .listening)
        s.talk.end()
    }

    func testTheToneIsAWaveFileShorterThanAWord() throws {
        let sound = ListeningTone.opened.sound()
        XCTAssertLessThan(ListeningTone.lasts, SpeechEnd.aWord)
        XCTAssertEqual(try AVAudioPlayer(data: sound).duration, ListeningTone.lasts, accuracy: 0.01)
    }

    // MARK: - The wiring

    /// Read from the source: one driver for the farm's conversation, held where
    /// its questions are, and none of it hidden by a scroll.
    func testTheTabsHoldItAndTheChatDoesNotDriveItTwice() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        func source(_ path: String) throws -> String {
            SignOutHygieneTests.code(try String(contentsOf: root.appendingPathComponent("Agrent/" + path), encoding: .utf8))
        }
        let app = try source("AgrentApp.swift")
        XCTAssertTrue(app.contains("@State private var talk = VoiceConversation()"))
        XCTAssertTrue(app.contains(".environment(talk)"))
        XCTAssertTrue(app.contains("ConversationDriver(conversation: talk, store: assistant"))
        XCTAssertTrue(app.contains("talk.stopForGood()"), "another farm, or signed out")
        XCTAssertTrue(try source("Assistant/AssistantSheet.swift").contains("isActive: !isFarms"))
        XCTAssertFalse(try source("Assistant/Voice/ConversationStrip.swift").contains("hidesWhileScrollingDown"))
    }

    /// What will be saved is said from the draft, and that saving is a tap.
    func testAPreparedTaskIsReadBackFromItself() throws {
        let proposal = try task()
        let words = try XCTUnwrap(VoiceConversation.words("Подготвих задачата.", prepared: [proposal]))
        for said in ["Подготвих задачата.", "Нова задача.", "Какво: Оран на Юг 1.", "Срок: 30 декември 2026", SpokenAnswer.said(VoiceText.tapToSave)] {
            XCTAssertTrue(words.contains(said), "\(said) is not in: \(words)")
        }
        XCTAssertNil(VoiceConversation.words(nil, prepared: []))
    }
}
