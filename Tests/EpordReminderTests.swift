import XCTest
@testable import Agrent

/// «Нужно ли е уведомление в ЕПОРД?» on a planned spraying (#822; owner,
/// 2026-12-21): a «Пръскане» task due 3 to 15 Sofia days ahead, not finished,
/// not turned off or put off; «Да» fills the notice from the task's lines.
final class EpordReminderTests: XCTestCase {
    private let now = ISO8601DateFormatter().date(from: "2026-12-21T10:00:00Z")!

    private func inDays(_ days: Int) -> Date {
        EpordReminder.sofia.date(byAdding: .day, value: days, to: now)!
    }

    func testOnlyASprayingInEpordsWindowAsks() {
        func asks(_ days: Int, _ op: FieldOperationType? = .spray, _ status: WorkItemStatus = .open) -> Bool {
            EpordReminder.applies(operation: op, status: status, dueAt: inDays(days), now: now)
        }
        XCTAssertFalse(asks(2), "too soon for ЕПОРД")
        XCTAssertTrue(asks(3))
        XCTAssertTrue(asks(15))
        XCTAssertFalse(asks(16), "ЕПОРД does not take it yet")
        XCTAssertFalse(asks(-1), "a spraying already past")
        XCTAssertFalse(asks(5, .fertilize), "ЕПОРД is for spraying only")
        XCTAssertFalse(asks(5, nil))
        XCTAssertFalse(asks(5, .spray, .closed))
        XCTAssertFalse(asks(5, .spray, .canceled))
        XCTAssertTrue(asks(5, .spray, .inProgress))
        XCTAssertFalse(EpordReminder.applies(operation: .spray, status: .open, dueAt: nil, now: now))
    }

    func testOffAndPutOffSilenceIt() throws {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "EpordReminderTests"))
        defaults.removePersistentDomain(forName: "EpordReminderTests")
        func shows(_ id: String) -> Bool {
            EpordReminder.shows(taskID: id, operation: .spray, status: .open, dueAt: inDays(5), now: now, defaults: defaults)
        }
        XCTAssertTrue(shows("t1"))
        EpordReminder.putOff("t1", defaults: defaults)
        XCTAssertFalse(shows("t1"), "«Не сега» hides it for that task")
        XCTAssertTrue(shows("t2"), "and only for that task")
        defaults.set(true, forKey: EpordReminder.offKey)
        XCTAssertFalse(shows("t2"), "«Не питай повече» hides it everywhere")
        defaults.set(false, forKey: EpordReminder.offKey)
        XCTAssertTrue(shows("t2"), "the «Профил» switch brings it back")
    }

    func testThePrefillTakesEachParcelAndProductOnce() async throws {
        let json = """
        [\(line("l1", parcel: "p1", product: "Хербицид А", dose: "0.25", unit: "л/дка")),
         \(line("l2", parcel: "p2", product: "Хербицид А", dose: "0.25", unit: "л/дка")),
         \(line("l3", parcel: "p1", product: "Инсектицид Б", dose: "75", unit: "мл/ха"))]
        """
        let lines = try await APIClient.shared.decode(Data(json.utf8), as: [OperationLine].self)
        let prefill = EpordReminder.prefill(due: inDays(5), lines: lines)
        XCTAssertEqual(prefill.parcelIds, ["p1", "p2"])
        XCTAssertEqual(prefill.products.map(\.productName), ["Хербицид А", "Инсектицид Б"])
        XCTAssertEqual(prefill.products[0].dosePerDka, 0.25, accuracy: 0.0001)
        XCTAssertEqual(prefill.products[0].doseUnit, "л")
        // Per hectare is a tenth per decare.
        XCTAssertEqual(prefill.products[1].dosePerDka, 7.5, accuracy: 0.0001)
        XCTAssertEqual(prefill.products[1].doseUnit, "мл")
    }

    func testAnUnknownBasisLeavesTheDoseToTheFarmer() {
        let (dose, unit) = EpordReminder.perDecare(3, symbol: "кг/т")
        XCTAssertNil(dose)
        XCTAssertEqual(unit, "кг")
    }

    private func line(_ id: String, parcel: String, product: String, dose: String, unit: String) -> String {
        """
        {"id":"\(id)","status":"PENDING","version":0,"doseValue":"\(dose)",
         "product":{"id":"i_\(product.count)","name":"\(product)"},
         "doseUnit":{"id":"u","symbol":"\(unit)","name":null},
         "parcel":{"id":"\(parcel)","name":"\(parcel)","areaHa":"1.0"},"completedAt":null}
        """
    }

    // MARK: - #831: the library's «Пръскане» and the server's setting

    func testTheLibrarysSprayingAsksToo() {
        XCTAssertTrue(EpordReminder.applies(operation: nil, farmTaskType: "PEST_CONTROL", status: .open, dueAt: inDays(5), now: now),
                      "the task library's «Пръскане» sets no field operation")
        XCTAssertFalse(EpordReminder.applies(operation: nil, farmTaskType: "TILLAGE", status: .open, dueAt: inDays(5), now: now))
        XCTAssertFalse(EpordReminder.applies(operation: nil, farmTaskType: "PEST_CONTROL", status: .open, dueAt: inDays(2), now: now),
                       "still only in ЕПОРД's window")
    }

    func testTheServersAnswerIsTheTruthAndNilLeavesTheDeviceAlone() throws {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "EpordReminderServer"))
        defaults.removePersistentDomain(forName: "EpordReminderServer")
        EpordReminder.adoptServer(false, defaults: defaults)
        XCTAssertTrue(defaults.bool(forKey: EpordReminder.offKey))
        EpordReminder.adoptServer(nil, defaults: defaults)
        XCTAssertTrue(defaults.bool(forKey: EpordReminder.offKey), "an older server says nothing; the device value stands")
        EpordReminder.adoptServer(true, defaults: defaults)
        XCTAssertFalse(defaults.bool(forKey: EpordReminder.offKey))
    }

    @MainActor
    func testTheSwitchWritesTheServerAndPutsItselfBackOnARefusal() async throws {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "EpordReminderSetting"))
        defaults.removePersistentDomain(forName: "EpordReminderSetting")
        var sent: [Bool] = []
        let ok = EpordReminderSetting(defaults: defaults) { sent.append($0); return $0 }
        XCTAssertTrue(ok.on, "on by default")
        await ok.set(false)
        XCTAssertEqual(sent, [false])
        XCTAssertFalse(ok.on)
        XCTAssertTrue(defaults.bool(forKey: EpordReminder.offKey), "the card's cache follows a saved answer")

        struct Refused: Error {}
        let refused = EpordReminderSetting(defaults: defaults) { _ in throw Refused() }
        XCTAssertFalse(refused.on, "starts from the device cache")
        await refused.set(true)
        XCTAssertFalse(refused.on, "a refusal puts the switch back")
        XCTAssertTrue(refused.showsFailure)
        XCTAssertTrue(defaults.bool(forKey: EpordReminder.offKey), "and the cache is untouched")
    }

    func testMeCarriesTheSetting() async throws {
        let json = #"{"user":{"id":"u1","epordReminder":false}}"#
        let me = try await MeAPI.decode(from: Data(json.utf8))
        XCTAssertEqual(me.epordReminder, false)
        let older = try await MeAPI.decode(from: Data(#"{"user":{"id":"u1"}}"#.utf8))
        XCTAssertNil(older.epordReminder)
    }
}
