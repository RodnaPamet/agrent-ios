import XCTest
@testable import Agrent

/// «Разговор» from the Action button, and what is known when the press started
/// the app (#913).
@MainActor
final class ConversationCallTests: XCTestCase {

    func testItIsTakenOnceAndNotAfterAMinute() {
        var clock = Date(timeIntervalSince1970: 0)
        let call = ConversationCall(now: { clock })
        XCTAssertFalse(call.take(), "nobody asked")
        call.ask()
        XCTAssertTrue(call.take())
        XCTAssertFalse(call.take(), "one press, one conversation")
        call.ask()
        clock += ConversationCall.lasts + 1
        XCTAssertFalse(call.take(), "a form stood in the way for too long")
        XCTAssertNil(call.since)
    }

    func testTheIntentAsks() async throws {
        ConversationCall.shared.forget()
        _ = try await StartConversationIntent().perform()
        XCTAssertTrue(ConversationCall.shared.take())
        XCTAssertTrue(StartConversationIntent.openAppWhenRun)
        XCTAssertEqual(AgrentShortcuts.appShortcuts.count, 1)
    }

    /// The press or the file can have started the app: "not enabled for you" is
    /// said only once the server has answered.
    func testNothingIsRefusedBeforeItIsKnown() async {
        var loads = 0
        var flag = false
        let known = await AssistantAPI.offerOnceKnown(offered: { flag }, load: { loads += 1; flag = true }, isKnown: { true })
        XCTAssertEqual(known, .yes, "it came with the answer")
        let again = await AssistantAPI.offerOnceKnown(offered: { flag }, load: { loads += 1 }, isKnown: { true })
        XCTAssertEqual(again, .yes)
        XCTAssertEqual(loads, 1, "known already: nothing is waited for")
        let off = await AssistantAPI.offerOnceKnown(offered: { false }, load: {}, isKnown: { true })
        XCTAssertEqual(off, .no)
        let offline = await AssistantAPI.offerOnceKnown(offered: { false }, load: {}, isKnown: { false })
        XCTAssertEqual(offline, .unknown)
    }

    /// There is no button to be missing, so what stands in the way is said.
    func testAConversationThatCannotBeginSaysWhy() async {
        let talk = VoiceConversation(dictation: VoiceDictation())
        await talk.start(calledWithVoiceOver: false)
        XCTAssertFalse(talk.on)
        XCTAssertEqual(talk.ended, VoiceText.noConversation)
        await talk.start(calledWithVoiceOver: true)
        XCTAssertEqual(talk.ended, VoiceText.noConversationOverVoiceOver)
        for sentence in [VoiceText.noConversation, VoiceText.noConversationOverVoiceOver, AssistantText.notForYou,
                         AssistantText.noConnection, AttachmentText.noConnection] {
            XCTAssertTrue(UserMessage.isBulgarianSentence(sentence), sentence)
        }
    }
}
