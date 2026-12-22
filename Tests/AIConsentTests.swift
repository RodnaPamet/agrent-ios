import XCTest
@testable import Agrent

/// #852 (agri-saas #3728): asked once before the first AI feature, off until
/// the person agrees, and withdrawable from Профил. Every write is a seam —
/// nothing here sends an agreement anywhere.
@MainActor
final class AIConsentTests: XCTestCase {

    /// What the seams saw. A class, because the seams are main-actor
    /// closures, which are `Sendable` and may not mutate a captured `var`.
    private final class Seen: @unchecked Sendable {
        var sent: [String] = []
        var reads = 0
    }

    private func store(
        read: @escaping @MainActor () async throws -> AIConsentState = { throw URLError(.notConnectedToInternet) },
        agree: @escaping @MainActor (String) async throws -> AIConsentState = { _ in throw URLError(.notConnectedToInternet) },
        withdraw: @escaping @MainActor () async throws -> AIConsentState = { throw URLError(.notConnectedToInternet) }
    ) -> AIConsent {
        AIConsent(read: read, agree: agree, withdraw: withdraw, listens: false)
    }

    // MARK: - The wire

    func testTheStateDecodesAsTheServerSendsIt() throws {
        let json = Data("""
        {"consentedAt":"2026-12-21T09:30:00.000Z","version":"2026-12-21","currentVersion":"2026-12-21","provider":"Anthropic","required":false}
        """.utf8)
        let decoded = try JSONDecoder().decode(AIConsentState.self, from: json)
        XCTAssertFalse(decoded.required)
        XCTAssertEqual(decoded.provider, "Anthropic")
        XCTAssertNotNil(decoded.consentedOn, "the moment is read for «На {date} се съгласихте…»")
        XCTAssertTrue(decoded.wordingIsKnown)
    }

    func testMeCarriesItAndAnOlderServerDoesNot() throws {
        let with = Data("""
        {"user":{"id":"u1","aiConsent":{"consentedAt":null,"version":null,"currentVersion":"2026-12-21","provider":"Anthropic","required":true}}}
        """.utf8)
        XCTAssertEqual(try JSONDecoder().decode(CurrentUser.self, from: with).aiConsent?.required, true)
        let without = Data(#"{"user":{"id":"u1"}}"#.utf8)
        XCTAssertNil(try JSONDecoder().decode(CurrentUser.self, from: without).aiConsent,
                     "a server from before the field: unknown, and `AIConsent` reads its own")
    }

    func testTheAgreementIsLiterallyTrueWithThisBuildsVersion() throws {
        let body = try JSONSerialization.jsonObject(
            with: JSONEncoder().encode(AIConsentAPI.Agree(version: AIConsentText.version))) as? [String: Any]
        XCTAssertEqual(body?["agree"] as? Bool, true)
        XCTAssertEqual(body?["version"] as? String, "2026-12-21")
        XCTAssertEqual(AIConsentAPI.path, "/api/account/ai-consent")
    }

    // MARK: - The state

    func testUnknownIsNotARefusal() {
        let consent = store()
        XCTAssertNil(consent.state)
        XCTAssertFalse(consent.needsConsent, "the request goes, and the server answers for itself")
        consent.adopt(consentState(required: true))
        XCTAssertTrue(consent.needsConsent)
        consent.adopt(consentState(required: false))
        XCTAssertFalse(consent.needsConsent)
    }

    func testARefusalAsksAndKeepsTheServersProvider() {
        let consent = store()
        consent.adopt(consentState(required: false))
        consent.refused(provider: "Anthropic", currentVersion: "2026-12-21")
        XCTAssertTrue(consent.needsConsent)
        XCTAssertEqual(consent.provider, "Anthropic")
        XCTAssertEqual(consent.state?.currentVersion, "2026-12-21")
    }

    func testTheRefusalReachesTheStoreFromAnyRoute() async {
        let consent = AIConsent(read: { throw URLError(.notConnectedToInternet) },
                                agree: { _ in throw URLError(.notConnectedToInternet) },
                                withdraw: { throw URLError(.notConnectedToInternet) })
        let posted = XCTNSNotificationExpectation(name: APIClient.aiConsentNotification)
        APIClient.noteAIConsent(status: 403, code: "AI_CONSENT_REQUIRED",
                                params: ["provider": "Anthropic", "currentVersion": "2026-12-21"])
        await fulfillment(of: [posted], timeout: 60)
        // The observer runs on the main queue: let it.
        for _ in 0..<6000 where !consent.needsConsent { await Task.yield(); try? await Task.sleep(for: .milliseconds(10)) }
        XCTAssertTrue(consent.needsConsent)
    }

    func testOnlyThatRefusalIsAConsentQuestion() {
        let other = XCTNSNotificationExpectation(name: APIClient.aiConsentNotification)
        other.isInverted = true
        APIClient.noteAIConsent(status: 403, code: "AI_BUDGET_EXCEEDED", params: nil)
        APIClient.noteAIConsent(status: 400, code: "AI_CONSENT_REQUIRED", params: nil)
        wait(for: [other], timeout: 0.2)
    }

    // MARK: - Agreeing and withdrawing

    func testAgreeingSendsThisBuildsWordingAndTurnsTheFeaturesOn() async {
        let seen = Seen()
        let consent = store(agree: { version in
            seen.sent.append(version)
            return consentState(required: false)
        })
        consent.adopt(consentState(required: true))
        let ok = await consent.agree()
        XCTAssertTrue(ok)
        XCTAssertEqual(seen.sent, [AIConsentText.version], "the phone's own wording, never the server's echoed")
        XCTAssertFalse(consent.needsConsent)
        XCTAssertNil(consent.failure)
    }

    func testANewerWordingOnTheServerIsNotAgreedToFromAnOlderBuild() async {
        let seen = Seen()
        let consent = store(agree: { version in
            seen.sent.append(version)
            return consentState(required: false)
        })
        consent.adopt(consentState(required: true, version: "2027-03-01"))
        let ok = await consent.agree()
        XCTAssertFalse(ok)
        XCTAssertEqual(seen.sent, [], "nothing recorded for words the person was never shown")
        XCTAssertEqual(consent.failure, AIConsentText.newerWording)
        XCTAssertTrue(consent.needsConsent)
    }

    func testAVersionMismatchFromTheServerIsSaidAndRemembered() async {
        let consent = store(agree: { _ in
            throw APIClient.APIError.http(status: 400, code: "AI_CONSENT_VERSION_MISMATCH", message: nil,
                                          params: ["currentVersion": "2027-03-01"], retryAfterSeconds: nil)
        })
        consent.adopt(consentState(required: true))
        let ok = await consent.agree()
        XCTAssertFalse(ok)
        XCTAssertEqual(consent.failure, UserMessage.bulgarian["AI_CONSENT_VERSION_MISMATCH"])
        XCTAssertEqual(consent.state?.currentVersion, "2027-03-01")
        XCTAssertFalse(consent.state?.wordingIsKnown ?? true)
    }

    func testAFailedAgreementSaysSoAndStaysOff() async {
        let consent = store(agree: { _ in
            throw APIClient.APIError.http(status: 500, code: nil, message: nil, params: nil, retryAfterSeconds: nil)
        })
        consent.adopt(consentState(required: true))
        let ok = await consent.agree()
        XCTAssertFalse(ok)
        XCTAssertEqual(consent.failure, AIConsentText.failed)
        XCTAssertTrue(consent.needsConsent)
        consent.clearFailure()
        XCTAssertNil(consent.failure, "«Не сега» takes the failure with it")
    }

    func testWithdrawingTurnsTheFeaturesOff() async {
        let consent = store(withdraw: { consentState(required: true) })
        consent.adopt(consentState(required: false))
        let ok = await consent.withdraw()
        XCTAssertTrue(ok)
        XCTAssertTrue(consent.needsConsent)
    }

    func testAFailedWithdrawalSaysSoAndChangesNothing() async {
        let consent = store(withdraw: {
            throw APIClient.APIError.http(status: 500, code: nil, message: nil, params: nil, retryAfterSeconds: nil)
        })
        consent.adopt(consentState(required: false))
        let ok = await consent.withdraw()
        XCTAssertFalse(ok)
        XCTAssertEqual(consent.failure, AIConsentText.settingFailed)
        XCTAssertFalse(consent.needsConsent)
    }

    func testOurOwnReadOnlyWhenNothingHasSaid() async {
        let seen = Seen()
        let consent = store(read: {
            seen.reads += 1
            return consentState(required: true)
        })
        await consent.refreshIfUnknown()
        await consent.refreshIfUnknown()
        XCTAssertEqual(seen.reads, 1)
        XCTAssertTrue(consent.needsConsent)
    }

    func testSignOutForgetsTheAnswer() {
        let consent = store()
        consent.adopt(consentState(required: false))
        consent.reset()
        XCTAssertNil(consent.state)
        let reset = try? String(contentsOf: Self.source("Agrent/Auth/SessionReset.swift"), encoding: .utf8)
        XCTAssertTrue(reset?.contains("AIConsent.shared.reset()") ?? false)
    }

    // MARK: - The words

    func testTheErrorsAreSaidInBulgarian() {
        for code in ["AI_CONSENT_REQUIRED", "AI_CONSENT_NOT_GIVEN", "AI_CONSENT_VERSION_MISMATCH"] {
            let text = UserMessage.bulgarian[code]
            XCTAssertNotNil(text, code)
            XCTAssertTrue(text?.hasSuffix(".") ?? false, code)
        }
        XCTAssertEqual(UserMessage.interpolated(code: "AI_CONSENT_REQUIRED", params: ["provider": "Anthropic"]),
                       "Първо дайте съгласие за обработка с изкуствен интелект. Заявката Ви ще бъде изпратена на нашия доставчик на ИИ, Anthropic.")
        XCTAssertNil(UserMessage.interpolated(code: "AI_CONSENT_REQUIRED", params: nil),
                     "without a provider, the table's sentence")
    }

    func testProfileSaysWhenAndToWhom() {
        let day = BgDate.parseInstant("2026-12-21T09:30:00.000Z")
        XCTAssertEqual(AIConsentText.onDescription(date: day, provider: "Anthropic"),
                       "На \(BgDate.full(day!)) се съгласихте заявките Ви към ИИ да се изпращат на Anthropic.")
        XCTAssertEqual(AIConsentText.offDescription("Anthropic"),
                       "Функциите с ИИ са изключени за Вас. Нищо не се изпраща на Anthropic.")
    }

    // MARK: - Every AI entry point asks first

    private static func source(_ path: String) -> URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent(path)
    }

    private func read(_ path: String) throws -> String {
        try String(contentsOf: Self.source(path), encoding: .utf8)
    }

    func testEachAIFeatureIsGated() throws {
        XCTAssertTrue(try read("Agrent/Assistant/AssistantSheet.swift").contains("AIConsentGate { conversation }"),
                      "the assistant, «Анализ на риска» and a past conversation share this sheet")
        XCTAssertTrue(try read("Agrent/Knowledge/PhotoHintView.swift").contains("AIConsentGate { hintSheet }"))
        XCTAssertTrue(try read("Agrent/Assistant/RiskAnalysisSheet.swift").contains("!consent.needsConsent"),
                      "the risk question is not sent before the person agrees")
        let cost = try read("Agrent/Calculator/NewCostView.swift")
        XCTAssertTrue(cost.contains("if AIConsent.shared.needsConsent {\n            askingAIConsent = true"))
        XCTAssertTrue(try read("Agrent/Dashboard/DashboardStore.swift")
            .contains("guard wanted.contains(.briefing), !AIConsent.shared.needsConsent else { return }"))
        XCTAssertTrue(try read("Agrent/Account/ProfileView.swift").contains("AIConsentSettings()"))
        // Positive control: the reader sees a file's text at all.
        XCTAssertTrue(try read("Agrent/Assistant/AssistantSheet.swift").contains("struct AssistantSheet"))
        XCTAssertFalse(try read("Agrent/Assistant/AssistantSheet.swift").contains("AIConsentGate { nothing }"))
    }
}

private func consentState(required: Bool, version: String = AIConsentText.version,
                          provider: String = "Anthropic") -> AIConsentState {
    AIConsentState(consentedAt: required ? nil : "2026-12-21T09:30:00.000Z",
                   version: required ? nil : version, currentVersion: version,
                   provider: provider, required: required)
}
