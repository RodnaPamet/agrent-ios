import XCTest
@testable import Agrent

/// A sole owner is warned before deleting their account and can hand each
/// farm over (owner, 2026-12-22). Synthetic farms and people only; every
/// handover goes through a seam and nothing is sent anywhere.
@MainActor
final class FarmHandoverTests: XCTestCase {

    private final class Seen: @unchecked Sendable {
        var sent: [(String, String)] = []
    }

    private let answer = #"""
    {"farms":[
      {"tenantSlug":"sintetichna","farmName":"Синтетична ферма","otherActiveMembers":2,
       "candidates":[{"userId":"u-a","name":"Иван Тестов","role":"ADMIN"},
                     {"userId":"u-m","name":"Петър Тестов","role":"MECHANISATOR"}]},
      {"tenantSlug":"sama","farmName":"Тестово стопанство","otherActiveMembers":0,"candidates":[]},
      {"farmName":"Без адрес"}
    ]}
    """#

    private func farms() throws -> [FarmHandoverAPI.Farm] {
        try XCTUnwrap(FarmHandoverAPI.decodeFarms(Data(answer.utf8)))
    }

    // MARK: - The wire

    func testTheFarmsDecodeAndAnUnreadableOneCostsOnlyItself() throws {
        let farms = try farms()
        XCTAssertEqual(farms.map(\.tenantSlug), ["sintetichna", "sama"])
        XCTAssertEqual(farms[0].candidates.map(\.userId), ["u-a", "u-m"])
        XCTAssertTrue(farms[0].candidates[0].canOwn)
        XCTAssertFalse(farms[0].candidates[1].canOwn, "a machine operator is not offered")
        XCTAssertEqual(farms[1].otherActiveMembers, 0)
    }

    /// An older server, a refusal or an odd body: nothing to warn about, and
    /// the flow goes on to the ordinary confirmation.
    func testAnUnreadableAnswerIsNothingToShow() {
        XCTAssertNil(FarmHandoverAPI.decodeFarms(Data("{}".utf8)))
        XCTAssertNil(FarmHandoverAPI.decodeFarms(Data("<html>".utf8)))
        XCTAssertEqual(FarmHandoverAPI.decodeFarms(Data(#"{"farms":[]}"#.utf8)), [])
    }

    func testAPersonWithNoNameIsSaidAsOne() throws {
        let json = Data(#"{"userId":"u-x","name":null,"role":"MEMBER"}"#.utf8)
        let person = try JSONDecoder().decode(FarmHandoverAPI.Candidate.self, from: json)
        XCTAssertEqual(person.label, "Потребител")
    }

    func testTheHandoverSaysWhichFarmAndWhom() throws {
        let body = try JSONSerialization.jsonObject(
            with: JSONEncoder().encode(FarmHandoverAPI.HandoverBody(tenantSlug: "sintetichna", newOwnerUserId: "u-a")))
            as? [String: String]
        XCTAssertEqual(body, ["tenantSlug": "sintetichna", "newOwnerUserId": "u-a"])
        XCTAssertEqual(FarmHandoverAPI.farmsPath, "/api/account/deletion/farms")
        XCTAssertEqual(FarmHandoverAPI.handoverPath, "/api/account/deletion/handover")
    }

    // MARK: - The store

    func testAHandoverNeedsAChoiceAndNeverAMachineOperator() async throws {
        let seen = Seen()
        let store = FarmHandoverStore(read: { [json = answer] in FarmHandoverAPI.decodeFarms(Data(json.utf8)) },
                                      send: { slug, user in
                                          seen.sent.append((slug, user))
                                          return FarmHandoverAPI.Handover(tenantSlug: slug, newOwnerUserId: user)
                                      })
        await store.load()
        let farm = try XCTUnwrap(store.farms?.first)
        XCTAssertEqual(store.unhandedShared.map(\.tenantSlug), ["sintetichna"], "a farm with nobody else is only mentioned")

        let unchosen = await store.handOver(farm)
        XCTAssertFalse(unchosen)
        store.chosen[farm.tenantSlug] = "u-m"
        let operatorChosen = await store.handOver(farm)
        XCTAssertFalse(operatorChosen)
        XCTAssertTrue(seen.sent.isEmpty, "nothing sent without an owner who can be one")

        store.chosen[farm.tenantSlug] = "u-a"
        let ok = await store.handOver(farm)
        XCTAssertTrue(ok)
        XCTAssertEqual(seen.sent.map(\.0), ["sintetichna"])
        XCTAssertEqual(seen.sent.map(\.1), ["u-a"])
        XCTAssertEqual(store.handedOver["sintetichna"], "Иван Тестов")
        XCTAssertTrue(store.unhandedShared.isEmpty, "the confirmation no longer warns for it")
    }

    func testAFailedHandoverSaysWhyAndLeavesTheWarning() async throws {
        let store = FarmHandoverStore(read: { [json = answer] in FarmHandoverAPI.decodeFarms(Data(json.utf8)) },
                                      send: { _, _ in
                                          throw APIClient.APIError.http(status: 409, code: "HANDOVER_CANDIDATE_INELIGIBLE",
                                                                        message: nil, params: nil, retryAfterSeconds: nil)
                                      })
        await store.load()
        let farm = try XCTUnwrap(store.farms?.first)
        store.chosen[farm.tenantSlug] = "u-a"
        let ok = await store.handOver(farm)
        XCTAssertFalse(ok)
        XCTAssertEqual(store.failure["sintetichna"], UserMessage.bulgarian["HANDOVER_CANDIDATE_INELIGIBLE"])
        XCTAssertEqual(store.unhandedShared.map(\.tenantSlug), ["sintetichna"])
    }

    func testAFailedReadShowsNothingAndNeverBlocks() async {
        let store = FarmHandoverStore(read: { nil }, send: { _, _ in throw URLError(.notConnectedToInternet) })
        await store.load()
        XCTAssertNil(store.farms)
        XCTAssertTrue(store.unhandedShared.isEmpty, "the ordinary confirmation")
    }

    // MARK: - The words and the flow

    func testTheConfirmationWarnsForEachFarmLeftBehind() {
        XCTAssertEqual(DeleteAccountView.confirmMessage(leaving: []), AccountDeletionText.confirmMessage)
        XCTAssertEqual(DeleteAccountView.confirmMessage(leaving: ["Синтетична ферма"]),
                       "Ако продължите, никой няма да може да управлява „Синтетична ферма“. "
                       + AccountDeletionText.confirmMessage)
        for sentence in [FarmHandoverText.why, FarmHandoverText.mechanisatorCant,
                         FarmHandoverText.alone("Тестово стопанство"), FarmHandoverText.warning("Тестово стопанство"),
                         FarmHandoverText.handedOver(name: "Иван Тестов", farm: "Тестово стопанство"),
                         UserMessage.bulgarian["FARM_NOT_OWNED"] ?? "",
                         UserMessage.bulgarian["HANDOVER_CANDIDATE_INELIGIBLE"] ?? ""] {
            XCTAssertTrue(UserMessage.isBulgarianSentence(sentence), sentence)
        }
    }

    private func source(_ path: String) throws -> String {
        try String(contentsOf: URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent(path), encoding: .utf8)
    }

    /// Skipping never blocks the request: the delete button is not gated on
    /// the farms, and with one unhanded the question's button continues.
    /// Read from the source, as a dialog's buttons have no runtime hook.
    func testSkippingNeverBlocksTheDeletion() throws {
        let view = try source("Agrent/Account/DeleteAccountView.swift")
        XCTAssertTrue(view.contains("struct DeleteAccountView"), "positive control")
        XCTAssertTrue(view.contains("FarmHandoverSections(store: handover)"))
        XCTAssertTrue(view.contains(".disabled(auth.requestingDeletion || handover.sending != nil)"),
                      "disabled only while something is being sent")
        let without = try XCTUnwrap(view.range(of: "Button(FarmHandoverText.continueWithout, role: .destructive) {"))
        let delete = try XCTUnwrap(view.range(of: "Task { await delete() }", range: without.upperBound..<view.endIndex))
        XCTAssertLessThan(view.distance(from: without.upperBound, to: delete.lowerBound), 60)

        let pending = try source("Agrent/Auth/DeletionPendingView.swift")
        XCTAssertTrue(pending.contains("FarmHandoverSheet(store: handover)"), "the step from the recovery screen")
    }
}
