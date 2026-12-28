import XCTest
@testable import Agrent

/// Creating a farm (agrent-ios#179). NOTHING HERE CREATES ONE: the model's
/// check and send are injected closures, and the real `FarmsAPI.create` is
/// never called — a farm made from a test would be a real farm.
@MainActor
final class FarmWizardModelTests: XCTestCase {

    private struct Refused: Error {}

    private func model(
        verdict: FarmsAPI.EikVerdict? = .init(valid: true, looksLikeEgn: false, registryName: "Синтетично ЕООД"),
        created: FarmsAPI.Created? = nil, failure: Error? = nil,
        checked: ((String) -> Void)? = nil, sent: ((FarmsAPI.CreateFarm) -> Void)? = nil
    ) -> FarmWizardModel {
        FarmWizardModel(
            check: { eik in
                checked?(eik)
                guard let verdict else { throw Refused() }
                return verdict
            },
            send: { request in
                sent?(request)
                if let failure { throw failure }
                return created ?? .init(farm: .init(id: "ten_1", slug: "sintetichno-eood-x7", name: request.name),
                                        identityVerification: .pendingReview)
            },
            debounce: .zero)
    }

    /// Waits out the debounced check.
    private func settle(_ model: FarmWizardModel) async throws {
        for _ in 0..<100 where model.eikState == .checking {
            try await Task.sleep(for: .milliseconds(5))
        }
    }

    // MARK: - The walk

    func testTheWalkIsThisPersonsWalk() {
        let company = model()
        company.choose(.company)
        XCTAssertEqual(company.step, .eik)
        XCTAssertEqual(company.walk, [.type, .eik, .name, .done])
        XCTAssertTrue(company.position == (2, 4))

        let individual = model()
        individual.choose(.individual)
        XCTAssertEqual(individual.step, .name, "the физическо лице path asked for an ЕИК")
        XCTAssertTrue(individual.position == (2, 3), "the counter promised a step this person never walks")
    }

    func testBackWalksThePathAndNotPastTheFarm() async {
        let individual = model()
        individual.choose(.individual)
        individual.back()
        XCTAssertEqual(individual.step, .type)

        let done = model()
        done.choose(.individual)
        done.name = "Синтетично стопанство"
        await done.submit()
        XCTAssertEqual(done.step, .done, "positive control: the farm was made")
        done.back()
        XCTAssertEqual(done.step, .done, "back from done would offer to create the farm again")
    }

    // MARK: - The ЕИК

    /// Nothing is asked under nine characters; a ten-digit ЕГН IS asked
    /// about, which is how it is caught.
    func testTheRegisterIsAskedFromNineCharacters() async throws {
        var asked: [String] = []
        let wizard = model(checked: { asked.append($0) })
        wizard.choose(.company)
        wizard.setEik("12345678")
        XCTAssertEqual(wizard.eikState, .idle)
        wizard.setEik(" 1234567890 ")
        try await settle(wizard)
        XCTAssertEqual(asked, ["1234567890"], "sent untrimmed, or not sent at ten digits")
    }

    /// An ЕГН typed by mistake stops the step dead.
    func testAnEgnStopsTheStep() async throws {
        let wizard = model(verdict: .init(valid: false, looksLikeEgn: true, registryName: nil))
        wizard.choose(.company)
        wizard.setEik("8001010000")
        try await settle(wizard)
        XCTAssertEqual(wizard.eikState, .looksLikeEgn)
        XCTAssertFalse(wizard.mayConfirmEik)
        wizard.confirmEik()
        XCTAssertEqual(wizard.step, .eik, "an ЕГН went on to the name step")
    }

    func testAnInvalidEikDoesNotGoOn() async throws {
        let wizard = model(verdict: .init(valid: false, looksLikeEgn: false, registryName: nil))
        wizard.choose(.company)
        wizard.setEik("123456789")
        try await settle(wizard)
        XCTAssertEqual(wizard.eikState, .invalid)
        wizard.confirmEik()
        XCTAssertEqual(wizard.step, .eik)
    }

    func testACheckThatCannotBeMadeSaysSo() async throws {
        let wizard = model(verdict: nil)
        wizard.choose(.company)
        wizard.setEik("123456789")
        try await settle(wizard)
        guard case .failed(let message) = wizard.eikState else {
            return XCTFail("a failed check read as \(wizard.eikState)")
        }
        XCTAssertFalse(message.isEmpty)
        XCTAssertFalse(wizard.mayConfirmEik)
    }

    /// The register's name fills the name step — and never replaces a name
    /// the farmer typed themselves.
    func testTheRegistersNamePrefillsButNeverOverwrites() async throws {
        let wizard = model()
        wizard.choose(.company)
        wizard.setEik("123456789")
        try await settle(wizard)
        XCTAssertEqual(wizard.eikState, .valid(registryName: "Синтетично ЕООД"))
        wizard.confirmEik()
        XCTAssertEqual(wizard.step, .name)
        XCTAssertEqual(wizard.name, "Синтетично ЕООД")

        wizard.back()
        wizard.name = "Моето стопанство"
        wizard.confirmEik()
        XCTAssertEqual(wizard.name, "Моето стопанство", "the farmer's own name was overwritten")
    }

    // MARK: - Whose name is in the field

    /// Invented numbers — none passes the ЕИК checksum — and invented names.
    private let alpha = "111111111", beta = "222222222", unnamed = "333333333", refused = "444444444"

    /// A register that knows two companies, and one number without a name.
    private func registerWizard() -> FarmWizardModel {
        let names = [alpha: "Измислено Алфа ЕООД", beta: "Измислено Бета ООД"]
        let refused = self.refused
        return FarmWizardModel(
            check: { eik in .init(valid: eik != refused, looksLikeEgn: false, registryName: names[eik]) },
            send: { request in .init(farm: .init(id: "ten_1", slug: "izmisleno-x7", name: request.name),
                                     identityVerification: .pendingReview) },
            debounce: .zero)
    }

    /// Types the number and, where the register allows it, says it is theirs.
    private func confirm(_ eik: String, in wizard: FarmWizardModel) async throws {
        while wizard.step != .eik {
            if wizard.step == .type { wizard.choose(.company) } else { wizard.back() }
        }
        wizard.setEik(eik)
        try await settle(wizard)
        wizard.confirmEik()
    }

    /// From whatever step, back to the start and «физическо лице».
    private func becomeIndividual(_ wizard: FarmWizardModel) {
        while wizard.step != .type { wizard.back() }
        wizard.choose(.individual)
    }

    func testANewNumberBringsItsOwnName() async throws {
        let wizard = registerWizard()
        try await confirm(alpha, in: wizard)
        XCTAssertEqual(wizard.name, "Измислено Алфа ЕООД", "positive control")
        try await confirm(beta, in: wizard)
        XCTAssertEqual(wizard.name, "Измислено Бета ООД")
        // The same number again, with a space: nothing moves.
        try await confirm(" \(beta)", in: wizard)
        XCTAssertEqual(wizard.name, "Измислено Бета ООД")
    }

    /// The first company's name does not stay for a number without one — and
    /// the next name found still goes in.
    func testANumberWithoutANameTakesTheOldNameOut() async throws {
        let wizard = registerWizard()
        try await confirm(alpha, in: wizard)
        try await confirm(unnamed, in: wizard)
        XCTAssertEqual(wizard.step, .name)
        XCTAssertEqual(wizard.name, "", "one company's name was offered for another number")
        try await confirm(beta, in: wizard)
        XCTAssertEqual(wizard.name, "Измислено Бета ООД")
    }

    func testANumberTheRegisterRefusesTakesTheOldNameOut() async throws {
        let wizard = registerWizard()
        try await confirm(alpha, in: wizard)
        try await confirm(refused, in: wizard)
        XCTAssertEqual(wizard.eikState, .invalid)
        XCTAssertEqual(wizard.step, .eik)
        becomeIndividual(wizard)
        XCTAssertEqual(wizard.name, "")
    }

    /// A person's own farm does not get the company's name; coming back to
    /// the company brings it back.
    func testANaturalPersonDoesNotGetTheCompanysName() async throws {
        let wizard = registerWizard()
        try await confirm(alpha, in: wizard)
        becomeIndividual(wizard)
        XCTAssertEqual(wizard.name, "")
        wizard.back()
        wizard.choose(.company)
        wizard.confirmEik()
        XCTAssertEqual(wizard.name, "Измислено Алфа ЕООД")
    }

    /// A typed name outlives every number and the change of kind.
    func testATypedNameOutlivesEveryStep() async throws {
        let before = registerWizard()
        before.choose(.individual)
        before.name = "Моето стопанство"
        for eik in [alpha, unnamed, beta, refused, unnamed] {
            try await confirm(eik, in: before)
            XCTAssertEqual(before.name, "Моето стопанство", "lost at \(eik)")
        }
        becomeIndividual(before)
        XCTAssertEqual(before.name, "Моето стопанство")

        // Typed after a number without a name.
        let after = registerWizard()
        try await confirm(unnamed, in: after)
        XCTAssertEqual(after.name, "")
        after.name = "Моето стопанство"
        try await confirm(alpha, in: after)
        XCTAssertEqual(after.name, "Моето стопанство")
        becomeIndividual(after)
        XCTAssertEqual(after.name, "Моето стопанство")
    }

    /// The register's name, changed by the person, is the person's.
    func testAnEditedRegisterNameIsThePersons() async throws {
        let wizard = registerWizard()
        try await confirm(alpha, in: wizard)
        wizard.name = "Измислено Алфа — Север"
        for eik in [alpha, beta, unnamed, refused] {
            try await confirm(eik, in: wizard)
            XCTAssertEqual(wizard.name, "Измислено Алфа — Север", "lost at \(eik)")
        }
        becomeIndividual(wizard)
        XCTAssertEqual(wizard.name, "Измислено Алфа — Север")
    }

    /// The register's name changed and then typed back is a typed name too.
    func testARegisterNameTypedBackIsThePersons() async throws {
        for next in [beta, unnamed] {
            let wizard = registerWizard()
            try await confirm(alpha, in: wizard)
            wizard.name = "Измислено Алфа"
            wizard.name = "Измислено Алфа ЕООД"
            try await confirm(next, in: wizard)
            XCTAssertEqual(wizard.name, "Измислено Алфа ЕООД", "lost at \(next)")
            becomeIndividual(wizard)
            XCTAssertEqual(wizard.name, "Измислено Алфа ЕООД")
        }
    }

    /// The first company's name, typed by hand after its number has gone, is
    /// a typed name like any other.
    func testANameTypedAfterItsNumberHasGoneIsThePersons() async throws {
        let wizard = registerWizard()
        try await confirm(alpha, in: wizard)
        try await confirm(unnamed, in: wizard)
        wizard.name = "Измислено Алфа ЕООД"
        try await confirm(beta, in: wizard)
        XCTAssertEqual(wizard.name, "Измислено Алфа ЕООД")
    }

    /// A field with only spaces has no name to keep.
    func testABlankFieldIsFilled() async throws {
        let wizard = registerWizard()
        wizard.choose(.individual)
        wizard.name = "  "
        try await confirm(alpha, in: wizard)
        XCTAssertEqual(wizard.name, "Измислено Алфа ЕООД")
    }

    /// The server refuses a farm's name over 120 characters: such a name is
    /// shown under the number and not put in the field, as on the web.
    func testANameTooLongForAFarmIsOnlyShown() async throws {
        for (length, filled) in [(120, true), (121, false)] {
            let name = String(repeating: "А", count: length)
            let wizard = model(verdict: .init(valid: true, looksLikeEgn: false, registryName: name))
            try await confirm(alpha, in: wizard)
            XCTAssertEqual(wizard.eikState, .valid(registryName: name))
            XCTAssertEqual(wizard.step, .name)
            XCTAssertEqual(wizard.name, filled ? name : "")
        }
    }

    /// Answers when told to, in the order it is told to.
    @MainActor
    private final class HeldRegister {
        private var waiting: [String: CheckedContinuation<FarmsAPI.EikVerdict, Never>] = [:]

        func check(_ eik: String) async -> FarmsAPI.EikVerdict {
            await withCheckedContinuation { waiting[eik] = $0 }
        }

        /// Waits until the wizard has asked about this number.
        func asked(_ eik: String) async throws {
            for _ in 0..<200 where waiting[eik] == nil { try await Task.sleep(for: .milliseconds(5)) }
            XCTAssertNotNil(waiting[eik], "\(eik) was never asked about")
        }

        func answer(_ eik: String, _ name: String) {
            waiting.removeValue(forKey: eik)?
                .resume(returning: .init(valid: true, looksLikeEgn: false, registryName: name))
        }
    }

    /// The answer for an old number, arriving after the new one's, changes
    /// nothing: not the verdict, not the ЕИК kept, not the name.
    func testASlowAnswerForAnOldNumberIsDropped() async throws {
        let register = HeldRegister()
        let wizard = FarmWizardModel(check: { await register.check($0) }, debounce: .zero)
        wizard.choose(.company)
        wizard.setEik(alpha)
        try await register.asked(alpha)
        wizard.setEik(beta)
        try await register.asked(beta)
        register.answer(beta, "Измислено Бета ООД")
        try await settle(wizard)
        register.answer(alpha, "Измислено Алфа ЕООД")
        try await Task.sleep(for: .milliseconds(50))
        XCTAssertEqual(wizard.eikState, .valid(registryName: "Измислено Бета ООД"))
        XCTAssertEqual(wizard.verifiedEik, beta)
        wizard.confirmEik()
        XCTAssertEqual(wizard.name, "Измислено Бета ООД")
    }

    /// What is said under the number, in the web's words (agri-saas
    /// `farmWizard.eikValidNamed` and `.eikValidUnnamed`). A missing name is
    /// never said to be a missing company: the server does not say which.
    func testTheWordsForANameAndForNone() async throws {
        let wizard = registerWizard()
        wizard.choose(.company)
        wizard.setEik(alpha)
        try await settle(wizard)
        XCTAssertEqual(FarmWizardText.verdict(wizard.eikState), "Валиден ЕИК — Измислено Алфа ЕООД. Вашето ли е?")
        wizard.setEik(unnamed)
        try await settle(wizard)
        XCTAssertEqual(FarmWizardText.verdict(wizard.eikState),
                       "Валиден ЕИК. Не можем да потвърдим името от регистъра.")
        XCTAssertFalse(FarmWizardText.isRefusal(wizard.eikState))
        XCTAssertTrue(wizard.mayConfirmEik)
    }

    // MARK: - The request

    /// «Земеделски стопанин» sends no ЕИК at all — absent, not null — even
    /// if one was typed before switching kind.
    func testTheIndividualPathOmitsTheEik() throws {
        let wizard = model()
        wizard.choose(.company)
        wizard.setEik("123456789")
        wizard.back()
        wizard.choose(.individual)
        wizard.name = "  Синтетично стопанство  "
        XCTAssertEqual(wizard.request, .init(name: "Синтетично стопанство", eik: nil))
        let json = try XCTUnwrap(String(data: JSONEncoder().encode(wizard.request), encoding: .utf8))
        XCTAssertFalse(json.contains("eik"), "eik went out as null: \(json)")

        let company = model()
        company.choose(.company)
        company.setEik(" 123456789 ")
        company.name = "Синтетично ЕООД"
        XCTAssertEqual(company.request, .init(name: "Синтетично ЕООД", eik: "123456789"))
    }

    // MARK: - Creating

    func testACreatedFarmOpensByTheSlugItCameBackWith() async {
        let wizard = model()
        wizard.choose(.individual)
        wizard.name = "Синтетично стопанство"
        await wizard.submit()
        XCTAssertEqual(wizard.step, .done)
        // Its creator is its OWNER (the spec, on the POST): it opens on that
        // role, not on the oldest membership's.
        XCTAssertEqual(wizard.farm, Farm(slug: "sintetichno-eood-x7", name: "Синтетично стопанство",
                                         role: "OWNER"))
        XCTAssertEqual(wizard.created?.identityVerification, .pendingReview)
    }

    /// A person who never declared their age is asked on the last step, and
    /// the declaration lands BEFORE the farm is made, once (agri-saas OD33).
    func testAnUndeclaredPersonDeclaresBeforeTheFarm() async {
        var order: [String] = []
        let wizard = FarmWizardModel(
            check: { _ in .init(valid: true, looksLikeEgn: false, registryName: nil) },
            send: { request in
                order.append("farm")
                return .init(farm: .init(id: "ten_1", slug: "sintetichno-x7", name: request.name),
                             identityVerification: .notRequested)
            },
            debounce: .zero,
            needsAgeDeclaration: true,
            confirmAge: { order.append("age") })
        wizard.choose(.individual)
        wizard.name = "Синтетично стопанство"
        XCTAssertFalse(wizard.maySubmit, "offered before the age was declared")
        await wizard.submit()
        XCTAssertTrue(order.isEmpty)
        wizard.ageDeclared = true
        XCTAssertTrue(wizard.maySubmit)
        await wizard.submit()
        XCTAssertEqual(order, ["age", "farm"])
    }

    /// Control: someone who has declared is not asked, and nothing is sent.
    func testADeclaredPersonIsNotAsked() async {
        var declared = 0
        let wizard = FarmWizardModel(
            check: { _ in .init(valid: true, looksLikeEgn: false, registryName: nil) },
            send: { request in .init(farm: .init(id: "ten_1", slug: "s-x7", name: request.name),
                                     identityVerification: .notRequested) },
            debounce: .zero,
            confirmAge: { declared += 1 })
        wizard.choose(.individual)
        wizard.name = "Синтетично стопанство"
        XCTAssertTrue(wizard.maySubmit)
        await wizard.submit()
        XCTAssertEqual(wizard.step, .done)
        XCTAssertEqual(declared, 0)
    }

    func testABlankNameIsNotSent() async {
        var sends = 0
        let wizard = model(sent: { _ in sends += 1 })
        wizard.choose(.individual)
        wizard.name = "   "
        XCTAssertFalse(wizard.maySubmit)
        await wizard.submit()
        XCTAssertEqual(sends, 0)
    }

    /// A refusal is said in Bulgarian, by its code, on the step it came from.
    func testARefusalIsSaidByItsCode() async {
        let wizard = model(failure: APIClient.APIError.http(
            status: 400, code: "FARM_NAME_NOT_SLUGGABLE", message: nil, params: nil, retryAfterSeconds: nil))
        wizard.choose(.individual)
        wizard.name = "!!!"
        await wizard.submit()
        XCTAssertEqual(wizard.step, .name)
        XCTAssertEqual(wizard.error, UserMessage.httpText(status: 400, code: "FARM_NAME_NOT_SLUGGABLE", message: nil))
        XCTAssertFalse(wizard.needsTerms)
    }

    /// The terms gate is a refusal the farmer can act on, so it is marked.
    func testTheTermsGateIsMarked() async {
        let wizard = model(failure: APIClient.APIError.http(
            status: 403, code: "TERMS_ACCEPTANCE_REQUIRED", message: nil, params: nil, retryAfterSeconds: nil))
        wizard.choose(.individual)
        wizard.name = "Синтетично стопанство"
        await wizard.submit()
        XCTAssertTrue(wizard.needsTerms)
        XCTAssertEqual(wizard.step, .name)
    }
}

/// The farm-creation refusals and the terms gate, as the server sends them
/// since agri-saas #1388 and #1405 (live 2026-10-08): coded, and read AS
/// SENT — the translations that stood in for them are gone.
final class FarmErrorShapeTests: XCTestCase {

    private func envelope(_ json: String) -> APIClient.ErrorEnvelope.Err? {
        APIClient.envelope(from: Data(json.utf8))
    }

    /// The codes `POST /api/me/farms` refuses with — its route's and its
    /// usecase's, read at the deployed agri-saas c08c2be3.
    private let farmCreationCodes = [
        "FARM_NAME_REQUIRED", "FARM_NAME_TOO_LONG", "FARM_NAME_NOT_SLUGGABLE", "FARM_SLUG_UNAVAILABLE",
        "EIK_LOOKS_LIKE_EGN", "EIK_INVALID", "ACCOUNT_HAS_NO_EMAIL", "INVALID_FARM_PAYLOAD",
    ]

    /// `FARM_NAME_TOO_LONG` carries its bound as a NUMBER. Read as strings
    /// only, that failed the whole envelope and the code went with it.
    func testANumberInParamsKeepsTheCodeAndIsQuoted() {
        let err = envelope(#"{"error":{"code":"FARM_NAME_TOO_LONG","message":"That farm name is too long.","requestId":"r","params":{"max":120}}}"#)
        XCTAssertEqual(err?.code, "FARM_NAME_TOO_LONG", "a numeric param cost the code")
        XCTAssertEqual(err?.params?["max"], "120")
        XCTAssertEqual(UserMessage.httpText(status: 400, code: err?.code, message: err?.message, params: err?.params),
                       "Името на стопанството е твърде дълго — до 120 знака.")
        // Without the bound, no number is invented.
        XCTAssertEqual(UserMessage.httpText(status: 400, code: "FARM_NAME_TOO_LONG", message: nil),
                       "Името на стопанството е твърде дълго.")
        // A string still reads as before (`INVALID_TAB_ORDER` sends "12").
        XCTAssertEqual(envelope(#"{"error":{"code":"X","params":{"max":"12"}}}"#)?.params?["max"], "12")
    }

    /// A value that is neither costs that value; params that are not an
    /// object cost the params — never the code.
    func testUnreadableParamsNeverCostTheCode() {
        let odd = envelope(#"{"error":{"code":"FARM_NAME_TOO_LONG","params":{"max":120,"list":[1,2],"flag":true}}}"#)
        XCTAssertEqual(odd?.code, "FARM_NAME_TOO_LONG")
        XCTAssertEqual(odd?.params, ["max": "120"])
        let notAnObject = envelope(#"{"error":{"code":"EIK_INVALID","params":[1,2]}}"#)
        XCTAssertEqual(notAnObject?.code, "EIK_INVALID")
        XCTAssertNil(notAnObject?.params)
        // Nor an odd value in `details`, which costs that value: each of its
        // fields is read on its own since `suggestions` joined them (#323).
        let oddDetails = envelope(#"{"error":{"code":"STALE_DATA","details":{"currentVersion":"seven","expectedVersion":6}}}"#)
        XCTAssertEqual(oddDetails?.code, "STALE_DATA")
        XCTAssertNil(oddDetails?.details?.currentVersion)
        XCTAssertEqual(oddDetails?.details?.expectedVersion, 6)
        // Positive control: readable details are read.
        XCTAssertEqual(envelope(#"{"error":{"code":"STALE_DATA","details":{"currentVersion":7}}}"#)?
            .details?.currentVersion, 7)
    }

    /// The terms gate's 403 is a coded envelope now.
    func testTheTermsGateArrivesCoded() {
        let err = envelope(#"{"error":{"code":"TERMS_ACCEPTANCE_REQUIRED","message":"Terms acceptance required"}}"#)
        XCTAssertEqual(err?.code, "TERMS_ACCEPTANCE_REQUIRED")
        // The bare-string shape still reads as itself (`/api/auth/*`'s 401s).
        XCTAssertEqual(envelope(#"{"error":"invalid_grant"}"#)?.code, "invalid_grant")
    }

    /// Nothing is translated any more: a code in `message` stays prose.
    func testNoCodeIsReadOutOfAMessage() {
        let err = envelope(#"{"error":{"code":"BAD_REQUEST","message":"EIK_LOOKS_LIKE_EGN"}}"#)
        XCTAssertEqual(err?.code, "BAD_REQUEST")
        XCTAssertEqual(err?.message, "EIK_LOOKS_LIKE_EGN")
    }

    /// Every one of them reads in Bulgarian, as a sentence.
    func testEveryFarmRefusalHasBulgarianWords() {
        for code in farmCreationCodes + ["TERMS_ACCEPTANCE_REQUIRED"] {
            let text = UserMessage.httpText(status: 400, code: code, message: nil)
            XCTAssertNotEqual(text, UserMessage.statusText(400), "\(code) has no words of its own")
            XCTAssertTrue(text.hasSuffix("."), "not a sentence: \(text)")
            XCTAssertNil(text.range(of: "[A-Za-z]", options: .regularExpression), "Latin in \(code): \(text)")
        }
    }

    func testTheIdentityResultReadsLenientlyAndNeverAsAcceptance() throws {
        let decode = { (raw: String) in
            try JSONDecoder().decode(FarmsAPI.IdentityVerification.self, from: Data("\"\(raw)\"".utf8))
        }
        XCTAssertEqual(try decode("pending_review"), .pendingReview)
        XCTAssertEqual(try decode("not_requested"), .notRequested)
        XCTAssertEqual(try decode("something_new"), .unknown)
        XCTAssertEqual(FarmWizardText.identityLine(.pendingReview), FarmWizardText.doneIdentityPending)
        XCTAssertEqual(FarmWizardText.identityLine(.unknown), FarmWizardText.doneIdentityNone)
    }
}

/// A farm created on the phone opens with a token that knows it (#297).
/// `FarmsAPI.create` is an outward-facing write nothing in a test may send,
/// so the order is read from the source — with a positive control.
@MainActor
final class NewFarmClaimsTests: XCTestCase {
    func testCreatingAFarmMarksTheTokenThatPredatesIt() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        let farms = SignOutHygieneTests.code(try String(
            contentsOf: root.appendingPathComponent("Agrent/API/FarmsAPI.swift"), encoding: .utf8))
        XCTAssertTrue(farms.contains("static func create(_ farm: CreateFarm)"), "positive control: create moved")
        XCTAssertNotNil(farms.range(
            of: #"let created = try await APIClient\.shared\.post\(farmsPath, body: farm, as: Created\.self\)\s*await APIClient\.shared\.membershipsChanged\(\)\s*return created"#,
            options: .regularExpression),
            "the new farm opens with a token minted before it existed")

        let api = SignOutHygieneTests.code(try String(
            contentsOf: root.appendingPathComponent("Agrent/API/APIClient.swift"), encoding: .utf8))
        XCTAssertNotNil(api.range(
            of: #"func membershipsChanged\(\) \{\s*TokenStore\.updateCurrent \{ \$0\.gainedFarm\(\) \}"#,
            options: .regularExpression),
            "membershipsChanged no longer marks the token")
    }
}
