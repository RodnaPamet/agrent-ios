import XCTest
@testable import Agrent

/// Speaking instead of typing (#912). Nothing here records or sends: the
/// microphone, the server and the agreement are stand-ins.
@MainActor
final class VoiceDictationTests: XCTestCase {

    private final class Microphone: DictationRecorder {
        var state: VoiceNoteRecorder.State = .idle
        var elapsed: TimeInterval = 3
        var endedByItself: (() -> Void)?
        var onLevel: ((Float, TimeInterval) -> Void)?
        var comesTo: VoiceNoteRecorder.State = .recording
        var kept: Data?
        var discarded = 0

        func start() async {
            state = comesTo
            if comesTo == .recording { kept = Data("sound".utf8) }
        }
        func stop() { if state == .recording { state = .recorded(durationMs: 3000) } }
        func sound() -> Data? { kept }
        func discard() { kept = nil; state = .idle; discarded += 1 }
    }

    private final class Wire {
        var answers: [Result<VoiceAPI.Transcript, any Error>] = []
        var sent = 0
    }

    private func transcript(_ text: String, heard: Bool = true, message: String? = nil) -> VoiceAPI.Transcript {
        .init(text: text, heard: heard, message: message)
    }

    private func refused(_ code: String, _ status: Int, _ params: [String: String]? = nil) -> APIClient.APIError {
        .http(status: status, code: code, message: "English nobody sees.", params: params)
    }

    private func consent(given: Bool, written: @escaping (Bool) -> Void = { _ in }) -> VoiceConsent {
        VoiceConsent(read: { VoiceConsentState(required: !given, currentVersion: VoiceText.version) },
                     write: { written($0); return VoiceConsentState(required: !$0, currentVersion: VoiceText.version) })
    }

    private func dictation(_ microphone: Microphone, _ wire: Wire, _ consent: VoiceConsent) -> VoiceDictation {
        VoiceDictation(recorder: microphone, consent: consent, available: { .init(available: true, reason: nil) },
                       transcribe: { _ in wire.sent += 1; return try wire.answers.removeFirst().get() })
    }

    func testWhatWasSaidLandsInTheFieldAndTheRecordingIsGone() async {
        let microphone = Microphone(), wire = Wire()
        wire.answers = [.success(transcript(" Колко карбамид имам? "))]
        let voice = dictation(microphone, wire, consent(given: true))
        await voice.speak()
        XCTAssertEqual(voice.phase, .recording)
        voice.finish()
        XCTAssertEqual(voice.phase, .working)
        await voice.settled()
        XCTAssertEqual(voice.phase, .idle)
        XCTAssertEqual(voice.takeHeard(), "Колко карбамид имам?")
        XCTAssertNil(voice.takeHeard(), "taken once")
        XCTAssertNil(microphone.kept)
        XCTAssertEqual(VoiceDictation.joined("Утре ", "оран на Юг 1"), "Утре оран на Юг 1")
        XCTAssertEqual(VoiceDictation.joined(" ", "оран"), "оран")
    }

    /// Nobody is recorded before they agree, and the first recording starts by
    /// itself once they have.
    func testTheAgreementComesBeforeTheMicrophone() async {
        let microphone = Microphone(), wire = Wire()
        var written: [Bool] = []
        let agreement = consent(given: false) { written.append($0) }
        let voice = dictation(microphone, wire, agreement)
        await voice.speak()
        XCTAssertTrue(voice.asking)
        XCTAssertEqual(microphone.state, .idle)
        let agreed = await agreement.set(true)
        XCTAssertTrue(agreed)
        XCTAssertEqual(written, [true])
        await voice.agreed()
        XCTAssertEqual(voice.phase, .recording)
    }

    /// The server is the gate: refused there, the recording waits for the
    /// answer and is not said twice.
    func testARefusalForTheAgreementKeepsTheRecording() async {
        let microphone = Microphone(), wire = Wire()
        wire.answers = [.failure(refused("VOICE_CONSENT_REQUIRED", 403)), .success(transcript("Готово"))]
        let agreement = consent(given: true)
        let voice = dictation(microphone, wire, agreement)
        await voice.speak()
        voice.finish()
        await voice.settled()
        XCTAssertTrue(voice.asking)
        XCTAssertFalse(agreement.given)
        XCTAssertNotNil(microphone.kept)
        _ = await agreement.set(true)
        await voice.agreed()
        await voice.settled()
        XCTAssertEqual(voice.takeHeard(), "Готово")
        XCTAssertEqual(wire.sent, 2)
    }

    /// Kept only where sending again can help.
    func testWhatIsKeptAfterAFailure() async {
        let kept: [(any Error, Bool)] = [
            (URLError(.notConnectedToInternet), true), (refused("VOICE_SERVICE_FAILED", 503), true),
            (refused("RATE_LIMITED", 429), true), (refused("VOICE_DISABLED_FOR_FARM", 403), false),
            (refused("VOICE_LIMIT_REACHED", 403, ["reason": "person_day"]), false),
            (refused("VOICE_FORMAT_NOT_SUPPORTED", 415), false),
        ]
        for (error, again) in kept {
            let microphone = Microphone(), wire = Wire()
            wire.answers = [.failure(error)]
            let voice = dictation(microphone, wire, consent(given: true))
            await voice.speak()
            voice.finish()
            await voice.settled()
            XCTAssertEqual(voice.phase, .failed(UserMessage.text(for: error), again: again), "\(error)")
            XCTAssertEqual(microphone.kept != nil, again, "\(error)")
        }
    }

    func testSilenceSaysSoAndWritesNothing() async {
        for (answer, said) in [(transcript("", heard: false, message: "Не ви чух. Кажете го пак."), "Не ви чух. Кажете го пак."),
                               (transcript("  "), VoiceText.notHeard)] {
            let voice = dictation(Microphone(), { let w = Wire(); w.answers = [.success(answer)]; return w }(), consent(given: true))
            await voice.speak()
            voice.finish()
            await voice.settled()
            XCTAssertEqual(voice.phase, .failed(said, again: false))
            XCTAssertNil(voice.heard)
        }
    }

    /// Cancelled while it was being read: what comes back is dropped.
    func testACancelledRecordingWritesNothing() async {
        let microphone = Microphone(), wire = Wire()
        wire.answers = [.success(transcript("късно"))]
        let voice = dictation(microphone, wire, consent(given: true))
        await voice.speak()
        voice.finish()
        voice.cancel()
        await voice.settled()
        for _ in 0..<5 { await Task.yield() }
        XCTAssertEqual(voice.phase, .idle)
        XCTAssertNil(voice.heard)
        XCTAssertNil(microphone.kept)
    }

    /// A minute has passed, or a call came in: what was said is sent.
    func testTheRecordingThatEndsByItselfIsSent() async {
        let microphone = Microphone(), wire = Wire()
        wire.answers = [.success(transcript("дълго"))]
        let voice = dictation(microphone, wire, consent(given: true))
        await voice.speak()
        microphone.stop()
        microphone.endedByItself?()
        await voice.settled()
        XCTAssertEqual(voice.takeHeard(), "дълго")
        XCTAssertLessThan(VoiceDictation.limit, 60)
    }

    func testNoMicrophoneWithoutPermissionOrOffer() async {
        let microphone = Microphone()
        microphone.comesTo = .denied
        let voice = dictation(microphone, Wire(), consent(given: true))
        await voice.speak()
        XCTAssertEqual(voice.phase, .denied)
        await voice.check(flagOn: false, mayManage: true)
        XCTAssertFalse(voice.offered)
        await voice.check(flagOn: true, mayManage: false)
        XCTAssertTrue(voice.offered)
        let unreachable = VoiceDictation(recorder: Microphone(), consent: consent(given: true),
                                         available: { throw URLError(.timedOut) }, transcribe: { _ in throw URLError(.timedOut) })
        await unreachable.check(flagOn: true, mayManage: false)
        XCTAssertFalse(unreachable.offered)
    }

    /// The owner looked for the microphone while the farm's switch was off.
    func testWhoMayTurnItOnForTheFarmSeesTheMicrophoneAndIsAskedFirst() async {
        let off = VoiceAPI.Availability(available: false, reason: "farm_off")
        var turnedOn = 0
        let microphone = Microphone()
        let voice = VoiceDictation(recorder: microphone, consent: consent(given: true), available: { off },
                                   turnFarmOn: { turnedOn += 1; return true }, transcribe: { _ in throw URLError(.timedOut) })
        await voice.check(flagOn: true, mayManage: false)
        XCTAssertFalse(voice.offered)
        await voice.check(flagOn: true, mayManage: true)
        XCTAssertTrue(voice.offered)
        await voice.speak()
        XCTAssertTrue(voice.askingFarm)
        XCTAssertEqual(turnedOn, 0, "only their own tap turns it on")
        XCTAssertEqual(microphone.state, .idle)
        await voice.enableForFarm()
        XCTAssertEqual(turnedOn, 1)
        XCTAssertEqual(voice.phase, .recording)

        let none = VoiceDictation(recorder: Microphone(), consent: consent(given: true),
                                  available: { .init(available: false, reason: "not_configured") }, transcribe: { _ in throw URLError(.timedOut) })
        await none.check(flagOn: true, mayManage: true)
        XCTAssertFalse(none.offered, "nobody can turn that on")
    }

    /// Asked at once only when nothing was typed before it.
    func testAQuestionBegunByHandIsNotSentByTheVoice() {
        XCTAssertTrue(VoiceDictation.goesByItself(over: " \n"))
        XCTAssertFalse(VoiceDictation.goesByItself(over: "Утре"))
    }

    /// Only a question that was spoken is answered aloud.
    func testAQuestionIsKnownToHaveBeenSpokenOnce() async {
        let wire = Wire()
        wire.answers = [.success(transcript("Колко карбамид имам?"))]
        let voice = dictation(Microphone(), wire, consent(given: true))
        XCTAssertFalse(voice.takeDictated())
        await voice.speak()
        voice.finish()
        await voice.settled()
        _ = voice.takeHeard()
        XCTAssertTrue(voice.takeDictated())
        XCTAssertFalse(voice.takeDictated())
    }

    /// The version sent is the one of the words shown.
    func testTheAgreementNamesTheWordsShown() throws {
        let body = try JSONSerialization.jsonObject(with: JSONEncoder().encode(VoiceConsent.Agreement(version: VoiceText.version)))
        XCTAssertEqual(body as? NSDictionary, ["agree": true, "version": "2026-12-27"])
        let words = VoiceText.sent.joined(separator: " ")
        for said in ["Google", "Европейския съюз", "хората", "текстът на отговорите", "не пази"] { XCTAssertTrue(words.contains(said), said) }
    }
}
