import XCTest
@testable import Agrent

/// The AI voice and the farm's two switches (owner, 2026-12-26). Nothing here
/// reaches the server or makes a sound that is heard.
@MainActor
final class AIVoiceTests: XCTestCase {

    // MARK: - Parts

    func testAnAnswerIsCutWhereASentenceEndsAndNothingIsLost() {
        let sentence = "Имате двеста килограма карбамид в склада на стопанството. "
        let long = String(repeating: sentence, count: 60).trimmingCharacters(in: .whitespaces)
        let parts = AnswerSpeaker.parts(of: long)
        XCTAssertGreaterThan(parts.count, 2)
        XCTAssertLessThanOrEqual(parts[0].count, AnswerSpeaker.first, "the voice begins at once")
        XCTAssertTrue(parts.allSatisfy { $0.count <= 2_000 && $0.hasSuffix(".") })
        XCTAssertEqual(parts.joined(separator: " "), long)
        XCTAssertEqual(AnswerSpeaker.parts(of: "Първо.\nВторо."), ["Първо. Второ."])
        XCTAssertEqual(AnswerSpeaker.parts(of: " \n"), [])
        // No end in sight: cut at a word.
        let endless = String(repeating: "дума ", count: 900)
        let cut = AnswerSpeaker.parts(of: endless)
        XCTAssertTrue(cut.allSatisfy { $0.count <= 2_000 })
        XCTAssertEqual(cut.joined(separator: " ").split(separator: " ").count, 900)
    }

    // MARK: - Reading

    private func refused(_ code: String, _ status: Int) -> APIClient.APIError {
        .http(status: status, code: code, message: "English nobody sees.", params: nil)
    }

    func testNothingIsSentUntilTheFarmHasItOn() async {
        var sent: [String] = []
        let speaker = AnswerSpeaker(fetch: { sent.append($0); throw URLError(.timedOut) })
        speaker.speak("Готово.", for: UUID())
        await speaker.settled()
        XCTAssertEqual(sent, [])
        XCTAssertNil(speaker.speaking)
        speaker.offer(true)
        speaker.speak("Готово.", for: UUID())
        await speaker.settled()
        XCTAssertEqual(sent, ["Готово."])
        speaker.reset()
        XCTAssertFalse(speaker.offered, "the next person's farm may have it off")
    }

    func testARefusalIsSaidUnderItsAnswer() async {
        let turn = UUID()
        let speaker = AnswerSpeaker(fetch: { _ in throw self.refused("SPEAK_SERVICE_FAILED", 503) })
        speaker.offer(true)
        speaker.speak("Готово.", for: turn)
        await speaker.settled()
        XCTAssertEqual(speaker.failure?.turn, turn)
        XCTAssertEqual(speaker.failure?.text, "Гласът на Агрент не отговаря в момента. Отговорът е написан.")
        XCTAssertNil(speaker.speaking)

        // Turned off meanwhile by an administrator: the button goes.
        let off = AnswerSpeaker(fetch: { _ in throw self.refused("SPEAK_DISABLED_FOR_FARM", 403) })
        off.offer(true)
        off.speak("Готово.", for: turn)
        await off.settled()
        XCTAssertFalse(off.offered)
    }

    func testStoppedWhileItIsMadeItSaysNothing() async {
        let speaker = AnswerSpeaker(fetch: { _ in try await Task.sleep(for: .seconds(5)); return Data() })
        speaker.offer(true)
        let turn = UUID()
        speaker.speak("Готово.", for: turn)
        XCTAssertEqual(speaker.speaking, turn)
        speaker.stop()
        XCTAssertNil(speaker.speaking)
        XCTAssertNil(speaker.failure)
    }

    private final class Flag { var on = false }

    /// Words agreed to before the AI voice cover dictation, and not the voice.
    func testTheEarlierAgreementCoversDictationAlone() async {
        let earlier = VoiceConsent(read: { .init(required: false, currentVersion: VoiceText.version, version: "2026-12-24") },
                                   write: { _ in .init(required: false, currentVersion: VoiceText.version, version: VoiceText.version) })
        await earlier.refreshIfUnknown()
        XCTAssertTrue(earlier.given)
        XCTAssertFalse(earlier.givenToVoice)
        await earlier.set(true)
        XCTAssertTrue(earlier.givenToVoice)
        earlier.askAgainForVoice()
        XCTAssertTrue(earlier.given, "the microphone stays")
        XCTAssertFalse(earlier.givenToVoice)
    }

    // MARK: - The switches

    func testEachSwitchIsSentAlone() throws {
        func body(_ change: VoiceAPI.FarmChange) throws -> NSDictionary? {
            try JSONSerialization.jsonObject(with: JSONEncoder().encode(change)) as? NSDictionary
        }
        XCTAssertEqual(try body(.dictation(false)), ["enabled": false])
        XCTAssertEqual(try body(.aiVoice(true)), ["aiVoice": true])
        // A server before the AI voice: no second switch, and nothing is read.
        XCTAssertNil(try JSONDecoder().decode(VoiceAPI.FarmSwitches.self, from: Data(#"{"enabled":true}"#.utf8)).aiVoice)
        XCTAssertNil(try JSONDecoder().decode(VoiceAPI.Availability.self, from: Data(#"{"available":true,"reason":null}"#.utf8)).speaks)
    }

    func testASwitchIsShownAtOnceAndPutBackWhenRefused() async {
        let speaker = AnswerSpeaker(fetch: { _ in Data() })
        let refuse = Flag()
        let store = FarmVoiceStore(read: { .init(enabled: true, aiVoice: false) }, send: { change in
            if refuse.on { throw self.refused("FORBIDDEN", 403) }
            return .init(enabled: true, aiVoice: change == .aiVoice(true))
        }, speaker: speaker)
        await store.load()
        await store.set(.aiVoice(true))
        XCTAssertEqual(store.switches, .init(enabled: true, aiVoice: true))
        XCTAssertTrue(speaker.offered, "heard without closing the app")
        refuse.on = true
        await store.set(.dictation(false))
        XCTAssertEqual(store.switches, .init(enabled: true, aiVoice: true))
        XCTAssertNotNil(store.failure)
        XCTAssertFalse(store.failedAIVoice, "said under the switch it is of")
    }

    /// The farm's switches are behind the gear on Агрент's page, not in Админ
    /// (owner, 2026-12-26), for who the server lets change them.
    func testTheSwitchesAreOnTheAssistantsPage() throws {
        XCTAssertFalse(AssistantSettingsSheet.isOffered(flagOn: true, person: nil))
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        func source(_ path: String) throws -> String {
            try String(contentsOf: root.appendingPathComponent("Agrent/" + path), encoding: .utf8)
        }
        XCTAssertFalse(try source("Admin/AdminView.swift").contains("FarmVoiceRows"))
        let page = try source("Assistant/AssistantSheet.swift")
        XCTAssertTrue(page.contains("BarActions([offersSettings ? AssistantSettingsSheet.gear($showingSettings) : nil])"))
        // Over the question «do you agree to AI» too: who has not agreed can
        // still turn the farm's voice off.
        XCTAssertTrue(page.contains("AIConsentGate(settings: offersSettings ? $showingSettings : nil)"))
        // Changed there, the microphone is asked about again.
        XCTAssertTrue(page.contains("onDismiss: { Task { await checkVoice() } }) { AssistantSettingsSheet() }"))
        XCTAssertTrue(try source("Assistant/Voice/FarmVoiceRows.swift").contains("person?.permissions?.canAdmin == true"))
    }
}
