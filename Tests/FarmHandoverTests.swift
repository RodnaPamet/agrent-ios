import XCTest
@testable import Agrent

/// A sole owner is warned before deleting their account and can hand each
/// farm over (owner, 2026-12-22). Synthetic farms and people only; every
/// handover goes through a seam and nothing is sent anywhere.
@MainActor
final class FarmHandoverTests: XCTestCase {

    private final class Seen: @unchecked Sendable {
        var sent: [(String, String)] = []
        var refuse = true
    }

    private let answer = #"""
    {"farms":[
      {"tenantSlug":"sintetichna","farmName":"Синтетична ферма","otherActiveMembers":4,"excludedMechanisators":1,
       "needsSecondFactor":false,
       "candidates":[{"userId":"u-a","name":"Иван Тестов","role":"ADMIN","email":"a@example.invalid"},
                     {"userId":"u-b","name":"Иван Тестов","role":"EDITOR","email":"b@example.invalid"},
                     {"userId":"u-c","name":null,"role":"READER"}]},
      {"tenantSlug":"sama","farmName":"Тестово стопанство","otherActiveMembers":0,"candidates":[]},
      {"tenantSlug":"nikoy","farmName":"Опитно поле","otherActiveMembers":1,"candidates":[],
       "excludedMechanisators":"odd","needsSecondFactor":null},
      {"farmName":"Без адрес"}
    ]}
    """#

    private func farms() throws -> [FarmHandoverAPI.Farm] {
        try XCTUnwrap(FarmHandoverAPI.decodeFarms(Data(answer.utf8)))
    }

    // MARK: - The wire

    func testTheFarmsDecodeAndAnUnreadableOneCostsOnlyItself() throws {
        let farms = try farms()
        XCTAssertEqual(farms.map(\.tenantSlug), ["sintetichna", "sama", "nikoy"])
        XCTAssertEqual(farms[0].candidates.map(\.userId), ["u-a", "u-b", "u-c"])
        XCTAssertEqual(farms[0].candidates[0].email, "a@example.invalid")
        XCTAssertNil(farms[0].candidates[2].email, "the email is optional")
        XCTAssertEqual(farms[1].otherActiveMembers, 0)
    }

    /// The newer fields, read tolerantly: missing or odd is 0 and false.
    func testTheNewerFieldsAreReadTolerantly() throws {
        let farms = try farms()
        XCTAssertEqual(farms.map(\.excludedMechanisators), [1, 0, 0], "given, missing, odd")
        XCTAssertEqual(farms.map(\.needsSecondFactor), [false, false, false], "given, missing, null")
        let owed = try XCTUnwrap(FarmHandoverAPI.decodeFarms(Data(Self.owedAnswer.utf8))?.first)
        XCTAssertTrue(owed.needsSecondFactor)
        XCTAssertTrue(owed.candidates.isEmpty, "nobody listed while the code is owed — not nobody eligible")
    }

    private static let owedAnswer = #"""
    {"farms":[{"tenantSlug":"kod","farmName":"Ферма с код","otherActiveMembers":2,"candidates":[],
               "excludedMechanisators":0,"needsSecondFactor":true}]}
    """#

    /// A farm whose code is owed: «Въведете кода» opens the prompt, and an
    /// accepted code reads the list again, now with the candidates. Nothing
    /// is handed over by it.
    func testAnOwedCodeIsAskedFirstThenTheListIsReadAgain() async throws {
        let seen = Seen()
        let store = FarmHandoverStore(read: {
            if seen.refuse {
                seen.refuse = false
                return FarmHandoverAPI.decodeFarms(Data(Self.owedAnswer.utf8))
            }
            return [FarmHandoverAPI.Farm(tenantSlug: "kod", farmName: "Ферма с код", otherActiveMembers: 2,
                                         candidates: [.init(userId: "u-a", name: "Иван Тестов", role: "ADMIN")])]
        }, send: { slug, user in
            seen.sent.append((slug, user))
            return FarmHandoverAPI.Handover(tenantSlug: slug, newOwnerUserId: user)
        })
        await store.load()
        let farm = try XCTUnwrap(store.farms?.first)
        store.askFactor(for: farm)
        XCTAssertEqual(store.owesFactor, "kod")
        await store.factorAccepted(for: "kod")
        XCTAssertNil(store.owesFactor)
        XCTAssertEqual(store.farms?.first?.candidates.map(\.userId), ["u-a"])
        XCTAssertFalse(store.farms?.first?.needsSecondFactor ?? true)
        XCTAssertTrue(seen.sent.isEmpty, "a code given hands nothing over")
    }

    /// The view: the owed code's sentence and button, never «nobody can»,
    /// and the operators' note only on the server's count.
    func testTheOwedCodeIsNeverNobodyCan() throws {
        let step = try source("Agrent/Account/FarmHandover.swift")
        let owed = try XCTUnwrap(step.range(of: "} else if farm.needsSecondFactor {"))
        let nobody = try XCTUnwrap(step.range(of: "} else if farm.candidates.filter(\\.canOwn).isEmpty {"))
        XCTAssertLessThan(owed.lowerBound, nobody.lowerBound, "the owed code is said before «nobody can» is reached")
        XCTAssertTrue(step.contains("farm.excludedMechanisators > 0"))
    }

    /// Name and role; the email only when the name is missing or shared.
    func testTheChoiceTellsPeopleApart() throws {
        let people = try farms()[0].candidates
        XCTAssertEqual(people[0].choice(among: people), "Иван Тестов, администратор, a@example.invalid")
        XCTAssertEqual(people[1].choice(among: people), "Иван Тестов, редактор, b@example.invalid")
        XCTAssertEqual(people[2].choice(among: people), "Член без име, читател")
        let alone = [people[0]]
        XCTAssertEqual(people[0].choice(among: alone), "Иван Тестов, администратор", "a unique name needs no email")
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
        XCTAssertEqual(person.label, "Член без име", "the web's unnamedMember")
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
        XCTAssertEqual(store.unhandedShared.map(\.tenantSlug), ["sintetichna", "nikoy"],
                       "a farm with nobody else is only mentioned")

        let unchosen = await store.handOver(farm)
        XCTAssertFalse(unchosen)
        store.chosen[farm.tenantSlug] = "u-nobody"
        let stranger = await store.handOver(farm)
        XCTAssertFalse(stranger)
        XCTAssertTrue(seen.sent.isEmpty, "nothing sent without a candidate the server offered")

        store.chosen[farm.tenantSlug] = "u-a"
        let ok = await store.handOver(farm)
        XCTAssertTrue(ok)
        XCTAssertEqual(seen.sent.map(\.0), ["sintetichna"])
        XCTAssertEqual(seen.sent.map(\.1), ["u-a"])
        XCTAssertEqual(store.handedOver["sintetichna"], "Иван Тестов")
        XCTAssertEqual(store.unhandedShared.map(\.tenantSlug), ["nikoy"], "the confirmation no longer warns for it")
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
        XCTAssertEqual(store.unhandedShared.map(\.tenantSlug), ["sintetichna", "nikoy"])
    }

    /// A lost answer (timeout, dropped connection, 5xx) never says «not
    /// handed over»: it says it is unknown and reads the list again, which
    /// decides. Gone from the list, nothing is needed any more, but the list
    /// doesn't prove the chosen person took it, so nobody is named.
    func testALostAnswerIsUnknownAndTheListDecides() async throws {
        let reads = Seen()
        reads.refuse = false
        let store = FarmHandoverStore(read: { [json = answer] in
            let all = FarmHandoverAPI.decodeFarms(Data(json.utf8))
            // The second read: the server did hand «sintetichna» over.
            if reads.refuse { return all?.filter { $0.tenantSlug != "sintetichna" } }
            reads.refuse = true
            return all
        }, send: { _, _ in throw URLError(.timedOut) })
        await store.load()
        let farm = try XCTUnwrap(store.farms?.first)
        store.chosen[farm.tenantSlug] = "u-a"
        let ok = await store.handOver(farm)
        XCTAssertTrue(ok, "the list read again says nothing is needed")
        XCTAssertNil(store.handedOver["sintetichna"], "named only after a confirmed answer")
        XCTAssertTrue(store.settled.contains("sintetichna"))
        XCTAssertTrue(store.isDone("sintetichna"))
        XCTAssertNil(store.failure["sintetichna"])
        XCTAssertEqual(store.farms?.map(\.tenantSlug), ["sintetichna", "sama", "nikoy"], "kept in its place")
        XCTAssertEqual(store.unhandedShared.map(\.tenantSlug), ["nikoy"])
    }

    func testALostAnswerStillOwnedCanBeSentAgain() async throws {
        let store = FarmHandoverStore(read: { [json = answer] in FarmHandoverAPI.decodeFarms(Data(json.utf8)) },
                                      send: { _, _ in
                                          throw APIClient.APIError.http(status: 502, code: nil, message: nil,
                                                                        params: nil, retryAfterSeconds: nil)
                                      })
        await store.load()
        let farm = try XCTUnwrap(store.farms?.first)
        store.chosen[farm.tenantSlug] = "u-a"
        let ok = await store.handOver(farm)
        XCTAssertFalse(ok)
        XCTAssertEqual(store.failure["sintetichna"], FarmHandoverText.handoverFailed)
        XCTAssertNil(store.handedOver["sintetichna"])
        XCTAssertFalse(store.unchecked.contains("sintetichna"))
    }

    /// The web's rule (#3792): no answer, a 401, a 5xx or FARM_NOT_OWNED is
    /// unknown; a definite refusal is not, and is not read again.
    func testWhichAnswersAreLost() {
        func http(_ status: Int, _ code: String?) -> APIClient.APIError {
            .http(status: status, code: code, message: nil, params: nil, retryAfterSeconds: nil)
        }
        XCTAssertTrue(FarmHandoverStore.answerLost(URLError(.timedOut)))
        XCTAssertTrue(FarmHandoverStore.answerLost(URLError(.networkConnectionLost)))
        XCTAssertTrue(FarmHandoverStore.answerLost(APIClient.APIError.notSignedIn))
        XCTAssertTrue(FarmHandoverStore.answerLost(http(401, nil)))
        XCTAssertTrue(FarmHandoverStore.answerLost(http(503, nil)))
        XCTAssertTrue(FarmHandoverStore.answerLost(http(404, "FARM_NOT_OWNED")))
        XCTAssertFalse(FarmHandoverStore.answerLost(http(409, "HANDOVER_CANDIDATE_INELIGIBLE")))
        XCTAssertFalse(FarmHandoverStore.answerLost(http(403, "MFA_REQUIRED")))
    }

    /// A definite refusal says why at once and reads nothing again.
    func testARefusalIsNotReadAgain() async throws {
        let reads = Seen()
        reads.sent = []
        let store = FarmHandoverStore(read: { [json = answer] in
            reads.sent.append(("read", ""))
            return FarmHandoverAPI.decodeFarms(Data(json.utf8))
        }, send: { _, _ in
            throw APIClient.APIError.http(status: 409, code: "HANDOVER_CANDIDATE_INELIGIBLE", message: nil,
                                          params: nil, retryAfterSeconds: nil)
        })
        await store.load()
        let farm = try XCTUnwrap(store.farms?.first)
        store.chosen[farm.tenantSlug] = "u-a"
        _ = await store.handOver(farm)
        XCTAssertEqual(reads.sent.count, 1, "only the first read")
        XCTAssertEqual(store.failure["sintetichna"], UserMessage.bulgarian["HANDOVER_CANDIDATE_INELIGIBLE"])
    }

    func testALostAnswerWithNoListStaysUnknown() async throws {
        let reads = Seen()
        reads.refuse = false
        let store = FarmHandoverStore(read: { [json = answer] in
            if reads.refuse { return nil }
            reads.refuse = true
            return FarmHandoverAPI.decodeFarms(Data(json.utf8))
        }, send: { _, _ in throw URLError(.networkConnectionLost) })
        await store.load()
        let farm = try XCTUnwrap(store.farms?.first)
        store.chosen[farm.tenantSlug] = "u-a"
        let ok = await store.handOver(farm)
        XCTAssertFalse(ok)
        XCTAssertEqual(store.failure["sintetichna"], FarmHandoverText.handoverUnknownStill("Синтетична ферма"),
                       "never «not handed over» without the server saying so")
        XCTAssertTrue(store.unchecked.contains("sintetichna"), "«Провери отново» is offered")
        XCTAssertTrue(store.isUncertain("sintetichna"))
        XCTAssertEqual(store.farms?.count, 3, "the list stays on screen")
        XCTAssertTrue(store.settled.isEmpty)

        // «Провери отново»: read again, and this time it answers, still listed.
        reads.refuse = false
        let checked = await store.checkAgain(farm)
        XCTAssertFalse(checked)
        XCTAssertEqual(store.failure["sintetichna"], FarmHandoverText.handoverFailed)
        XCTAssertFalse(store.unchecked.contains("sintetichna"))
        XCTAssertFalse(store.isUncertain("sintetichna"))

        for text in [FarmHandoverText.handoverUnknown("Синтетична ферма"),
                     FarmHandoverText.handoverUnknownStill("Синтетична ферма"), FarmHandoverText.handoverFailed,
                     FarmHandoverText.noLongerNeeded, FarmHandoverText.why] {
            XCTAssertTrue(UserMessage.isBulgarianSentence(text), text)
        }
        XCTAssertTrue(FarmHandoverText.why.contains("публичната му страница ще бъде свалена"))
    }

    /// A farm that asks for a second factor: said with its name.
    func testAFarmAskingForASecondFactorIsNamed() async throws {
        let store = FarmHandoverStore(read: { [json = answer] in FarmHandoverAPI.decodeFarms(Data(json.utf8)) },
                                      send: { _, _ in
                                          throw APIClient.APIError.http(status: 403, code: "MFA_REQUIRED",
                                                                        message: nil, params: nil, retryAfterSeconds: nil)
                                      })
        await store.load()
        let farm = try XCTUnwrap(store.farms?.first)
        store.chosen[farm.tenantSlug] = "u-a"
        _ = await store.handOver(farm)
        XCTAssertEqual(store.failure["sintetichna"], FarmHandoverText.needsSecondFactor("Синтетична ферма"))
        XCTAssertEqual(store.owesFactor, "sintetichna", "the code is asked for here")
    }

    /// After the code is accepted, the same handover goes again — to the
    /// same person, without asking twice.
    func testAnAcceptedCodeSendsTheSameHandoverAgain() async throws {
        let seen = Seen()
        let store = FarmHandoverStore(read: { [json = answer] in FarmHandoverAPI.decodeFarms(Data(json.utf8)) },
                                      send: { slug, user in
                                          seen.sent.append((slug, user))
                                          if seen.refuse {
                                              seen.refuse = false
                                              throw APIClient.APIError.http(status: 403, code: "MFA_REQUIRED", message: nil,
                                                                            params: nil, retryAfterSeconds: nil)
                                          }
                                          return FarmHandoverAPI.Handover(tenantSlug: slug, newOwnerUserId: user)
                                      })
        await store.load()
        let farm = try XCTUnwrap(store.farms?.first)
        store.chosen[farm.tenantSlug] = "u-a"
        _ = await store.handOver(farm)
        await store.factorAccepted(for: "sintetichna")
        XCTAssertEqual(seen.sent.map(\.1), ["u-a", "u-a"])
        XCTAssertEqual(store.handedOver["sintetichna"], "Иван Тестов")
        XCTAssertNil(store.owesFactor)
        // Nothing to send again a second time.
        await store.factorAccepted(for: "sintetichna")
        XCTAssertEqual(seen.sent.count, 2)
    }

    /// The farm's own code prompt, opened by a screen for a farm it names,
    /// with no farm open; and the freeze's refusal said as a failure.
    func testTheFarmsCodeIsAskedForTheNamedFarm() async {
        let prompt = FarmSecondFactor(listens: false)
        prompt.ask(for: "sintetichna")
        XCTAssertEqual(prompt.owed?.slug, "sintetichna")
        await prompt.submit("123456") { _, _ in
            throw APIClient.APIError.http(status: 403, code: "ACCOUNT_DELETION_PENDING", message: nil, params: nil,
                                          retryAfterSeconds: nil)
        }
        XCTAssertEqual(prompt.error, FarmSecondFactor.Words.frozen)
        XCTAssertTrue(UserMessage.isBulgarianSentence(FarmSecondFactor.Words.frozen))
        await prompt.submit("123456") { _, farm in
            XCTAssertEqual(farm, "sintetichna")
            return FarmSecondFactorAPI.Answer(success: true, remaining: nil)
        }
        XCTAssertNil(prompt.owed)
        XCTAssertEqual(prompt.releases, 1)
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
        let farm = FarmHandoverAPI.Farm(tenantSlug: "sintetichna", farmName: "Синтетична ферма",
                                        otherActiveMembers: 1, candidates: [])
        XCTAssertEqual(DeleteAccountView.confirmMessage(leaving: [farm]),
                       FarmHandoverText.warning("Синтетична ферма") + " " + AccountDeletionText.confirmMessage)
        // `farms.skipWarning` at 4ce82cb0e, word for word.
        XCTAssertEqual(FarmHandoverText.warning("Синтетична ферма"),
                       "Ако продължите, „Синтетична ферма“ ще остане без собственик и никой няма да може да назначи нов.")
        for sentence in [FarmHandoverText.why, FarmHandoverText.mechanisatorCant, FarmHandoverText.confirmMessage,
                         FarmHandoverText.nobodyCan("Опитно поле"),
                         FarmHandoverText.needsSecondFactor("Опитно поле"),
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

        // The handover itself asks once first, naming whom and which farm.
        let step = try source("Agrent/Account/FarmHandover.swift")
        XCTAssertTrue(step.contains("store.confirm(farm)"))
        XCTAssertTrue(step.contains("FarmHandoverText.confirmTitle(name: person.label, farm: asked.farm.farmName)"))

        let pending = try source("Agrent/Auth/DeletionPendingView.swift")
        XCTAssertTrue(pending.contains("FarmHandoverSheet(store: handover)"), "the step from the recovery screen")
    }

    /// #3792 at its merge 4ce82cb0e: the new owner is emailed, and a pending
    /// deletion can't change a mechanisator's role first.
    func testTheFinalWordsAreTheWebs() throws {
        XCTAssertEqual(FarmHandoverText.confirmMessage,
                       "Промяната важи веднага и новият собственик ще получи имейл за нея. "
                       + "Ако после откажете изтриването на профила, тя няма да бъде отменена.")
        XCTAssertEqual(FarmHandoverText.mechanisatorCantPending,
                       "Механизатор не може да стане собственик, а докато профилът Ви чака изтриване, ролите не могат "
                       + "да се променят. За да предадете стопанството на него, първо отменете изтриването, дайте му "
                       + "друга роля от „Членове“ и заявете изтриването отново.")
        XCTAssertTrue(UserMessage.bulgarian["HANDOVER_CANDIDATE_INELIGIBLE"]?
            .contains("не е спрян от груповата проверка на стопанството") == true)
        // The recovery screen's sheet is the pending one; Профил's isn't.
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        let handover = try String(contentsOf: root.appendingPathComponent("Agrent/Account/FarmHandover.swift"), encoding: .utf8)
        XCTAssertTrue(handover.contains("FarmHandoverSections(store: store, pending: true)"))
        let delete = try String(contentsOf: root.appendingPathComponent("Agrent/Account/DeleteAccountView.swift"), encoding: .utf8)
        XCTAssertTrue(delete.contains("FarmHandoverSections(store: handover)"), "positive control")
    }

    /// With two farms the question, the code sheet and the release are still
    /// one each: one modifier on each List, never on `ForEach(farms)` or a
    /// section, whose copies would share one binding.
    func testTwoFarmsShareOneQuestionAndOneCodeSheet() throws {
        let step = SignOutHygieneTests.code(try source("Agrent/Account/FarmHandover.swift"))
        let sections = try XCTUnwrap(step.range(of: "struct FarmHandoverSections: View {"), "positive control")
        let prompts = try XCTUnwrap(step.range(of: "struct FarmHandoverPrompts: ViewModifier {"), "positive control")
        XCTAssertLessThan(sections.lowerBound, prompts.lowerBound, "positive control: the order this reads by")
        let sectionsBody = String(step[sections.upperBound..<prompts.lowerBound])
        // Per-farm announcements are each section's own; these are the list's.
        for once in [".confirmationDialog(", ".sheet(", ".onChange(of: store.owesFactor)", ".onChange(of: factor.releases)"] {
            XCTAssertFalse(sectionsBody.contains(once), "\(once) is in the sections, copied per farm")
            XCTAssertTrue(step[prompts.upperBound...].contains(once), once)
        }
        XCTAssertTrue(step.contains(".pageBackground()\n            .farmHandoverPrompts(store)"), "the recovery sheet's list")
        let delete = SignOutHygieneTests.code(try source("Agrent/Account/DeleteAccountView.swift"))
        XCTAssertTrue(delete.contains(".farmHandoverPrompts(handover)"), "Профил's list")
        XCTAssertEqual(delete.components(separatedBy: ".farmHandoverPrompts(").count - 1, 1)
    }

    /// The question pins whom it named: a choice changed while the code is
    /// asked for is not sent unasked.
    func testTheConfirmedPersonIsTheOneSentAfterTheCode() async throws {
        let (store, seen) = refusingOnce()
        await store.load()
        let farm = try XCTUnwrap(store.farms?.first)
        store.chosen[farm.tenantSlug] = "u-a"
        store.confirm(farm)
        let asked = try XCTUnwrap(store.confirming)
        XCTAssertEqual(asked.userId, "u-a")
        _ = await store.handOver(asked.farm, to: asked.userId)
        store.chosen[farm.tenantSlug] = "u-b"
        await store.factorAccepted(for: "sintetichna")
        XCTAssertEqual(seen.sent.map(\.1), ["u-a", "u-a"], "the re-send went to a person nobody confirmed")
    }

    /// «Не сега», another farm's code, or another farm's release: the
    /// refused handover is not sent on them.
    func testAHandoverIsSentAgainOnlyOnItsOwnFarmsCode() async throws {
        do {
            let (store, seen) = refusingOnce()
            await store.load()
            let farm = try XCTUnwrap(store.farms?.first)
            store.chosen[farm.tenantSlug] = "u-a"
            _ = await store.handOver(farm)
            store.factorDismissed()
            await store.factorAccepted(for: "sintetichna")
            XCTAssertEqual(seen.sent.count, 1, "«Не сега» then a later code sent it unasked")
        }
        do {
            let (store, seen) = refusingOnce()
            await store.load()
            let farms = try XCTUnwrap(store.farms)
            store.chosen[farms[0].tenantSlug] = "u-a"
            _ = await store.handOver(farms[0])
            store.askFactor(for: farms[2])
            XCTAssertEqual(store.owesFactor, "nikoy")
            await store.factorAccepted(for: "nikoy")
            XCTAssertEqual(seen.sent.count, 1, "another farm's code sent the first farm's handover")
        }
        do {
            let (store, seen) = refusingOnce()
            await store.load()
            let farm = try XCTUnwrap(store.farms?.first)
            store.chosen[farm.tenantSlug] = "u-a"
            _ = await store.handOver(farm)
            await store.factorAccepted(for: "nikoy")
            XCTAssertEqual(seen.sent.count, 1, "another farm's release")
            await store.factorAccepted(for: "sintetichna")
            XCTAssertEqual(seen.sent.count, 1, "dropped once another farm's code came")
        }
    }

    /// A list read again keeps a farm handed over on this screen: the server
    /// no longer lists it, and its «вече е собственик» row would vanish.
    func testAReadAgainKeepsTheFarmsDoneHere() async throws {
        let seen = Seen()
        seen.refuse = false
        let json = answer
        let store = FarmHandoverStore(read: {
            guard seen.sent.isEmpty else {
                // Gone once handed over, as the server lists it.
                return FarmHandoverAPI.decodeFarms(Data(json.utf8))?.filter { $0.tenantSlug != "sintetichna" }
            }
            return FarmHandoverAPI.decodeFarms(Data(json.utf8))
        }, send: { slug, user in
            seen.sent.append((slug, user))
            return FarmHandoverAPI.Handover(tenantSlug: slug, newOwnerUserId: user)
        })
        await store.load()
        let farm = try XCTUnwrap(store.farms?.first)
        store.chosen[farm.tenantSlug] = "u-a"
        let ok = await store.handOver(farm)
        XCTAssertTrue(ok)
        await store.reload()
        XCTAssertEqual(store.farms?.map(\.tenantSlug), ["sintetichna", "sama", "nikoy"], "kept in its place")
        XCTAssertEqual(store.handedOver["sintetichna"], "Иван Тестов")
    }

    private func refusingOnce() -> (FarmHandoverStore, Seen) {
        let seen = Seen()
        let json = answer
        let store = FarmHandoverStore(read: { FarmHandoverAPI.decodeFarms(Data(json.utf8)) },
                                      send: { slug, user in
                                          seen.sent.append((slug, user))
                                          if seen.refuse {
                                              seen.refuse = false
                                              throw APIClient.APIError.http(status: 403, code: "MFA_REQUIRED", message: nil,
                                                                            params: nil, retryAfterSeconds: nil)
                                          }
                                          return FarmHandoverAPI.Handover(tenantSlug: slug, newOwnerUserId: user)
                                      })
        return (store, seen)
    }
}
