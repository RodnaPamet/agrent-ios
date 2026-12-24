import XCTest
@testable import Agrent

/// The ЕИК verification status — agri-saas#1355, `FarmProfile.eikVerification`.
///
/// Three things are held here: the four wire values decode and anything else
/// degrades to a case that shows nothing; the copy each state shows; and the
/// DISPUTED line, which the spec says in bold must not read as an accusation.
@MainActor
final class EikStatusTests: XCTestCase {

    // MARK: - Decoding

    private let fields = """
    "producerName":null,"egn":null,"eik":"000000000","urn":null,"address":null,
    "municipality":null,"settlement":null,"agricultureDirectorateCity":null,
    "registrationPlace":null,"registrationEkatte":null,"odbhCity":null,
    "sizeHa":null,"grainProduced":[],"version":3
    """

    private func decode(_ tail: String) async throws -> FarmProfile {
        try await AdminAPI.decodeFarmProfile(from: Data("{\(fields)\(tail)}".utf8))
    }

    func testTheFourDocumentedValuesDecode() async throws {
        let expected: [(String, EikVerification)] = [
            ("NONE", .unclaimed), ("PENDING", .pending),
            ("VERIFIED", .verified), ("DISPUTED", .disputed),
        ]
        for (wire, state) in expected {
            let p = try await decode(#","eikVerification":"\#(wire)""#)
            XCTAssertEqual(p.eikVerification, state, wire)
            XCTAssertEqual(p.eikState, state, wire)
        }
    }

    /// The enum's raw values ARE the spec's four, and nothing else is a wire
    /// value but the lenient fallback.
    func testTheRawValuesAreTheSpecsEnum() {
        XCTAssertEqual(Set(EikVerification.allCases.map(\.rawValue)),
                       ["NONE", "PENDING", "VERIFIED", "DISPUTED", "UNKNOWN"])
    }

    /// A value a later server adds costs the status line, never the screen.
    func testAnUnknownValueDecodesAsUnknownAndTheProfileStillLoads() async throws {
        let p = try await decode(#","eikVerification":"REVOKED""#)
        XCTAssertEqual(p.eikState, .unknown)
        XCTAssertEqual(p.eik, "000000000")
    }

    /// A server from before #1355 omits the key; the spec never says null,
    /// but null is folded the same way rather than trusted not to happen.
    func testAnAbsentOrNullValueIsUnknown() async throws {
        let absent = try await decode("")
        XCTAssertNil(absent.eikVerification)
        XCTAssertEqual(absent.eikState, .unknown)

        let null = try await decode(#","eikVerification":null"#)
        XCTAssertEqual(null.eikState, .unknown)
    }

    /// The A11yShots fixture carries DISPUTED, through the app's own decode.
    func testTheSyntheticFixtureCarriesAStatus() async throws {
        let url = try XCTUnwrap(Bundle(for: Self.self)
            .url(forResource: "admin-farm-profile", withExtension: "json"))
        let p = try await AdminAPI.decodeFarmProfile(from: Data(contentsOf: url))
        XCTAssertEqual(p.eikState, .disputed)
    }

    // MARK: - Copy

    func testTheCopyForEveryState() {
        XCTAssertEqual(EikStatus.text(for: .unclaimed), "Непроверен")
        XCTAssertEqual(EikStatus.text(for: .pending), "В процес на проверка")
        XCTAssertEqual(EikStatus.text(for: .verified), "Проверен")
        XCTAssertEqual(EikStatus.text(for: .disputed),
                       "Не съвпада със съществуващ запис — свържете се с екипа на Agrent.")
        XCTAssertNil(EikStatus.text(for: .unknown))
    }

    /// Colour roles: success for VERIFIED, neutral for NONE and PENDING,
    /// warning — never error — for DISPUTED. And the tick is VERIFIED's alone.
    func testToneAndSymbolPerState() {
        XCTAssertEqual(EikStatus.of(.verified, hasNumber: true)?.tone, .success)
        XCTAssertEqual(EikStatus.of(.verified, hasNumber: true)?.symbol, "checkmark.seal.fill")
        XCTAssertEqual(EikStatus.of(.unclaimed, hasNumber: true)?.tone, .neutral)
        XCTAssertNil(EikStatus.of(.unclaimed, hasNumber: true)?.symbol)
        XCTAssertEqual(EikStatus.of(.pending, hasNumber: false)?.tone, .neutral)
        XCTAssertEqual(EikStatus.of(.disputed, hasNumber: false)?.tone, .warning)
        for state in EikVerification.allCases where state != .verified {
            XCTAssertNotEqual(EikStatus.of(state, hasNumber: true)?.symbol?.contains("checkmark"), true,
                              "\(state) must not wear the verified tick")
        }
    }

    /// Unknown shows nothing; NONE shows nothing without a number; PENDING
    /// and DISPUTED show WITHOUT one, because the server writes `eik` only
    /// at verification and a farm under review has none yet.
    func testWhenNothingIsShown() {
        XCTAssertNil(EikStatus.of(.unknown, hasNumber: true))
        XCTAssertNil(EikStatus.of(.unknown, hasNumber: false))
        XCTAssertNil(EikStatus.of(.unclaimed, hasNumber: false))
        XCTAssertNotNil(EikStatus.of(.pending, hasNumber: false))
        XCTAssertNotNil(EikStatus.of(.disputed, hasNumber: false))

        XCTAssertFalse(EikStatus.showsRow(eik: nil, state: .unclaimed))
        XCTAssertFalse(EikStatus.showsRow(eik: "  ", state: .unknown))
        XCTAssertTrue(EikStatus.showsRow(eik: nil, state: .pending))
        XCTAssertTrue(EikStatus.showsRow(eik: "000000000", state: .unknown))
    }

    // MARK: - DISPUTED is not an accusation

    /// Word STEMS, so every inflection is caught: «оспорен», «оспорено»,
    /// «невалиден», «невалидна»… Each one either says the farmer did
    /// something wrong or that the number is wrong, and the spec allows
    /// neither: the state means only that the claim met an existing verified
    /// claim, which a mistyped digit causes as readily as anything.
    static let accusatory = [
        "оспор", "невалид", "грешн", "погрешн", "фалшив", "измам", "подправ",
        "неверн", "незакон", "нарушен", "злоупотреб", "отхвърл", "отказ",
        "блокир", "чужд", "присвоен", "подозр",
    ]

    func testTheDisputedLineAccusesNobody() throws {
        let line = try XCTUnwrap(EikStatus.text(for: .disputed)).lowercased()
        for stem in Self.accusatory {
            XCTAssertFalse(line.contains(stem), "«\(line)» contains «\(stem)»")
        }
        // Actionable: it names who to contact.
        XCTAssertTrue(line.contains("свържете се"))
        XCTAssertTrue(line.contains("agrent"))
    }

    /// Positive control: the check fires on a line that DOES accuse, so the
    /// green above is a finding and not a list that matches nothing.
    func testTheAccusationCheckCanFail() {
        let bad = "ЕИК е оспорен — номерът е невалиден.".lowercased()
        XCTAssertTrue(Self.accusatory.contains { bad.contains($0) })
    }

    // MARK: - Speech

    /// One sentence: label, the digits one by one, the status.
    func testTheRowIsSpokenAsOneSentence() {
        XCTAssertEqual(EikStatus.spoken(eik: "203912345", state: .verified),
                       "ЕИК 2 0 3 9 1 2 3 4 5, Проверен.")
        XCTAssertEqual(EikStatus.spoken(eik: "203912345", state: .unclaimed),
                       "ЕИК 2 0 3 9 1 2 3 4 5, Непроверен.")
        XCTAssertEqual(EikStatus.spoken(eik: nil, state: .pending),
                       "ЕИК, не е попълнено, В процес на проверка.")
        // Ends in its own full stop; not doubled.
        XCTAssertEqual(EikStatus.spoken(eik: nil, state: .disputed),
                       "ЕИК, не е попълнено, Не съвпада със съществуващ запис — "
                       + "свържете се с екипа на Agrent.")
        // Unknown says the number and nothing about it.
        XCTAssertEqual(EikStatus.spoken(eik: "203912345", state: .unknown),
                       "ЕИК 2 0 3 9 1 2 3 4 5.")
    }

    // MARK: - The save reports it

    /// Since agri-saas #1375 the PUT derives the status as the GET does, so
    /// the store shows the PUT's — the freshest there is. A verification that
    /// landed while the page was open shows on the save, not one GET later.
    func testASaveShowsTheStatusThePutReports() async throws {
        func profile(_ state: EikVerification?, municipality: String? = nil) -> FarmProfile {
            FarmProfile(producerName: nil, eik: "000000000", address: nil,
                        settlement: nil, municipality: municipality,
                        registrationPlace: nil, registrationEkatte: nil,
                        odbhCity: nil, agricultureDirectorateCity: nil,
                        urn: nil, sizeHa: nil, grainProduced: [],
                        version: 3, eikVerification: state)
        }
        let store = AdminStore(
            sendProfile: { body in profile(.verified, municipality: body.text[.municipality] ?? nil) },
            fetchProfile: { throw URLError(.notConnectedToInternet) })
        store.setProfileForTesting(profile(.pending), editable: true)

        let original = try XCTUnwrap(store.profile.value)
        var draft = FarmProfileDraft(original)
        draft[.municipality] = "Ловеч"
        guard case .success(let body) = FarmProfileUpdate.build(original: original, draft: draft) else {
            return XCTFail("the body did not build")
        }
        try await store.saveProfile(body, typed: draft)

        XCTAssertEqual(store.profile.value?.municipality, "Ловеч", "the response did replace the profile")
        XCTAssertEqual(store.profile.value?.eikState, .verified,
                       "the status held before the save was kept over the PUT's")
    }

    // MARK: - Adding one to a farm that has none (agri-saas #3874)

    private final class Sent {
        var eiks: [String] = []
        var refusal: Error?
        /// What the profile reads next; nil is a failed read.
        var next: EikVerification? = .pending
    }

    private func farm(_ state: EikVerification, eik: String? = nil) -> FarmProfile {
        FarmProfile(producerName: "Примерна ферма", eik: eik, address: nil,
                    settlement: nil, municipality: nil,
                    registrationPlace: nil, registrationEkatte: nil,
                    odbhCity: nil, agricultureDirectorateCity: nil,
                    urn: nil, sizeHa: nil, grainProduced: [], version: 1, eikVerification: state)
    }

    private func store(_ sent: Sent, _ state: EikVerification = .unclaimed, eik: String? = nil,
                       editable: Bool = true) -> AdminStore {
        let store = AdminStore(
            fetchProfile: { [self] in
                guard let next = sent.next else { throw URLError(.notConnectedToInternet) }
                return farm(next)
            },
            sendEik: { eik in
                sent.eiks.append(eik)
                if let refusal = sent.refusal { throw refusal }
            })
        store.setProfileForTesting(farm(state, eik: eik), editable: editable)
        return store
    }

    func testOfferedOnlyWithNoNumberAndNoClaim() {
        XCTAssertTrue(self.store(Sent()).mayAddEik)
        XCTAssertTrue(self.store(Sent(), eik: " ").mayAddEik)
        XCTAssertFalse(self.store(Sent(), eik: "000000000").mayAddEik)
        XCTAssertFalse(self.store(Sent(), editable: false).mayAddEik, "the stand-in after a 403")
        for state in EikVerification.allCases where state != .unclaimed {
            XCTAssertFalse(self.store(Sent(), state).mayAddEik, "\(state)")
        }
    }

    /// An ЕГН is ten digits: said here, and never sent.
    func testOnlyAWholeNumberIsSent() {
        XCTAssertTrue(EikSubmission.isComplete("000 000 000"))
        XCTAssertEqual(EikSubmission.cleaned(" 000 000 000 "), "000000000")
        XCTAssertTrue(EikSubmission.isComplete("0000000000000"))
        for wrong in ["", "00000000", "0000000000", "00000000a", "٠٠٠٠٠٠٠٠٠"] {
            XCTAssertFalse(EikSubmission.isComplete(wrong), wrong)
        }
        XCTAssertEqual(EikSubmission.note("0000000000"), EikSubmission.tenDigits)
        XCTAssertNil(EikSubmission.note("000000000"))
    }

    func testAFiledNumberReadsAsUnderReviewAndIsNotOfferedAgain() async {
        let sent = Sent()
        let store = self.store(sent)
        await store.submitEik("000000000")
        XCTAssertEqual(sent.eiks, ["000000000"])
        XCTAssertEqual(store.profile.value?.eikState, .pending)
        XCTAssertNil(store.eikFailure)
        await store.submitEik("000000000")
        XCTAssertEqual(sent.eiks.count, 1)

        let unread = Sent()
        unread.next = nil
        let offline = self.store(unread)
        await offline.submitEik("000000000")
        XCTAssertFalse(offline.mayAddEik, "filed; only the reading after it failed")
    }

    /// The profile decides: PENDING after a lost answer is a filed number.
    func testALostAnswerIsReadFromTheProfile() async {
        let sent = Sent()
        sent.refusal = URLError(.networkConnectionLost)
        let filed = self.store(sent)
        await filed.submitEik("000000000")
        XCTAssertNil(filed.eikFailure)
        XCTAssertFalse(filed.mayAddEik)

        let lost = Sent()
        lost.refusal = URLError(.networkConnectionLost)
        lost.next = .unclaimed
        let notFiled = self.store(lost)
        await notFiled.submitEik("000000000")
        XCTAssertNotNil(notFiled.eikFailure)
        XCTAssertTrue(notFiled.mayAddEik)
        XCTAssertEqual(lost.eiks.count, 1, "never sent twice by itself")
    }

    func testARefusedNumberSaysWhy() async {
        for (code, says) in [("EIK_INVALID", "Това не е валиден ЕИК. Проверете цифрите."),
                             ("INTERNAL", EikSubmission.failed)] {
            let sent = Sent()
            sent.next = .unclaimed
            sent.refusal = APIClient.APIError.http(status: 400, code: code, message: nil)
            let store = self.store(sent)
            await store.submitEik("000000000")
            XCTAssertEqual(store.eikFailure, says)
        }
    }
}
