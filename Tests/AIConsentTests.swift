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
        var farmData: [Bool] = []
        var extra: [String] = []
        var reads = 0
    }

    private func store(
        read: @escaping @MainActor () async throws -> AIConsentState = { throw URLError(.notConnectedToInternet) },
        agree: @escaping @MainActor (String, Bool) async throws -> AIConsentState = { _, _ in
            throw URLError(.notConnectedToInternet)
        },
        withdraw: @escaping @MainActor () async throws -> AIConsentState = { throw URLError(.notConnectedToInternet) },
        agreeExtra: @escaping @MainActor (String) async throws -> AIConsentState = { _ in
            throw URLError(.notConnectedToInternet)
        },
        withdrawExtra: @escaping @MainActor () async throws -> AIConsentState = { throw URLError(.notConnectedToInternet) }
    ) -> AIConsent {
        AIConsent(read: read, agree: agree, withdraw: withdraw, agreeExtra: agreeExtra, withdrawExtra: withdrawExtra,
                  listens: false)
    }

    // MARK: - The wire

    func testTheStateDecodesAsTheServerSendsIt() throws {
        let json = Data("""
        {"consentedAt":"2026-12-22T09:30:00.000Z","version":"2026-12-26","currentVersion":"2026-12-26","provider":"Anthropic","required":false,
         "extraData":{"enabled":true,"consentedAt":"2026-12-22T09:30:00.000Z","version":"2026-12-26"}}
        """.utf8)
        let decoded = try JSONDecoder().decode(AIConsentState.self, from: json)
        XCTAssertFalse(decoded.required)
        XCTAssertEqual(decoded.provider, "Anthropic")
        XCTAssertNotNil(decoded.consentedOn, "the moment is read for «На {date} се съгласихте…»")
        XCTAssertTrue(decoded.wordingIsKnown)
        XCTAssertTrue(decoded.farmDataOn)
    }

    /// A server before the second answer, or an odd one: off, and the first
    /// answer still reads.
    func testTheSecondAnswerIsOptional() throws {
        for extra in ["", #","extraData":null"#, #","extraData":{"enabled":"yes"}"#] {
            let json = Data("""
            {"consentedAt":"2026-12-22T09:30:00.000Z","version":"2026-12-26","currentVersion":"2026-12-26","provider":"Anthropic","required":false\(extra)}
            """.utf8)
            let decoded = try JSONDecoder().decode(AIConsentState.self, from: json)
            XCTAssertFalse(decoded.required, extra)
            XCTAssertNil(decoded.extraData, extra)
            XCTAssertFalse(decoded.farmDataOn, extra)
        }
        // Switch 2 can't read as on while switch 1 is off.
        let off = AIConsentState(consentedAt: nil, version: nil, currentVersion: "2026-12-26", provider: "Anthropic",
                                 required: true, extraData: .init(enabled: true, consentedAt: nil, version: nil))
        XCTAssertFalse(off.farmDataOn)
    }

    func testMeCarriesItAndAnOlderServerDoesNot() throws {
        let with = Data("""
        {"user":{"id":"u1","aiConsent":{"consentedAt":null,"version":null,"currentVersion":"2026-12-26","provider":"Anthropic","required":true,"extraData":{"enabled":false,"consentedAt":null,"version":null}}}}
        """.utf8)
        XCTAssertEqual(try JSONDecoder().decode(CurrentUser.self, from: with).aiConsent?.required, true)
        let without = Data(#"{"user":{"id":"u1"}}"#.utf8)
        XCTAssertNil(try JSONDecoder().decode(CurrentUser.self, from: without).aiConsent,
                     "a server from before the field: unknown, and `AIConsent` reads its own")
    }

    func testTheAgreementIsLiterallyTrueWithThisBuildsVersion() throws {
        func body(_ agree: AIConsentAPI.Agree) throws -> [String: Any]? {
            try JSONSerialization.jsonObject(with: JSONEncoder().encode(agree)) as? [String: Any]
        }
        let plain = try body(AIConsentAPI.Agree(version: AIConsentText.version, extraData: false))
        XCTAssertEqual(plain?["agree"] as? Bool, true)
        XCTAssertEqual(plain?["version"] as? String, "2026-12-26")
        // The server requires it as a boolean: sent when false too.
        XCTAssertEqual(plain?.keys.sorted(), ["agree", "extraData", "version"])
        let second = try JSONSerialization.jsonObject(
            with: JSONEncoder().encode(AIConsentAPI.AgreeExtraData(version: AIConsentText.version))) as? [String: Any]
        XCTAssertEqual(second?.keys.sorted(), ["agree", "version"])
        XCTAssertEqual(try body(AIConsentAPI.Agree(version: AIConsentText.version, extraData: false))?["extraData"]
                       as? Bool, false)
        XCTAssertEqual(try body(AIConsentAPI.Agree(version: AIConsentText.version, extraData: true))?["extraData"]
                       as? Bool, true)
        XCTAssertEqual(AIConsentAPI.path, "/api/account/ai-consent")
        XCTAssertEqual(AIConsentAPI.extraDataPath, "/api/account/ai-consent/extra-data")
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
                                agree: { _, _ in throw URLError(.notConnectedToInternet) },
                                withdraw: { throw URLError(.notConnectedToInternet) })
        let posted = XCTNSNotificationExpectation(name: APIClient.aiConsentNotification)
        APIClient.noteAIConsent(status: 403, code: "AI_CONSENT_REQUIRED",
                                params: ["provider": "Anthropic", "currentVersion": "2026-12-21"])
        await fulfillment(of: [posted], timeout: 60)
        // The observer runs on the main queue: let it.
        for _ in 0..<6000 where !consent.needsConsent { await Task.yield(); try? await Task.sleep(for: .milliseconds(10)) }
        XCTAssertTrue(consent.needsConsent)
    }

    /// The overview refused for the second answer (owner, 2026-12-22): that
    /// answer is off from then on, the first stands, and it is not taken for
    /// the first question.
    func testTheSecondAnswersRefusalTurnsOnlyItOff() async {
        let consent = store()
        consent.adopt(consentState(required: false, farmData: true))
        let first = XCTNSNotificationExpectation(name: APIClient.aiConsentNotification)
        first.isInverted = true
        let posted = XCTNSNotificationExpectation(name: APIClient.aiExtraDataNotification)
        APIClient.noteAIConsent(status: 403, code: "AI_EXTRA_DATA_CONSENT_REQUIRED", params: nil)
        await fulfillment(of: [posted, first], timeout: 0.3)
        consent.refusedFarmData()
        XCTAssertFalse(consent.farmDataOn)
        XCTAssertFalse(consent.needsConsent, "the first answer stands")
        XCTAssertTrue(DashboardView.asksBriefingFarmData(consent), "the overview offers the second answer")
    }

    /// The overview's block: the first question while it is open, the second
    /// while only it is missing, nothing asked while unknown, the overview
    /// once both are yes.
    func testTheOverviewAsksForTheMissingAnswer() {
        let consent = store()
        XCTAssertFalse(DashboardView.asksBriefingFarmData(consent), "unknown asks nothing yet")
        consent.adopt(consentState(required: true))
        XCTAssertFalse(DashboardView.asksBriefingFarmData(consent), "the first question is asked instead")
        consent.adopt(consentState(required: false, farmData: false))
        XCTAssertTrue(DashboardView.asksBriefingFarmData(consent))
        consent.adopt(consentState(required: false, farmData: true))
        XCTAssertFalse(DashboardView.asksBriefingFarmData(consent))
        XCTAssertTrue(consent.farmDataOn, "and the overview is read")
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
        let consent = store(agree: { version, farmData in
            seen.sent.append(version)
            seen.farmData.append(farmData)
            return consentState(required: false)
        })
        consent.adopt(consentState(required: true))
        let ok = await consent.agree(farmData: false)
        XCTAssertTrue(ok)
        XCTAssertEqual(seen.sent, [AIConsentText.version], "the phone's own wording, never the server's echoed")
        XCTAssertEqual(seen.farmData, [false], "the second switch as the person left it, sent explicitly")
        XCTAssertFalse(consent.needsConsent)
        XCTAssertNil(consent.failure)
        consent.adopt(consentState(required: true))
        _ = await consent.agree(farmData: true)
        XCTAssertEqual(seen.farmData, [false, true])
    }

    /// A server still on the older wording: nothing is recorded for a text
    /// this build no longer shows, and the screen says why.
    func testAnOlderWordingOnTheServerIsNotAgreedToEither() async {
        let seen = Seen()
        let consent = store(agree: { version, _ in
            seen.sent.append(version)
            return consentState(required: false)
        }, agreeExtra: { version in
            seen.extra.append(version)
            return consentState(required: false)
        })
        consent.adopt(consentState(required: true, version: "2026-12-21"))
        let r1 = await consent.agree(farmData: true)
        XCTAssertFalse(r1)
        XCTAssertEqual(seen.sent, [])
        XCTAssertEqual(consent.failure, AIConsentText.olderServer)
        consent.adopt(consentState(required: false, version: "2026-12-21"))
        let r2 = await consent.agreeFarmData()
        XCTAssertFalse(r2)
        XCTAssertEqual(seen.extra, [], "nor the second answer")
    }

    func testTheSecondSwitchHasItsOwnWrites() async {
        let seen = Seen()
        let consent = store(agreeExtra: { version in
            seen.extra.append(version)
            return consentState(required: false, farmData: true)
        }, withdrawExtra: {
            seen.extra.append("off")
            return consentState(required: false, farmData: false)
        })
        consent.adopt(consentState(required: true))
        let r3 = await consent.agreeFarmData()
        XCTAssertFalse(r3, "not while the first answer is off")
        XCTAssertEqual(seen.extra, [])
        consent.adopt(consentState(required: false))
        let r4 = await consent.agreeFarmData()
        XCTAssertTrue(r4)
        XCTAssertTrue(consent.state?.farmDataOn ?? false)
        let r5 = await consent.withdrawFarmData()
        XCTAssertTrue(r5)
        XCTAssertFalse(consent.state?.farmDataOn ?? true)
        XCTAssertFalse(consent.needsConsent, "the first answer stays")
        XCTAssertEqual(seen.extra, [AIConsentText.version, "off"])
    }

    func testAFailedSecondSwitchSaysSo() async {
        let consent = store(agreeExtra: { _ in
            throw APIClient.APIError.http(status: 403, code: "AI_CONSENT_REQUIRED", message: nil, params: nil,
                                          retryAfterSeconds: nil)
        })
        consent.adopt(consentState(required: false))
        let r6 = await consent.agreeFarmData()
        XCTAssertFalse(r6)
        XCTAssertEqual(consent.failure, UserMessage.bulgarian["AI_CONSENT_REQUIRED"])
        XCTAssertFalse(consent.state?.farmDataOn ?? true)
        XCTAssertTrue(consent.needsConsent, "the first switch no longer shows as on")
    }

    // MARK: - Review of #894 (coordinator, 2026-12-22)

    /// «Включване» before anything has said what the answer is: read first,
    /// and a read that fails is said, never a silent tap.
    func testTheSecondSwitchReadsFirstAndSaysWhenItCannot() async {
        final class Sent: @unchecked Sendable { var extra = 0 }
        let sent = Sent()
        let offline = store(agreeExtra: { _ in sent.extra += 1; return consentState(required: false, farmData: true) })
        XCTAssertNil(offline.state)
        let r1 = await offline.agreeFarmData()
        XCTAssertFalse(r1)
        XCTAssertEqual(offline.failure, AIConsentText.loadFailed)
        XCTAssertTrue(UserMessage.isBulgarianSentence(AIConsentText.loadFailed))
        XCTAssertEqual(sent.extra, 0)

        let online = store(read: { consentState(required: false) },
                           agreeExtra: { _ in sent.extra += 1; return consentState(required: false, farmData: true) })
        let r2 = await online.agreeFarmData()
        XCTAssertTrue(r2, "positive control: a read that answers lets the write go")
        XCTAssertEqual(sent.extra, 1)
        XCTAssertTrue(online.farmDataOn)
    }

    /// The risk question's facts go only on a FRESH yes: switched off on the
    /// web while the app was open, the phone's stale yes sends nothing.
    func testTheFactsGoOnlyOnAFreshYes() async {
        final class Server: @unchecked Sendable { var farmData = false; var fails = false }
        let server = Server()
        let consent = store(read: {
            if server.fails { throw URLError(.notConnectedToInternet) }
            return consentState(required: false, farmData: server.farmData)
        })
        consent.adopt(consentState(required: false, farmData: true))
        XCTAssertTrue(RiskAnalysisSheet.maySend(consent), "the phone still believes yes")
        let switchedOffElsewhere = await consent.confirmFarmData()
        XCTAssertFalse(switchedOffElsewhere)
        XCTAssertFalse(consent.farmDataOn, "and now knows no")

        server.farmData = true
        let yes = await consent.confirmFarmData()
        XCTAssertTrue(yes, "positive control: a fresh yes")

        server.fails = true
        let unread = await consent.confirmFarmData()
        XCTAssertFalse(unread, "a failed read sends nothing")
        XCTAssertNil(consent.failure, "the sheet says it; the shared failure would greet the person in Профил")
        XCTAssertTrue(consent.readFailed)
        XCTAssertTrue(consent.farmDataOn, "and changes nothing it did not learn")
        XCTAssertTrue(RiskAnalysisSheet.unread(consent, checkFailed: true))
    }

    /// A check cancelled by the sheet closing (or the task id moving) is no
    /// failure: nothing is said, here or later in Профил.
    func testACancelledCheckIsNoFailure() async {
        let consent = store(read: {
            try await Task.sleep(for: .seconds(30))
            return consentState(required: false, farmData: true)
        })
        consent.adopt(consentState(required: false, farmData: true))
        let check = Task { await consent.confirmFarmData() }
        await Task.yield()
        check.cancel()
        let sent = await check.value
        XCTAssertFalse(sent)
        XCTAssertNil(consent.failure)
        XCTAssertFalse(consent.readFailed, "a cancelled read is not a failed one")
    }

    /// The first read of all fails while nothing is known: the sheet says so
    /// and «Опитайте отново» reads again, though `maySend` is still false.
    func testAnUnreadableAnswerIsSaidAndRetried() async {
        final class Server: @unchecked Sendable { var fails = true }
        let server = Server()
        let consent = store(read: {
            if server.fails { throw URLError(.notConnectedToInternet) }
            return consentState(required: false, farmData: true)
        })
        XCTAssertFalse(RiskAnalysisSheet.unread(consent, checkFailed: false), "nothing read yet: nothing said")
        await consent.refreshIfUnknown()
        XCTAssertNil(consent.state)
        XCTAssertTrue(RiskAnalysisSheet.unread(consent, checkFailed: false))
        XCTAssertTrue(RiskAnalysisSheet.asks(consent, checkFailed: false), "said in the intro's place")
        XCTAssertFalse(RiskAnalysisSheet.maySend(consent))

        server.fails = false
        await consent.refreshIfUnknown()
        XCTAssertFalse(RiskAnalysisSheet.unread(consent, checkFailed: false))
        XCTAssertTrue(RiskAnalysisSheet.maySend(consent), "the retry's answer lets the question go")
        let sheet = try? String(contentsOf: Self.source("Agrent/Assistant/RiskAnalysisSheet.swift"), encoding: .utf8)
        XCTAssertTrue(sheet?.contains("if consent.state == nil {\n            Task { await consent.refreshIfUnknown() }") ?? false,
                      "«Опитайте отново» reads again when nothing is known")
    }

    /// A `/me` that started before a consent write never undoes it.
    func testAReadOlderThanAWriteIsNotAdopted() async {
        let consent = store(withdrawExtra: { consentState(required: false, farmData: false) })
        consent.adopt(consentState(required: false, farmData: true))
        let before = consent.writeMark
        let r = await consent.withdrawFarmData()
        XCTAssertTrue(r)
        consent.adopt(consentState(required: false, farmData: true), readAt: before)
        XCTAssertFalse(consent.farmDataOn, "the older read is dropped")
        consent.adopt(consentState(required: false, farmData: true), readAt: consent.writeMark)
        XCTAssertTrue(consent.farmDataOn, "positive control: a read started after the write is adopted")
    }

    /// Turning the second switch on in the sheet sends the risk question and
    /// leaves what the person had typed where it was.
    func testTheRiskQuestionKeepsWhatWasTyped() {
        let store = AssistantStore(ask: { _ in AsyncThrowingStream { $0.finish() } })
        store.draft = "Моят въпрос"
        let sent = RiskAnalysisSheet.ask("Въпрос за полето.", in: store, context: RiskAnalysisSheet.context("p1"))
        XCTAssertTrue(sent)
        XCTAssertEqual(store.draft, "Моят въпрос")
        XCTAssertEqual(store.turns.last?.question, "Въпрос за полето.")
        // An answer still in progress holds it back, and the draft stays.
        let held = RiskAnalysisSheet.ask("Още един.", in: store, context: RiskAnalysisSheet.context("p1"))
        if store.asking {
            XCTAssertFalse(held)
            XCTAssertEqual(store.draft, "Моят въпрос")
        }
    }

    /// The ask is not shown while the answer is still being read.
    func testTheAskWaitsForTheAnswer() {
        let consent = store()
        XCTAssertFalse(RiskAnalysisSheet.asks(consent, checkFailed: false), "unknown: nothing asked yet")
        consent.adopt(consentState(required: false, farmData: false))
        XCTAssertTrue(RiskAnalysisSheet.asks(consent, checkFailed: false))
        consent.adopt(consentState(required: false, farmData: true))
        XCTAssertFalse(RiskAnalysisSheet.asks(consent, checkFailed: false))
        XCTAssertTrue(RiskAnalysisSheet.asks(consent, checkFailed: true), "a failed check asks to try again")
    }

    /// #894 M1: the overview's answer is read, and followed, from the List,
    /// which always exists — never from the block, which is no view at all
    /// until the answer is known (#428).
    func testTheOverviewFollowsTheAnswerFromAViewThatAlwaysExists() throws {
        let view = try read("Agrent/Dashboard/DashboardView.swift")
        let load = try XCTUnwrap(view.range(of: ".task { await store.load() }"), "positive control")
        let chainEnd = try XCTUnwrap(view.range(of: "private var visibleBlockCount"))
        let listChain = view[load.upperBound..<chainEnd.lowerBound]
        XCTAssertTrue(listChain.contains(".task { await aiConsent.refreshIfUnknown() }"))
        XCTAssertTrue(listChain.contains(".onChange(of: aiConsent.farmDataOn)"))
        XCTAssertEqual(view.components(separatedBy: "refreshIfUnknown()").count - 1, 1, "only on the List")
        XCTAssertEqual(view.components(separatedBy: ".onChange(of: aiConsent.farmDataOn)").count - 1, 1)
    }

    /// #894 M3: the second switch is never offered without what it allows.
    func testTheSecondSwitchIsShownWithWhatItAllows() throws {
        let view = try read("Agrent/Account/AIConsentView.swift")
        XCTAssertTrue(view.contains("struct FarmDataSwitchText"), "positive control")
        XCTAssertTrue(view.contains("FarmDataSwitchText()\n                Button {\n                    Task { await consent.agreeFarmData() }"),
                      "«Анализ на риска»'s ask")
        XCTAssertTrue(view.contains("Text(AIConsentText.farmDataBody(state.provider))"), "Профил")
        XCTAssertTrue(view.contains("Text(AIConsentText.farmDataBody(consent.provider))"), "the sheet and the shared text")
        XCTAssertTrue(try read("Agrent/Dashboard/DashboardView.swift").contains("FarmDataSwitchText()"), "«Дом»")
    }

    func testANewerWordingOnTheServerIsNotAgreedToFromAnOlderBuild() async {
        let seen = Seen()
        let consent = store(agree: { version, _ in
            seen.sent.append(version)
            return consentState(required: false)
        })
        consent.adopt(consentState(required: true, version: "2027-03-01"))
        let ok = await consent.agree(farmData: false)
        XCTAssertFalse(ok)
        XCTAssertEqual(seen.sent, [], "nothing recorded for words the person was never shown")
        XCTAssertEqual(consent.failure, AIConsentText.newerWording)
        XCTAssertTrue(consent.needsConsent)
    }

    func testAVersionMismatchFromTheServerIsSaidAndRemembered() async {
        let consent = store(agree: { _, _ in
            throw APIClient.APIError.http(status: 400, code: "AI_CONSENT_VERSION_MISMATCH", message: nil,
                                          params: ["currentVersion": "2027-03-01"], retryAfterSeconds: nil)
        })
        consent.adopt(consentState(required: true))
        let ok = await consent.agree(farmData: false)
        XCTAssertFalse(ok)
        XCTAssertEqual(consent.failure, AIConsentText.newerWording)
        XCTAssertEqual(consent.state?.currentVersion, "2027-03-01")
        XCTAssertFalse(consent.state?.wordingIsKnown ?? true)
    }

    /// The same refusal from a server still on the older wording says the
    /// server is behind, not that the app needs updating.
    func testAMismatchFromAnOlderServerSaysTheServerIsBehind() async {
        let consent = store(agree: { _, _ in
            throw APIClient.APIError.http(status: 400, code: "AI_CONSENT_VERSION_MISMATCH", message: nil,
                                          params: ["currentVersion": "2026-12-21"], retryAfterSeconds: nil)
        })
        consent.adopt(consentState(required: true))
        let ok = await consent.agree(farmData: true)
        XCTAssertFalse(ok)
        XCTAssertEqual(consent.failure, AIConsentText.olderServer)
    }

    func testAFailedAgreementSaysSoAndStaysOff() async {
        let consent = store(agree: { _, _ in
            throw APIClient.APIError.http(status: 500, code: nil, message: nil, params: nil, retryAfterSeconds: nil)
        })
        consent.adopt(consentState(required: true))
        let ok = await consent.agree(farmData: false)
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
        for code in ["AI_CONSENT_REQUIRED", "AI_CONSENT_NOT_GIVEN", "AI_CONSENT_VERSION_MISMATCH",
                     "AI_EXTRA_DATA_CONSENT_REQUIRED"] {
            let text = UserMessage.bulgarian[code]
            XCTAssertNotNil(text, code)
            XCTAssertTrue(text?.hasSuffix(".") ?? false, code)
        }
        XCTAssertEqual(UserMessage.interpolated(code: "AI_CONSENT_REQUIRED", params: ["provider": "Anthropic"]),
                       "Първо дайте съгласие за обработка с изкуствен интелект. Заявката Ви ще бъде изпратена на нашия доставчик на ИИ, Anthropic.")
        XCTAssertNil(UserMessage.interpolated(code: "AI_CONSENT_REQUIRED", params: nil),
                     "without a provider, the table's sentence")
        XCTAssertEqual(UserMessage.interpolated(code: "AI_EXTRA_DATA_CONSENT_REQUIRED", params: ["provider": "Anthropic"]),
                       "Първо включете „Асистентът да вижда данните на стопанството“ в „Профил“ → „Функции с изкуствен интелект“. Тази функция изпраща данни на стопанството на нашия доставчик на ИИ, Anthropic.")
        XCTAssertNil(UserMessage.interpolated(code: "AI_EXTRA_DATA_CONSENT_REQUIRED", params: nil))
        // The sentences #3789 changed before it went live (merge f6a767457).
        // What the paperclip sends, and what the assistant reads of the stock (2026-12-26).
        XCTAssertTrue(AIConsentText.sent[2].hasPrefix("Файл, прикачен към въпрос"))
        XCTAssertTrue(AIConsentText.sent[3].contains("стокова разписка"))
        XCTAssertTrue(AIConsentText.farmDataBody("Anthropic").contains("продуктите в „Склад“ (количествата и цените)"))
        XCTAssertEqual(AIConsentText.sent[4], "Обяснение на предупреждение: културите на блока, времето за последните дни и прогнозата за днес и утре, оставащите подходящи часове за пръскане и самото предупреждение с причините.")
        XCTAssertEqual(AIConsentText.aiLead, "Изпраща се само следното:")
        let body = AIConsentText.farmDataBody("Доставчик")
        XCTAssertEqual(body.components(separatedBy: "Доставчик").count - 1, 2, "the provider is named twice")
        XCTAssertTrue(body.contains("обявите в „Борса“"))
        XCTAssertTrue(body.contains("За да състави бележките, асистентът автоматично изпраща и Вашите съобщения от приключили разговори, включително отпреди да включите настройката."))
        XCTAssertTrue(body.contains("когато отворите „Табло“ (в приложението за телефон: „Дом“)"))
        XCTAssertFalse(body.contains("{provider}"), "positive control: no placeholder left unfilled")
    }

    func testProfileSaysWhenAndToWhom() {
        let day = BgDate.parseInstant("2026-12-21T09:30:00.000Z")
        XCTAssertEqual(AIConsentText.onDescription(date: day), "Включени от " + BgDate.fullEndingSentence(day!))
        XCTAssertEqual(AIConsentText.farmDataOnDescription(date: day), "Включено от " + BgDate.fullEndingSentence(day!))
        XCTAssertEqual(AIConsentText.offDescription("Anthropic"), "Изключени за Вас. Нищо не се изпраща на Anthropic.")
        for text in [AIConsentText.onDescription(date: day), AIConsentText.onDescription(date: nil),
                     AIConsentText.farmDataOnDescription(date: day), AIConsentText.farmDataNeedsAIFirst] {
            XCTAssertTrue(UserMessage.isBulgarianSentence(text), text)
            XCTAssertFalse(text.contains(".."), text)
        }
        let state = AIConsentState(consentedAt: "2026-12-21T09:30:00.000Z", version: "2026-12-26",
                                   currentVersion: "2026-12-26", provider: "Anthropic", required: false,
                                   extraData: .init(enabled: true, consentedAt: "2026-12-21T09:30:00.000Z",
                                                    version: "2026-12-26"))
        XCTAssertEqual(state.farmDataConsentedOn, day)
    }

    /// Both switches start OFF and are never set for the person; the second
    /// waits for the first, and «Запазване» for the first. Read from the
    /// source: a switch's starting state has no runtime hook outside a UI test.
    func testTheSwitchesStartOffAndTheSecondNeedsTheFirst() throws {
        let view = try read("Agrent/Account/AIConsentView.swift")
        XCTAssertTrue(view.contains("struct AIConsentSections"), "positive control")
        XCTAssertTrue(view.contains("@State private var aiOn = false"))
        XCTAssertTrue(view.contains("@State private var farmDataOn = false"))
        XCTAssertTrue(view.contains(".onChange(of: aiOn) { _, on in if !on { farmDataOn = false } }"))
        XCTAssertTrue(view.contains("Toggle(AIConsentText.farmDataSwitch, isOn: $farmDataOn)\n                .disabled(!aiOn)"))
        XCTAssertTrue(view.contains(".disabled(consent.saving || !aiOn)"), "«Запазване» waits for the first switch")
        XCTAssertTrue(view.contains("consent.agree(farmData: farmDataOn)"))
        XCTAssertEqual(AIConsentText.aiSwitch, "Функции с ИИ")
        XCTAssertEqual(AIConsentText.farmDataSwitch, "Асистентът да вижда данните на стопанството")
        for sentence in [AIConsentText.olderServer, AIConsentText.farmDataOff, AIConsentText.farmDataNeedsAI,
                         AIConsentText.farmDataBody("Anthropic"), AIConsentText.intro("Anthropic"),
                         AIConsentText.training("Anthropic"), AIConsentText.change] + AIConsentText.sent {
            XCTAssertTrue(UserMessage.isBulgarianSentence(sentence), sentence)
        }
    }

    // MARK: - Every AI entry point asks first

    private static func source(_ path: String) -> URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent(path)
    }

    private func read(_ path: String) throws -> String {
        try String(contentsOf: Self.source(path), encoding: .utf8)
    }

    // MARK: - Farm facts the app writes itself go on switch 2 only

    /// «Анализ на риска» writes the parcel's crop, area, readings, yields,
    /// work and weeds into the question: farm data, not the person's own
    /// words, so it waits for the second answer — unknown included.
    func testTheRiskQuestionWaitsForTheSecondAnswer() {
        let consent = store()
        XCTAssertFalse(RiskAnalysisSheet.maySend(consent), "unknown is not yes")
        consent.adopt(consentState(required: true, farmData: true))
        XCTAssertFalse(RiskAnalysisSheet.maySend(consent), "switch 1 not given")
        consent.adopt(consentState(required: false, farmData: false))
        XCTAssertFalse(RiskAnalysisSheet.maySend(consent), "switch 1 alone sends no farm facts")
        XCTAssertTrue(consent.farmDataOn == false)
        consent.adopt(consentState(required: false, farmData: true))
        XCTAssertTrue(RiskAnalysisSheet.maySend(consent))
    }

    /// Every place the APP writes a question to the assistant — a store's
    /// draft set in code, or a request built — derived from the source, not
    /// listed from memory. The one built from the person's own draft is
    /// `AssistantStore.send`; every other must wait on `maySend`. A new one
    /// fails here until it is gated or shown to carry no farm data.
    func testEveryQuestionTheAppWritesIsGatedOnTheSecondAnswer() throws {
        let root = Self.source("Agrent")
        let files = try XCTUnwrap(FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil))
            .compactMap { $0 as? URL }.filter { $0.pathExtension == "swift" }
        let writes = try Regex(#"\.draft = |AssistantRequest\("#)
        var found: [String] = []
        for file in files {
            let code = SignOutHygieneTests.code(try String(contentsOf: file, encoding: .utf8))
            guard code.contains("AssistantStore") || code.contains("AssistantRequest(") else { continue }
            guard code.contains(writes) else { continue }
            found.append(file.lastPathComponent)
            if file.lastPathComponent == "AssistantStore.swift" {
                XCTAssertTrue(code.contains("let question = draft.trimmingCharacters"),
                              "AssistantStore builds its request from the person's own draft")
                continue
            }
            XCTAssertTrue(code.contains("Self.maySend(consent)"),
                          "\(file.lastPathComponent) writes a question without waiting for the second answer")
        }
        // Positive control: both known writers were found.
        XCTAssertTrue(found.contains("RiskAnalysisSheet.swift"), "found: \(found)")
        XCTAssertTrue(found.contains("AssistantStore.swift"), "found: \(found)")
        // And the sheet asks for the answer in the question's place.
        let sheet = try read("Agrent/Assistant/RiskAnalysisSheet.swift")
        XCTAssertTrue(sheet.contains("asksFarmData: !asked && Self.asks(consent, checkFailed: checkFailed)"))
        XCTAssertTrue(sheet.contains("guard await consent.confirmFarmData() else {"),
                      "the facts go only on a fresh yes, read right before")
        XCTAssertTrue(try read("Agrent/Assistant/AssistantSheet.swift").contains("AssistantFarmDataAsk(checkAgain: checkAgain)"))
        XCTAssertTrue(try read("Agrent/Account/AIConsentView.swift")
            .contains("Task { await consent.agreeFarmData() }"))
    }

    func testEachAIFeatureIsGated() throws {
        XCTAssertTrue(try read("Agrent/Assistant/AssistantSheet.swift").contains("AIConsentGate(settings: offersSettings ? $showingSettings : nil) { conversation }"),
                      "the assistant, «Анализ на риска» and a past conversation share this sheet")
        XCTAssertTrue(try read("Agrent/Knowledge/PhotoHintView.swift").contains("AIConsentGate { hintSheet }"))
        XCTAssertTrue(try read("Agrent/Assistant/RiskAnalysisSheet.swift").contains("!consent.needsConsent && consent.farmDataOn"),
                      "the risk question is not sent before the person agrees, to both")
        let cost = try read("Agrent/Calculator/NewCostView.swift")
        XCTAssertTrue(cost.contains("if AIConsent.shared.needsConsent {\n            askingAIConsent = true"))
        XCTAssertTrue(try read("Agrent/Documents/DocumentsView.swift")
            .contains("if AIConsent.shared.needsConsent {\n            awaitingConsent = document\n            askingAIConsent = true"),
                      "«Към разходи» asks before an invoice is read")
        XCTAssertTrue(try read("Agrent/Dashboard/DashboardStore.swift")
            .contains("guard wanted.contains(.briefing), AIConsent.shared.farmDataOn else { return }"))
        XCTAssertTrue(try read("Agrent/Account/ProfileView.swift").contains("AIConsentSettings()"))
        // Positive control: the reader sees a file's text at all.
        XCTAssertTrue(try read("Agrent/Assistant/AssistantSheet.swift").contains("struct AssistantSheet"))
        XCTAssertFalse(try read("Agrent/Assistant/AssistantSheet.swift").contains("AIConsentGate { nothing }"))
    }
}

private func consentState(required: Bool, version: String = AIConsentText.version,
                          provider: String = "Anthropic", farmData: Bool = false) -> AIConsentState {
    AIConsentState(consentedAt: required ? nil : "2026-12-22T09:30:00.000Z",
                   version: required ? nil : version, currentVersion: version,
                   provider: provider, required: required,
                   extraData: .init(enabled: farmData, consentedAt: nil, version: nil))
}
