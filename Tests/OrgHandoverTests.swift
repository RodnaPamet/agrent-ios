import XCTest
@testable import Agrent

/// The organisations a person alone administers, beside their farms, before
/// deleting the account (#1002, agri-saas #3797). Synthetic names only; every
/// write goes through a seam and nothing is sent anywhere.
@MainActor
final class OrgHandoverTests: XCTestCase {

    private final class Seen: @unchecked Sendable {
        var farms: [String] = []
        var orgs: [String] = []
        var reads = 0
    }

    /// A farm and an organisation with ONE slug, on purpose.
    private let answer = #"""
    {"farms":[
      {"tenantSlug":"edno","farmName":"Синтетична ферма","otherActiveMembers":1,
       "candidates":[{"userId":"u-f","name":"Мария Тестова","role":"ADMIN"}]}],
     "organizations":[
      {"orgSlug":"edno","orgName":"Синтетичен съюз","otherMembers":2,"needsSecondFactor":false,
       "candidates":[{"userId":"u-a","name":"Иван Тестов","email":"a@example.invalid"},
                     {"userId":"u-b","name":null,"email":"b@example.invalid"},
                     {"name":"Без номер"}]},
      {"orgSlug":"sam","orgName":" ","otherMembers":0,"needsSecondFactor":false,"candidates":[]},
      {"orgSlug":"kod","orgName":"Съюз с код","otherMembers":3,"needsSecondFactor":true,"candidates":[]},
      {"orgName":"Без адрес"}
     ]}
    """#

    private func rows() throws -> [FarmHandoverAPI.Farm] {
        try XCTUnwrap(FarmHandoverAPI.decodeFarms(Data(answer.utf8)))
    }

    private func store(_ seen: Seen, refusing code: String? = nil, status: Int = 409,
                       goneAfter: Bool = false) -> FarmHandoverStore {
        let json = answer
        return FarmHandoverStore(read: {
            seen.reads += 1
            let all = FarmHandoverAPI.decodeFarms(Data(json.utf8))
            return goneAfter && seen.reads > 1 ? all?.filter { $0.id != "org:edno" } : all
        }, send: { slug, user in
            seen.farms.append("\(slug) \(user)")
            return FarmHandoverAPI.Handover(tenantSlug: slug, newOwnerUserId: user)
        }, sendOrg: { slug, user in
            seen.orgs.append("\(slug) \(user)")
            if let code {
                throw APIClient.APIError.http(status: status, code: code, message: nil, params: nil,
                                              retryAfterSeconds: nil)
            }
        })
    }

    // MARK: - The wire

    func testTheOrganisationsReadAfterTheFarmsAndABadOneCostsOnlyItself() throws {
        let rows = try rows()
        XCTAssertEqual(rows.map(\.id), ["edno", "org:edno", "org:sam", "org:kod"])
        XCTAssertEqual(rows.map(\.isOrganization), [false, true, true, true])
        XCTAssertEqual(rows[1].farmName, "Синтетичен съюз")
        XCTAssertEqual(rows[1].otherActiveMembers, 2)
        XCTAssertEqual(rows[1].candidates.map(\.userId), ["u-a", "u-b"], "an unreadable person costs that person")
        XCTAssertEqual(rows[1].candidates.map { $0.choice(among: rows[1].candidates) },
                       ["Иван Тестов", "Член без име, b@example.invalid"], "no role to say")
        XCTAssertEqual(rows[2].farmName, "sam", "a blank name falls back on the slug")
        XCTAssertTrue(rows[3].needsSecondFactor)
    }

    /// An older server sends none, and an odd value never costs the farms.
    func testNoOrOddOrganisationsLeaveTheFarms() throws {
        let farm = #"{"tenantSlug":"a","farmName":"Ферма","otherActiveMembers":1,"candidates":[]}"#
        for body in [#"{"farms":[\#(farm)]}"#, #"{"farms":[\#(farm)],"organizations":"odd"}"#,
                     #"{"farms":[\#(farm)],"organizations":null}"#] {
            XCTAssertEqual(FarmHandoverAPI.decodeFarms(Data(body.utf8))?.map(\.id), ["a"], body)
        }
    }

    func testTheRequestSaysWhichOrganisationAndWhom() throws {
        let body = try JSONSerialization.jsonObject(with: JSONEncoder().encode(
            FarmHandoverAPI.OrgHandoverBody(orgSlug: "edno", newAdminUserId: "u-a"))) as? [String: String]
        XCTAssertEqual(body, ["orgSlug": "edno", "newAdminUserId": "u-a"])
        XCTAssertEqual(FarmHandoverAPI.orgHandoverPath, "/api/account/deletion/org-handover")
    }

    // MARK: - The store

    /// The organisation's own write, and its state apart from the farm's even
    /// though the two share a slug.
    func testANewAdministratorIsMadeOnlyForTheOrganisation() async throws {
        let seen = Seen()
        let store = store(seen)
        await store.load()
        let org = try XCTUnwrap(store.farms?.first(where: \.isOrganization))
        store.chosen[org.id] = "u-a"
        store.confirm(org)
        let asked = try XCTUnwrap(store.confirming)
        let ok = await store.handOver(asked.farm, to: asked.userId)
        XCTAssertTrue(ok)
        XCTAssertEqual(seen.orgs, ["edno u-a"])
        XCTAssertTrue(seen.farms.isEmpty, "the farm's handover was sent for an organisation")
        XCTAssertEqual(store.handedOver, ["org:edno": "Иван Тестов"])
        XCTAssertEqual(store.unhandedShared.map(\.id), ["edno", "org:kod"], "the farm with the same slug still warns")
        await store.reload()
        XCTAssertEqual(store.farms?.map(\.id), ["edno", "org:edno", "org:sam", "org:kod"])
    }

    /// A definite refusal is said at once, in Bulgarian.
    func testARefusalSaysWhy() async throws {
        let seen = Seen()
        let store = store(seen, refusing: "ORG_HANDOVER_CANDIDATE_INELIGIBLE")
        await store.load()
        let org = try XCTUnwrap(store.farms?.first(where: \.isOrganization))
        store.chosen[org.id] = "u-a"
        let ok = await store.handOver(org)
        XCTAssertFalse(ok)
        XCTAssertEqual(seen.reads, 1, "nothing is read again")
        XCTAssertEqual(store.failure["org:edno"], UserMessage.bulgarian["ORG_HANDOVER_CANDIDATE_INELIGIBLE"])
        for code in ["ORG_NOT_ADMINISTERED", "ORG_HANDOVER_CANDIDATE_INELIGIBLE", "ORG_HANDOVER_INPUT_REQUIRED"] {
            let text = try XCTUnwrap(UserMessage.bulgarian[code], code)
            XCTAssertTrue(UserMessage.isBulgarianSentence(text), text)
        }
    }

    /// `ORG_NOT_ADMINISTERED` may be another device's handover: the list
    /// decides, in the organisation's words.
    func testALostAnswerIsDecidedByTheList() async throws {
        let gone = store(Seen(), refusing: "ORG_NOT_ADMINISTERED", status: 404, goneAfter: true)
        await gone.load()
        let org = try XCTUnwrap(gone.farms?.first(where: \.isOrganization))
        gone.chosen[org.id] = "u-a"
        let settled = await gone.handOver(org)
        XCTAssertTrue(settled)
        XCTAssertTrue(gone.settled.contains("org:edno"))
        XCTAssertFalse(gone.isDone("edno"), "the farm with the same slug is not done")

        let listed = store(Seen(), refusing: "UNAVAILABLE", status: 503)
        await listed.load()
        listed.chosen[org.id] = "u-a"
        let taken = await listed.handOver(org)
        XCTAssertFalse(taken)
        XCTAssertEqual(listed.failure["org:edno"], OrgHandoverText.handoverFailed)
    }

    /// The code is some farm's, and the refusal names none: the sentence says
    /// what to do, no farm's prompt opens, and a list read again drops it.
    func testAnOwedCodeOpensNoFarmsPrompt() async throws {
        let seen = Seen()
        let store = store(seen, refusing: "MFA_REQUIRED", status: 403)
        await store.load()
        let org = try XCTUnwrap(store.farms?.first(where: \.isOrganization))
        store.chosen[org.id] = "u-a"
        _ = await store.handOver(org)
        XCTAssertEqual(store.failure["org:edno"], OrgHandoverText.needsSecondFactor("Синтетичен съюз"))
        XCTAssertNil(store.owesFactor, "an organisation's slug was asked for as a farm's")
        XCTAssertNil(store.retrying)
        await store.reload()
        XCTAssertNil(store.failure["org:edno"])
    }

    // MARK: - The words and the flow

    func testTheQuestionWarnsInTheOrganisationsWords() throws {
        let rows = try rows()
        XCTAssertEqual(DeleteAccountView.confirmMessage(leaving: [rows[0], rows[1]]),
                       FarmHandoverText.warning("Синтетична ферма") + " " + OrgHandoverText.warning("Синтетичен съюз")
                           + " " + AccountDeletionText.confirmMessage)
        let org = rows[1]
        for sentence in [OrgHandoverText.why, OrgHandoverText.confirmMessage, OrgHandoverText.handoverFailed,
                         org.warning, org.alone, org.nobodyCan, org.codeOwed, org.handoverUnknown,
                         org.handoverUnknownStill, org.noLongerNeeded, org.handedOver(to: "Иван Тестов")] {
            XCTAssertTrue(UserMessage.isBulgarianSentence(sentence), sentence)
            XCTAssertFalse(sentence.contains("собственик на"), "a farm's words: \(sentence)")
        }
        XCTAssertEqual(OrgHandoverText.confirmTitle(name: "Иван Тестов", org: "Синтетичен съюз"),
                       "Иван Тестов да стане ли администратор на „Синтетичен съюз“?")
        XCTAssertEqual(org.handOverNames.first, org.handOverLabel, "Voice Control: the Bulgarian name first")
        XCTAssertEqual(A11y.Spoken.continueWithoutAdmin.first, OrgHandoverText.continueWithout)
        XCTAssertEqual(A11y.Spoken.orgHandover.first, OrgHandoverText.open)
    }

    /// The recovery screen's button names organisations only when no farm is
    /// left to hand over, and the delete question's button likewise.
    func testTheButtonsNameWhatIsLeft() async throws {
        let both = store(Seen())
        await both.load()
        XCTAssertFalse(both.opensOnlyOrganizations)
        let json = answer
        let only = FarmHandoverStore(read: {
            FarmHandoverAPI.decodeFarms(Data(json.utf8))?.filter(\.isOrganization)
        })
        await only.load()
        XCTAssertTrue(only.opensOnlyOrganizations)
        XCTAssertEqual(only.shared.map(\.id), ["org:edno", "org:kod"], "one with nobody else is only mentioned")

        func source(_ path: String) throws -> String {
            try String(contentsOf: URL(fileURLWithPath: #filePath).deletingLastPathComponent()
                .deletingLastPathComponent().appendingPathComponent(path), encoding: .utf8)
        }
        let delete = try source("Agrent/Account/DeleteAccountView.swift")
        XCTAssertTrue(delete.contains("struct DeleteAccountView"), "positive control")
        let skip = try XCTUnwrap(delete.range(of: "Button(OrgHandoverText.continueWithout, role: .destructive) {"))
        let send = try XCTUnwrap(delete.range(of: "Task { await delete() }", range: skip.upperBound..<delete.endIndex))
        XCTAssertLessThan(delete.distance(from: skip.upperBound, to: send.lowerBound), 60, "skipping never blocks")
        // Opened again, the list is read again, as the owed code's sentence asks.
        let step = SignOutHygieneTests.code(try source("Agrent/Account/FarmHandover.swift"))
        let sheet = try XCTUnwrap(step.range(of: "struct FarmHandoverSheet: View {"), "positive control")
        XCTAssertTrue(step[sheet.upperBound...].contains(".task { await store.reload() }"))
    }
}
