import XCTest
@testable import Agrent

/// The crop and its growth stage on step one, and in the chat (agri-saas #4123).
@MainActor
final class GrowthStageTests: XCTestCase {
    private let wheat = ["Братене (BBCH 21–29)", "Цъфтеж (BBCH 61–69)"]
    private let maize = ["Изметляване (BBCH 51–59)", "Цъфтеж (BBCH 61–69)"]

    func testTheStagesComeWithTheCrop() async throws {
        let totals = try await ParcelsByCropAPI.decodeTotals(from: Data(#"""
        {"crops":[{"cropType":"Wheat","parcelCount":2,"areaHaTotal":3,"growthStages":["Братене (BBCH 21–29)"]},
                  {"cropType":"Пшеница","parcelCount":1,"areaHaTotal":null,"growthStages":["Братене (BBCH 21–29)"]},
                  {"cropType":"Maize","parcelCount":1,"areaHaTotal":null}]}
        """#.utf8))
        let crops = TreatmentPlace.crops(totals.crops)
        XCTAssertEqual(crops.first { $0.label == "Пшеница" }?.stages, ["Братене (BBCH 21–29)"], "two spellings, one list")
        XCTAssertEqual(crops.first { $0.label == "Царевица" }?.stages, [], "a server from before the list")
    }

    func testAnotherCropDropsAStageThatIsNotItsOwn() {
        let stage = TreatmentEntryFlow.stage
        XCTAssertEqual(stage(wheat[0], wheat, maize), "")
        XCTAssertEqual(stage(wheat[1], wheat, maize), wheat[1], "both crops flower")
        XCTAssertEqual(stage("BBCH 25", wheat, maize), "BBCH 25", "the person's own words")
        // What the chat filled in, before the farm's crops were read.
        XCTAssertEqual(stage(wheat[0], [], wheat), wheat[0])
    }

    func testAStageIsPickedOrWritten() {
        typealias Choice = GrowthStageRows.Choice
        XCTAssertEqual(Choice("", in: wheat), .none)
        XCTAssertEqual(Choice(wheat[0], in: wheat).label, "Братене (BBCH\u{00A0}21–29)", "its numbers stay beside it")
        XCTAssertEqual(Choice(wheat[0], in: wheat), .stage(wheat[0]))
        XCTAssertEqual(Choice("Братене (BBCH 25)", in: wheat), .own)
        XCTAssertEqual(GrowthStageRows.text(after: .stage(wheat[1]), from: wheat[0], in: wheat), wheat[1])
        XCTAssertEqual(GrowthStageRows.text(after: .own, from: wheat[0], in: wheat), "", "an empty field to write in")
        XCTAssertEqual(GrowthStageRows.text(after: .own, from: "BBCH 25", in: wheat), "BBCH 25")
        XCTAssertEqual(GrowthStageRows.text(after: .none, from: wheat[0], in: wheat), "")
    }

    /// The chat's question, its answers as buttons, and a tap that asks.
    func testAnAnswerOfferedIsAskedAsItIs() async throws {
        let json = #"{"type":"answer","text":"В коя фенофаза?","replies":["Братене (BBCH 21–29)","Не знам"]}"#
        let event = try JSONDecoder().decode(AssistantEvent.self, from: Data(json.utf8))
        var asked: [String] = []
        let store = AssistantStore { request in
            asked.append(request.question)
            return AsyncThrowingStream { feed in
                feed.yield(event)
                feed.finish()
            }
        }
        store.draft = "Пръсках Север"
        store.send(context: nil)
        while store.asking { await Task.yield() }
        XCTAssertEqual(store.turns.last?.replies, ["Братене (BBCH 21–29)", "Не знам"])
        store.draft = "започнато"
        store.send(spoken: try XCTUnwrap(store.turns.last?.replies.first), context: nil)
        while store.asking { await Task.yield() }
        XCTAssertEqual(asked, ["Пръсках Север", "Братене (BBCH 21–29)"])
        XCTAssertEqual(store.draft, "започнато")
    }

    func testTheButtonsWrapAndNoneIsWiderThanTheLine() {
        let sizes = [CGSize(width: 60, height: 44), CGSize(width: 30, height: 44), CGSize(width: 100, height: 60), CGSize(width: 20, height: 44)]
        let frames = WrappingRow.frames(of: sizes, width: 100, spacing: 8)
        XCTAssertEqual(frames.map(\.origin), [CGPoint(x: 0, y: 0), CGPoint(x: 68, y: 0), CGPoint(x: 0, y: 52), CGPoint(x: 0, y: 120)])
    }

    /// «Нов препарат — ДНЕВНИКЪТ изисква…» is for a name typed by hand (owner, 2026-12-31).
    func testAProductFromTheRegisterNeedsNoExplaining() throws {
        let listed = try JSONDecoder().decode([RegisterProduct].self, from: Data(#"[{"name":"СИНТЕТИК","number":"90001-ПРЗ-1"}]"#.utf8))
        var draft = TreatmentDraft()
        draft.productText = "СИНТЕТИК"
        XCTAssertFalse(draft.isFromRegister(listed), "typed, and its number is still to come")
        draft.registrationText = "90001-ПРЗ-1"
        XCTAssertTrue(draft.isFromRegister(listed))
        draft.registrationText = "7"
        XCTAssertFalse(draft.isFromRegister(listed), "another number is another product")
        XCTAssertFalse(draft.isFromRegister([]))
    }
}
