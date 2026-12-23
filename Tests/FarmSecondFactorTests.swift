import XCTest
@testable import Agrent

/// #689: a farm that owes its second factor is asked for it in the app, for
/// that farm, and released without a new sign-in. The verify call is a seam:
/// a real one spends a rate-limited attempt against a person's authenticator.
@MainActor
final class FarmSecondFactorTests: XCTestCase {

    private func prompt(open farm: String = "ferma-2") -> FarmSecondFactor {
        let p = FarmSecondFactor()
        p.refused(by: farm, open: farm)
        return p
    }

    func testTheFarmIsReadFromAFarmPath() {
        XCTAssertEqual(FarmPath.slug(in: "/api/t/ferma-2/journal?limit=50"), "ferma-2")
        XCTAssertEqual(FarmPath.slug(in: "/api/t/ferma-2"), "ferma-2")
        XCTAssertNil(FarmPath.slug(in: "/api/t//journal"), "an unscoped path names no farm")
        XCTAssertNil(FarmPath.slug(in: "/api/auth/me"), "a person's path is no farm's")
    }

    func testOnlyTheOpenFarmIsAskedAbout() {
        let p = FarmSecondFactor()
        // A background request to another farm — a push registration at launch.
        p.refused(by: "ferma-1", open: "ferma-2")
        XCTAssertNil(p.owed, "no prompt for a farm the person is not looking at")
        p.refused(by: "ferma-2", open: "ferma-2")
        XCTAssertEqual(p.owed?.slug, "ferma-2")
        p.refused(by: nil, open: "ferma-2")
        XCTAssertEqual(p.owed?.slug, "ferma-2", "a refusal naming no farm changes nothing")
    }

    func testAnAcceptedCodeReleasesTheFarmAndRebuildsItsScreens() async {
        let p = prompt()
        final class Seen: @unchecked Sendable { var call: (String, String)? }
        let seen = Seen()
        await p.submit("123456") { code, farm in
            seen.call = (code, farm)
            return .init(success: true, remaining: nil)
        }
        XCTAssertEqual(seen.call?.0, "123456")
        XCTAssertEqual(seen.call?.1, "ferma-2", "the code is checked against THAT farm (agri-saas #3186)")
        XCTAssertNil(p.owed)
        XCTAssertEqual(p.releases, 1)
        XCTAssertNil(p.error)
    }

    func testAWrongCodeSaysHowManyAttemptsAreLeft() async {
        let p = prompt()
        await p.submit("000000") { _, _ in .init(success: false, remaining: 3) }
        XCTAssertEqual(p.owed?.slug, "ferma-2", "still asking")
        XCTAssertEqual(p.error, AppleSignIn.Text.wrongCode(attemptsLeft: 3))
        XCTAssertEqual(p.refusals, 1)
        XCTAssertEqual(p.releases, 0)

        await p.submit("000000") { _, _ in .init(success: false, remaining: nil) }
        XCTAssertEqual(p.error, AppleSignIn.Text.wrongCodeAgain)
    }

    func testARefusedRequestIsSaidInBulgarian() async throws {
        let p = prompt()
        await p.submit("123456") { _, _ in
            throw APIClient.APIError.http(status: 429, code: nil, message: "Too many verification attempts.")
        }
        let error = try XCTUnwrap(p.error)
        XCTAssertFalse(error.contains("Too many"), "the server's English never reaches the person")
        XCTAssertEqual(p.owed?.slug, "ferma-2")
    }

    func testAShortCodeIsNotSent() async {
        let p = prompt()
        final class Count: @unchecked Sendable { var n = 0 }
        let count = Count()
        await p.submit("12345") { _, _ in count.n += 1; return .init(success: true, remaining: nil) }
        XCTAssertEqual(count.n, 0)
    }

    func testAnAnswerForAClosedPromptIsDropped() async {
        let p = prompt()
        await p.submit("123456") { _, _ in
            await MainActor.run { p.reset() }
            return .init(success: true, remaining: nil)
        }
        XCTAssertEqual(p.releases, 0, "a prompt closed while the code was out releases nothing")
    }

    func testTheVerifyRouteIsTheOpenFarms() {
        XCTAssertEqual(FarmSecondFactorAPI.verifyPath(in: "ferma-2"),
                       "/api/t/ferma-2/security/mfa/challenge/verify")
    }

    // MARK: - The cancel's code (agri-saas #3792)

    private typealias E = APIClient.APIError
    /// What `badRequest()` sends: `BAD_REQUEST`, the code of every plain
    /// `ValidationError` (agri-saas `src/lib/errors/types.ts`).
    private let notConfigured = E.http(status: 400, code: "BAD_REQUEST",
                                       message: "MFA not configured. Please set up MFA first.")

    private func cancelPrompt(_ farm: String = "ferma-2") -> FarmSecondFactor {
        let p = FarmSecondFactor(listens: false, purpose: .cancelDeletion)
        p.ask(for: farm)
        return p
    }

    /// The refusals the sheet tells apart, with the ones it must not.
    func testARefusedCodeIsSorted() {
        XCTAssertEqual(FarmSecondFactor.refusal(E.http(status: 429, code: nil, message: nil, retryAfterSeconds: 42)),
                       .wait(42))
        XCTAssertEqual(FarmSecondFactor.refusal(E.http(status: 429, code: nil, message: nil)), .other,
                       "a 429 with no wait has no number to say")
        XCTAssertEqual(FarmSecondFactor.refusal(notConfigured), .notSetUp)
        XCTAssertEqual(FarmSecondFactor.refusal(E.http(status: 400, code: "VALIDATION_ERROR",
                                                       message: "MFA not configured. Please set up MFA first.")),
                       .notSetUp, "whatever the 400's code")
        XCTAssertEqual(FarmSecondFactor.refusal(E.http(status: 400, code: "MFA_NOT_CONFIGURED", message: nil)), .notSetUp,
                       "the follow-up's own code")
        XCTAssertEqual(FarmSecondFactor.refusal(E.http(status: 400, code: "BAD_REQUEST", message: "Invalid code format")),
                       .other, "any other bad request is no missing authenticator")
        XCTAssertEqual(FarmSecondFactor.refusal(E.http(status: 403, code: "ACCOUNT_DELETION_PENDING", message: nil)), .frozen)
        XCTAssertEqual(FarmSecondFactor.refusal(URLError(.timedOut)), .other)
    }

    /// The verify route's limiter sends its wait in the body, not a header.
    func testA429sWaitIsReadFromItsBody() {
        let body = Data(#"{"success":false,"error":"Too many verification attempts.","retryAfterMs":41200}"#.utf8)
        XCTAssertEqual(APIClient.bodyRetryAfter(status: 429, data: body), 42, "rounded up, as the server's own sentence")
        XCTAssertNil(APIClient.bodyRetryAfter(status: 400, data: body), "only a 429 waits")
        XCTAssertNil(APIClient.bodyRetryAfter(status: 429, data: Data(#"{"retryAfterMs":0}"#.utf8)))
        XCTAssertNil(APIClient.bodyRetryAfter(status: 429, data: Data(#"{"retryAfterMs":"soon"}"#.utf8)))
        XCTAssertNil(APIClient.bodyRetryAfter(status: 429, data: Data("<html>".utf8)))
    }

    /// No authenticator for that farm: the cancel's sheet stops asking for a
    /// code and says whom to write to. The farm's own prompt says so in its
    /// own words, and keeps its field.
    func testAFarmWithNoAuthenticatorSaysWhomToWriteTo() async {
        let refusal = notConfigured
        let p = cancelPrompt()
        await p.submit("123456") { _, _ in throw refusal }
        XCTAssertTrue(p.notSetUp)
        XCTAssertNil(p.error, "a sentence under the contact one")
        XCTAssertEqual(p.owed?.slug, "ferma-2", "the sheet stays until «Не сега»")
        p.dismiss()
        p.ask(for: "ferma-3")
        XCTAssertFalse(p.notSetUp, "the next farm starts asking again")

        let farm = prompt()
        await farm.submit("123456") { _, _ in throw refusal }
        XCTAssertFalse(farm.notSetUp, "the farm's own prompt keeps its field")
        XCTAssertEqual(farm.error, FarmSecondFactor.Words.notSetUp, "said, not «Проверете полетата…»")
        XCTAssertTrue(UserMessage.isBulgarianSentence(FarmSecondFactor.Words.notSetUp))
    }

    /// The cancel's sheet uses the web's words for a wrong code; a wait is
    /// said with its seconds on both.
    func testTheCancelsSheetSaysTheWebsWords() async {
        let p = cancelPrompt()
        await p.submit("000000") { _, _ in .init(success: false, remaining: 3) }
        XCTAssertEqual(p.error, AccountSuspensionText.codeWrong)
        await p.submit("000000") { _, _ in throw E.http(status: 429, code: nil, message: nil, retryAfterSeconds: 30) }
        XCTAssertEqual(p.error, "Твърде много опити. Изчакайте 30 сек. и въведете нов код.")

        XCTAssertEqual(AccountSuspensionText.codeNeeded("Синтетична ферма"),
                       "„Синтетична ферма“ изисква код от приложението Ви за кодове. Въведете го, за да отмените изтриването.")
        XCTAssertEqual(AccountSuspensionText.codeNotSetUp("Синтетична ферма"),
                       "„Синтетична ферма“ изисква код, а не сте настроили приложение за кодове, затова изтриването "
                       + "не може да бъде отменено оттук. Свържете се с нас, за да го отменим:")
        XCTAssertEqual(AccountSuspensionText.codeLabel, "Код от приложението")
        XCTAssertEqual(AccountSuspensionText.codeSubmit, "Потвърди кода")
        XCTAssertEqual(AccountSuspensionText.privacyLink, "данни за връзка")
        XCTAssertEqual(FarmSecondFactor.farmName("sintetichna-nyama-takava"), "sintetichna-nyama-takava",
                       "a farm no list has read is named by its slug, as on the web")
    }

    /// An accepted code is remembered for its farm, so a sheet's closing can
    /// tell it from «Не сега»; the next farm asked starts without it.
    func testTheAcceptedFarmIsRemembered() async {
        let p = FarmSecondFactor(listens: false)
        p.ask(for: "ferma-2")
        await p.submit("000000") { _, _ in .init(success: false, remaining: 2) }
        XCTAssertNil(p.released, "a wrong code releases nothing")
        await p.submit("123456") { _, _ in .init(success: true, remaining: nil) }
        XCTAssertEqual(p.released, "ferma-2")
        p.ask(for: "ferma-3")
        XCTAssertNil(p.released)
    }
}
