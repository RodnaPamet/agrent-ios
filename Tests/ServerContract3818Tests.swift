import XCTest
@testable import Agrent

/// The codes agri-saas #3818 added or made reachable, said in Bulgarian, and
/// the session-state codes that make queued work wait rather than fail.
/// Synthetic values only.
@MainActor
final class ServerContract3818Tests: XCTestCase {
    private func said(_ status: Int, _ code: String, _ params: [String: String]? = nil) -> String {
        UserMessage.httpText(status: status, code: code, message: "English from the server.", params: params)
    }

    func testEveryNewCodeIsSaidInBulgarian() {
        let codes: [(Int, String)] = [
            (403, "ROLE_PERMISSION_WITHHELD"), (403, "WRITE_FORBIDDEN_FOR_ROLE"), (403, "TASK_EDIT_NOT_PERMITTED"),
            (403, "TREATMENT_EDIT_NOT_PERMITTED"), (403, "TREATMENT_DELETE_NOT_PERMITTED"),
            (413, "CHAT_MEDIA_QUOTA_EXCEEDED"), (400, "TERMINAL_EXPORT_TOO_MANY_PARCELS"), (503, "SERVER_BUSY"),
        ]
        for (status, code) in codes {
            let text = said(status, code)
            XCTAssertNotNil(UserMessage.bulgarian[code], code)
            XCTAssertTrue(UserMessage.isBulgarianSentence(text), "\(code): \(text)")
        }
        // The code wins over the status: a full chat allowance is not a big file.
        XCTAssertNotEqual(said(413, "CHAT_MEDIA_QUOTA_EXCEEDED"), "Файлът е твърде голям.")
        XCTAssertEqual(said(403, "ROLE_PERMISSION_WITHHELD", ["permission": "tasks.edit"]),
                       "Ролята Ви в това стопанство няма това право. Администратор може да го включи.",
                       "the switch's wire name is never said")
    }

    func testTheGPSFileSaysItsLimit() {
        XCTAssertEqual(said(400, "TERMINAL_EXPORT_TOO_MANY_PARCELS", ["max": "500", "count": "612"]),
                       "Файлът за GPS побира до 500 парцела, а тук са 612. Изтеглете го поотделно за всеки блок.")
        XCTAssertEqual(said(400, "TERMINAL_EXPORT_TOO_MANY_PARCELS", ["max": "много"]),
                       UserMessage.bulgarian["TERMINAL_EXPORT_TOO_MANY_PARCELS"], "odd numbers: the table's sentence")
    }

    func testAnUnverifiedFarmsRefusalIsSaid() {
        XCTAssertEqual(AssistantText.refusal("ASSISTANT_FARM_NOT_VERIFIED"),
                       "Ще мога да отговарям, когато стопанството бъде потвърдено. "
                       + "Дотогава функциите с изкуствен интелект не са достъпни за него.")
        XCTAssertNotEqual(AssistantText.refusal("ASSISTANT_FARM_NOT_VERIFIED"), AssistantText.refusal("UNKNOWN"),
                          "positive control: not the generic ending")
    }

    func testQueuedWorkWaitsOnTheSessionGates() {
        for code in ["ENTRA_GROUP_REQUIRED", "AGE_CONFIRMATION_REQUIRED"] {
            XCTAssertTrue(OutboxStore.sessionStateCodes.contains(code), code)
        }
    }
}
