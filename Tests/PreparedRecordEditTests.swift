import XCTest
@testable import Agrent

/// The assistant's changes laid over an expense, a product and a diary record
/// (#907): what reaches the fields, what is said about each, and what is sent.
final class PreparedRecordEditTests: XCTestCase {
    private typealias Change = AssistantProposal.FieldChange

    private func object(_ value: some Encodable) throws -> NSDictionary {
        try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(value)) as? NSDictionary)
    }

    // MARK: - An expense

    private func cost() throws -> CostEntry {
        try APIClientTestDecoder.decode(CostEntry.self, from: #"{"id":"c1","category":"FUEL","amount":"120.5","currency":"EUR","incurredOn":"2026-12-10T00:00:00.000Z","supplier":"Доставчик А","description":"Нафта","createdAt":"2026-12-10T08:00:00.000Z","updatedAt":"2026-12-10T08:00:00.000Z"}"#)
    }

    func testAnExpenseSendsOnlyWhatChanged() throws {
        let edit = CostEdit(try cost(), proposed: [
            Change(field: "amount", from: .number(120.5), to: .number(150)),
            Change(field: "supplier", from: .text("Доставчик А"), to: .empty),
        ])
        XCTAssertEqual(edit.proposed.all.map(\.id), ["amount", "supplier"])
        XCTAssertNil(edit.problem)
        XCTAssertEqual(try object(edit.patch), ["amount": 150, "supplier": NSNull()])
    }

    func testAnUntouchedExpenseSendsNothing() throws {
        XCTAssertTrue(CostEdit(try cost()).patch.isEmpty)
    }

    func testAnAmountSomebodyChangedInBetweenStays() throws {
        let edit = CostEdit(try cost(), proposed: [Change(field: "amount", from: .number(100), to: .number(150))])
        XCTAssertTrue(edit.patch.isEmpty)
        XCTAssertEqual(edit.proposed.all.map(\.isStale), [true])
    }

    func testAnExpenseOfNothingIsRefused() throws {
        XCTAssertNotNil(CostEdit(try cost(), proposed: [Change(field: "amount", to: .number(0))]).problem)
    }

    // MARK: - A product

    private func product(category: String = "FERTILIZER", quarantine: String = "null") throws -> ProductDetail {
        try APIClientTestDecoder.decode(ProductDetail.self, from: #"{"id":"i1","name":"Тор А","category":"\#(category)","reorderLevel":"50","quarantinePeriodDays":\#(quarantine)}"#)
    }

    func testAMinimumIsChangedOrCleared() throws {
        let changed = ProductEdit(try product(), proposed: [
            Change(field: "minimumStock", from: .number(50), to: .number(200)),
        ], unitSymbol: "кг")
        XCTAssertEqual(try object(changed.patch), ["reorderLevel": 200])
        XCTAssertFalse(changed.asksQuarantine)

        let cleared = ProductEdit(try product(), proposed: [Change(field: "minimumStock", from: .number(50), to: .empty)])
        XCTAssertEqual(try object(cleared.patch), ["reorderLevel": NSNull()])
        XCTAssertNil(cleared.problem)
    }

    func testAnUntouchedProductSendsNothing() throws {
        XCTAssertTrue(ProductEdit(try product()).patch.isEmpty)
    }

    func testAPesticideKeepsAQuarantine() throws {
        let edit = ProductEdit(try product(category: "PESTICIDE", quarantine: "30"),
                               proposed: [Change(field: "quarantineDays", from: .number(30), to: .empty)])
        XCTAssertNotNil(edit.problem)
    }

    // MARK: - A diary record

    private func treatment(kind: String = "SPRAY") -> TreatmentCorrection.Draft {
        TreatmentCorrection.Draft(TreatmentDefinition(
            treatmentGroupId: "tg_1", version: 4, kind: kind, occurredOn: "2026-09-16",
            applicationTechnique: "boom", targetNote: "Плевели", productItemId: "itm_a", productName: "Препарат А",
            pppRegistrationNo: nil, doseValue: Decimal(string: "0.15")!, doseUnitId: "u_l", doseUnitSymbol: "л/дка",
            waterRateValue: nil, waterRateUnitSymbol: nil, quarantinePeriodDays: 30, phenophase: nil,
            lines: [.init(parcelId: "p1", parcelName: "Парцел 1", locationId: "b1", treatedAreaHa: nil),
                    .init(parcelId: "p2", parcelName: "Парцел 2", locationId: "b1", treatedAreaHa: nil)]),
            unitSymbol: nil)
    }

    private func catalogue() throws -> [InputItem] {
        try JSONDecoder().decode([InputItem].self, from: Data(#"[{"id":"itm_a","name":"Препарат А","category":"PESTICIDE","defaultUnit":null,"createdByUserId":"u"},{"id":"itm_b","name":"Препарат Б","category":"PESTICIDE","defaultUnit":null,"createdByUserId":"u"}]"#.utf8))
    }

    func testATreatmentTakesTheChangesByIdentifier() throws {
        var draft = treatment()
        let lines = draft.apply([
            Change(field: "productName", from: .text("Препарат А"), to: .text("Препарат Б")),
            Change(field: "dose", from: .number(Decimal(string: "0.15")!), to: .number(Decimal(string: "0.2")!)),
            Change(field: "date", from: .text("2026-09-16"), to: .text("2026-09-17")),
            Change(field: "removeParcels", parcels: [.init(id: "p2", label: "Парцел 2")]),
        ], units: [], catalogue: try catalogue())
        XCTAssertFalse(lines.all.contains(where: \.isStale))
        XCTAssertEqual(draft.body.productItemId, "itm_b")
        XCTAssertEqual(draft.dose, Decimal(string: "0.2"))
        XCTAssertEqual(draft.day, "2026-09-17")
        XCTAssertEqual(draft.chosen, ["p1"])
        XCTAssertEqual(draft.problems(), [])
    }

    func testAProductOutsideTheCatalogueCannotBeSaved() throws {
        var draft = treatment()
        _ = draft.apply([Change(field: "productName", to: .text("Непознат"))], units: [], catalogue: try catalogue())
        XCTAssertFalse(draft.problems().isEmpty)
    }

    /// Said rather than dropped in silence: the person would take it for done.
    func testWhatTheFormDoesNotHaveIsSaid() {
        var draft = treatment()
        let lines = draft.apply([
            Change(field: "waterRate", to: .number(30)),
            Change(field: "doseUnitLabel", to: .text("кофи")),
            Change(field: "addParcels", parcels: [.init(id: "p9", label: "Парцел 9")]),
        ], units: [], catalogue: nil)
        XCTAssertEqual(lines.all.map(\.isStale), [true, true, true])
        XCTAssertEqual(draft.chosen, ["p1", "p2"])
        XCTAssertEqual(draft.changed, [])
    }

    func testAHarvestTakesItsQuantity() {
        var draft = ActivityCorrection.Draft(ActivityDefinition(
            treatmentGroupId: "tg_1", version: 3, kind: "HARVEST", occurredOn: "2026-09-08", harvestKg: 4200, lines: []))
        let lines = draft.apply([Change(field: "harvestKg", from: .number(4200), to: .number(4500))])
        XCTAssertEqual(draft.harvestText, "4500")
        XCTAssertEqual(lines.all.map(\.isStale), [false])
    }

    // MARK: - What the server sends

    private func proposal(_ draft: String) throws -> AssistantProposal {
        try JSONDecoder().decode(AssistantProposal.self, from: Data(#"{"kind":"change","draft":\#(draft)}"#.utf8))
    }

    func testDecodesADiaryChangeWithItsParcels() throws {
        let proposal = try proposal(#"{"subject":"diary_record","recordId":"tg_1","recordKind":"treatment","label":"Пръскане","version":4,"changes":[{"field":"addParcels","parcels":[{"id":"p1","label":"Парцел 1"}]}]}"#)
        guard case .change(let fields)? = proposal.draft else { return XCTFail("no change draft") }
        XCTAssertEqual(fields.recordKind, .treatment)
        XCTAssertEqual(fields.changes.first?.parcels?.map(\.id), ["p1"])
        XCTAssertNil(fields.changes.first?.to)
    }

    func testADiaryChangeOfAnUnknownKindHasNoButton() throws {
        let proposal = try proposal(#"{"subject":"diary_record","recordId":"tg_1","recordKind":"other","label":"Запис","changes":[{"field":"date","to":"2026-09-17"}]}"#)
        XCTAssertFalse(proposal.opensForm)
    }

    func testDecodesACount() throws {
        let proposal = try proposal(#"{"subject":"stock_count","recordId":"l1","label":"Тор А","unitSymbol":"kg","changes":[{"field":"quantity","from":100,"to":80}]}"#)
        guard case .change(let fields)? = proposal.draft else { return XCTFail("no change draft") }
        XCTAssertEqual(fields.unitSymbol, "kg")
        XCTAssertEqual(fields.changes.first?.to?.number, 80)
    }
}
