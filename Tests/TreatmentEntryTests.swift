import MapKit
import XCTest
@testable import Agrent

/// «Ново мероприятие» (agrent-ios#293): the ДНЕВНИК's fields, all required;
/// the crop's parcels across blocks; the map's tap; and the record that is
/// saved. Synthetic fixtures throughout — no real field, name or outline.
final class TreatmentEntryTests: XCTestCase {

    private let today = BgDate.parseInstant("2026-10-13T09:00:00.000Z")!
    private let kgPerDca = Agrent.Unit(id: "u-kg", key: "kg_dca", name: "килограм на декар", symbol: "кг/дка", measure: "RATE")
    private let mlPerDca = Agrent.Unit(id: "u-ml", key: "ml_dca", name: "милилитър на декар", symbol: "мл/дка", measure: "RATE")

    private func item(_ name: String, category: String = "PESTICIDE", quarantine: Int? = nil,
                      unit: Agrent.Unit? = nil) -> InputItem {
        var item = InputItem(id: "i-\(name)", name: name, category: category, defaultUnit: unit,
                             createdByUserId: "u1")
        item.quarantinePeriodDays = quarantine
        return item
    }

    // MARK: - Step one: every field the ДНЕВНИК prints

    func testAnEmptySprayAsksForEveryChemicalColumn() {
        let draft = TreatmentDraft(date: today)
        XCTAssertEqual(draft.problems(catalogue: [], now: today),
                       [.productMissing, .pestMissing, .doseMissing, .unitMissing, .quarantineMissing])
    }

    /// The fertiliser table has no pest, quarantine or machinery column.
    func testFertilisingAsksOnlyForItsOwnColumns() {
        var draft = TreatmentDraft(date: today)
        draft.kind = .fertilize
        XCTAssertEqual(draft.problems(catalogue: [], now: today), [.productMissing, .doseMissing, .unitMissing])
        draft.productText = "Амониева селитра"
        draft.doseText = "25"
        draft.doseUnit = kgPerDca
        XCTAssertEqual(draft.problems(catalogue: [], now: today), [])
    }

    func testACompleteSprayHasNoProblem() {
        var draft = TreatmentDraft(date: today)
        draft.productText = "Синтетичен инсектицид"
        draft.pestText = "Листни въшки"
        draft.doseText = "12,5"
        draft.doseUnit = mlPerDca
        draft.quarantineText = "14"
        let catalogue = [item("Синтетичен инсектицид", quarantine: 14)]
        XCTAssertEqual(draft.problems(catalogue: catalogue, now: today), [])
        XCTAssertEqual(draft.dose, Decimal(string: "12.5"), "a comma is a decimal separator")
    }

    /// Done work only (owner, 2026-10-13): a date after today is refused.
    func testATreatmentInTheFutureIsNotRecorded() {
        var draft = TreatmentDraft(date: today.addingTimeInterval(2 * 86_400))
        draft.kind = .fertilize
        draft.productText = "Тор"; draft.doseText = "1"; draft.doseUnit = kgPerDca
        XCTAssertEqual(draft.problems(catalogue: [], now: today), [.futureDate])
        XCTAssertFalse(TreatmentDraft.Problem.futureDate.text.isEmpty)
    }

    /// A plant protection product new to the farm needs its ЗЗР number; one
    /// the farm has carries its own.
    func testOnlyANewPesticideAsksForItsRegistration() {
        var draft = TreatmentDraft(date: today)
        draft.productText = "Нов препарат"
        XCTAssertTrue(draft.problems(catalogue: [], now: today).contains(.registrationMissing))
        draft.registrationText = "0123-ПРЗ"
        XCTAssertFalse(draft.problems(catalogue: [], now: today).contains(.registrationMissing))

        var known = TreatmentDraft(date: today)
        known.productText = "Познат препарат"
        let catalogue = [item("Познат препарат")]
        XCTAssertEqual(known.typed(in: catalogue), .existing(catalogue[0]), "precondition: matched")
        XCTAssertEqual(known.problems(catalogue: catalogue, now: today),
                       [.pestMissing, .doseMissing, .unitMissing, .quarantineMissing])
    }

    func testANonPositiveDoseIsRefused() {
        var draft = TreatmentDraft(date: today)
        draft.doseText = "0"
        XCTAssertTrue(draft.problems(catalogue: [], now: today).contains(.doseNotPositive))
        XCTAssertFalse(draft.problems(catalogue: [], now: today).contains(.doseMissing))
    }

    /// Every problem is said in a Bulgarian sentence.
    func testEveryProblemIsASentence() {
        let all: [TreatmentDraft.Problem] = [.futureDate, .productMissing, .product("Продуктът е образец."),
                                             .registrationMissing,
                                             .pestMissing, .doseMissing, .doseNotPositive, .unitMissing,
                                             .quarantineMissing]
        for problem in all {
            XCTAssertTrue(UserMessage.isBulgarianSentence(problem.text), problem.text)
            XCTAssertTrue(problem.text.hasSuffix("."), problem.text)
        }
    }

    // MARK: - The earliest harvest date and the prefill

    /// The ДНЕВНИК's own rule (`buildChemicalRows`): the date plus the
    /// quarantine period. Never for fertilising.
    func testTheEarliestHarvestIsTheDatePlusTheQuarantine() throws {
        // Noon UTC is 13 October on every phone from UTC−11 to UTC+11.
        var draft = TreatmentDraft(date: try XCTUnwrap(BgDate.parseInstant("2026-10-13T12:00:00.000Z")))
        draft.quarantineText = "21"
        let harvest = try XCTUnwrap(draft.earliestHarvest)
        let day = Calendar(identifier: .gregorian).dateComponents([.year, .month, .day], from: harvest)
        XCTAssertEqual([day.year, day.month, day.day], [2026, 11, 3], "13 October + 21 days")
        draft.quarantineText = ""
        XCTAssertNil(draft.earliestHarvest)
        draft.quarantineText = "21"
        draft.kind = .fertilize
        XCTAssertNil(draft.earliestHarvest)
    }

    /// The product's own quarantine period and unit fill empty fields, and
    /// never what the person typed. The unit is `/units`' own row.
    func testAKnownProductPrefillsOnlyWhatIsEmpty() {
        let product = item("Познат препарат", quarantine: 30,
                           unit: Agrent.Unit(id: "u-ml", key: "ml_dca", name: nil, symbol: "мл/дка", measure: nil))
        var draft = TreatmentDraft(date: today)
        draft.prefill(from: .existing(product), units: [kgPerDca, mlPerDca])
        XCTAssertEqual(draft.quarantineText, "30")
        XCTAssertEqual(draft.doseUnit, mlPerDca, "the /items copy has no name and would not match a tag")

        var typed = TreatmentDraft(date: today)
        typed.quarantineText = "7"
        typed.doseUnit = kgPerDca
        typed.prefill(from: .existing(product), units: [kgPerDca, mlPerDca])
        XCTAssertEqual(typed.quarantineText, "7", "the prefill overwrote a typed period")
        XCTAssertEqual(typed.doseUnit, kgPerDca)

        var new = TreatmentDraft(date: today)
        new.prefill(from: .new, units: [kgPerDca])
        XCTAssertEqual(new.quarantineText, "")
    }

    /// A prefill the person has not touched follows the product: «Карате» on
    /// the way to «Карате Зеон 5 CS» must not leave the first one's period —
    /// a wrong earliest harvest date on a legal register — and a name that
    /// stops matching takes it away again.
    func testAnUntouchedPrefillFollowsTheProduct() {
        let first = item("Първи", quarantine: 14, unit: Agrent.Unit(id: "u-ml", key: "", name: nil, symbol: "", measure: nil))
        let second = item("Втори", quarantine: 30, unit: Agrent.Unit(id: "u-kg", key: "", name: nil, symbol: "", measure: nil))
        let units = [kgPerDca, mlPerDca]
        var draft = TreatmentDraft(date: today)
        draft.prefill(from: .existing(first), units: units)
        XCTAssertEqual(draft.quarantineText, "14")
        draft.prefill(from: .existing(second), units: units)
        XCTAssertEqual(draft.quarantineText, "30", "the first product's period stayed")
        XCTAssertEqual(draft.doseUnit, kgPerDca, "the first product's unit stayed")
        draft.prefill(from: .new, units: units)
        XCTAssertEqual(draft.quarantineText, "", "a new product inherited the last one's period")
        XCTAssertNil(draft.doseUnit)

        // Once typed, the person's: no later product replaces it.
        draft.prefill(from: .existing(first), units: units)
        draft.quarantineText = "21"
        draft.prefill(from: .existing(second), units: units)
        XCTAssertEqual(draft.quarantineText, "21")
    }

    /// The same key for the same entry across retries; a new one once what
    /// was entered changes — compared on the draft and the SET of parcels,
    /// never on order.
    func testTheSaveKeyFollowsWhatWasEntered() {
        var attempt = TreatmentAttempt()
        var draft = TreatmentDraft(date: today)
        draft.productText = "А"
        let first = attempt.key(for: draft, parcels: ["p1", "p2"])
        XCTAssertEqual(attempt.key(for: draft, parcels: ["p2", "p1"]), first, "a retry minted a new key")
        draft.doseText = "5"
        let second = attempt.key(for: draft, parcels: ["p1", "p2"])
        XCTAssertNotEqual(second, first, "a corrected entry kept the old key")
        XCTAssertNotEqual(attempt.key(for: draft, parcels: ["p1"]), second, "a different set of parcels kept the key")
    }

    /// The registration `/items` already sends is read — and one of the wrong
    /// type costs that field, never the catalogue.
    /// The original keys keep their strictness: a catalogue row without a
    /// name is still refused, as before the lenient two were added.
    func testTheCataloguesOriginalKeysAreStillStrict() {
        let noName = #"[{"id":"a","category":"PESTICIDE","defaultUnit":null,"createdByUserId":"u"}]"#
        XCTAssertThrowsError(try JSONDecoder().decode([InputItem].self, from: Data(noName.utf8)))
        let numericID = #"[{"id":5,"name":"А","category":"PESTICIDE","defaultUnit":null,"createdByUserId":"u"}]"#
        XCTAssertThrowsError(try JSONDecoder().decode([InputItem].self, from: Data(numericID.utf8)))
    }

    func testTheCatalogueCarriesTheRegistrationLeniently() throws {
        let json = """
        [{"id":"a","name":"А","category":"PESTICIDE","defaultUnit":null,"createdByUserId":"u",
          "pppRegistrationNo":"0042","quarantinePeriodDays":14},
         {"id":"b","name":"Б","category":"PESTICIDE","defaultUnit":null,"createdByUserId":"u",
          "pppRegistrationNo":7,"quarantinePeriodDays":"много"}]
        """
        let items = try JSONDecoder().decode([InputItem].self, from: Data(json.utf8))
        XCTAssertEqual(items.count, 2, "a badly typed registration cost the catalogue")
        XCTAssertEqual(items[0].quarantinePeriodDays, 14)
        XCTAssertEqual(items[0].pppRegistrationNo, "0042")
        XCTAssertNil(items[1].quarantinePeriodDays)
        XCTAssertNil(items[1].pppRegistrationNo)
    }

    // MARK: - Step two: the crop's parcels across blocks

    /// A synthetic square, `side` degrees wide, south-west corner at (lon, lat).
    private func square(lon: Double, lat: Double, side: Double) -> ParcelGeometry {
        let ring = [[lon, lat], [lon + side, lat], [lon + side, lat + side], [lon, lat + side], [lon, lat]]
        return ParcelGeometry(type: "MultiPolygon", coordinates: [[ring]])
    }

    private func parcel(_ id: String, _ name: String, crop: String?, ha: Double?,
                        geometry: ParcelGeometry? = nil) -> Parcel {
        Parcel(id: id, name: name, cropType: crop, areaHa: ha, geometry: geometry,
               soilType: nil, cadastralId: nil, ekatte: nil, hasActiveLease: nil, absentFromImportAt: nil)
    }

    private func field(_ parcel: Parcel, block: String = "Блок") -> TreatmentPlace.Field {
        TreatmentPlace.Field(parcel: parcel, blockID: "b-\(block)", blockName: block)
    }

    private func total(_ crop: String, _ count: Int) -> ParcelsByCropAPI.CropTotal {
        .init(cropType: crop, parcelCount: count, areaHaTotal: nil)
    }

    /// `/parcels/by-crop?crop=` as the server answers it — decoded, as the
    /// app decodes it, so the fixture is the wire shape.
    private func answer(_ crop: String, _ parcels: [(id: String, name: String, block: String)]) throws
        -> ParcelsByCropAPI.CropParcels {
        let rows = parcels.map { p in
            #"{"id":"\#(p.id)","name":"\#(p.name)","cropType":"\#(crop)","areaHa":1,"#
            + #""locationId":"b-\#(p.block)","locationName":"\#(p.block)","geometry":null}"#
        }
        let json = #"{"cropType":"\#(crop)","parcels":["# + rows.joined(separator: ",") + "]}"
        return try JSONDecoder().decode(ParcelsByCropAPI.CropParcels.self, from: Data(json.utf8))
    }

    /// One crop is one crop however it is spelt: the server returns each
    /// stored value verbatim, and the picker offers one «Пшеница» holding
    /// every spelling, its count summed; a blank value is not a crop.
    func testSpellingsOfOneCropAreOneCrop() throws {
        let wheatLabel = try XCTUnwrap(CommodityName.freeText("Wheat"))
        let crops = TreatmentPlace.crops([total("Wheat", 3), total(wheatLabel, 2), total("  ", 9),
                                          total("Sunflower", 1)])
        XCTAssertEqual(crops.count, 2, "a blank value was offered, or one crop split by spelling")
        let wheat = try XCTUnwrap(crops.first { $0.label == wheatLabel })
        XCTAssertEqual(Set(wheat.values), ["Wheat", wheatLabel], "a spelling would not be asked for")
        XCTAssertEqual(wheat.parcelCount, 5)
    }

    /// A value with no catalogue name is shown as stored, never hidden.
    func testAnOffCatalogueCropIsShownAsStored() {
        let crops = TreatmentPlace.crops([total("Winter Wheat", 2)])
        XCTAssertEqual(crops.map(\.label), [CommodityName.freeText("Winter Wheat") ?? "Winter Wheat"])
        XCTAssertEqual(crops.first?.values, ["Winter Wheat"])
    }

    /// Bulgarian order, not code-point order: «люцерна» (л) before «Пшеница»
    /// (П) — code points put every capital first and would reverse them.
    func testCropsAreInBulgarianAlphabeticalOrder() throws {
        let crops = TreatmentPlace.crops([total("Wheat", 1), total("люцерна", 1)])
        XCTAssertEqual(crops.map(\.label), ["люцерна", try XCTUnwrap(CommodityName.freeText("Wheat"))])
    }

    /// A crop's parcels from every spelling's answer, once each, by block and
    /// then numerically by name.
    func testACropsParcelsMergeAcrossSpellingsAndBlocks() throws {
        let fields = TreatmentPlace.fields([
            try answer("Wheat", [("s10", "10", "Блок Юг"), ("n1", "1", "Блок Север")]),
            try answer("wheat", [("s2", "2", "Блок Юг"), ("n1", "1", "Блок Север")]),
        ])
        XCTAssertEqual(fields.map(\.id), ["n1", "s2", "s10"], "by block, then numerically; n1 once")
        XCTAssertEqual(fields.map(\.blockName), ["Блок Север", "Блок Юг", "Блок Юг"])
    }

    /// The route's outline is read leniently: a `Polygon` is drawn as a
    /// one-polygon `MultiPolygon`, and an outline this build cannot read costs
    /// that parcel its shape — never the list.
    func testTheRoutesOutlinesAreReadLeniently() throws {
        func one(_ geometry: String) throws -> ParcelsByCropAPI.CropParcel {
            let json = #"{"id":"p","name":"1","cropType":"Wheat","areaHa":null,"locationId":"b","locationName":"Б","geometry":"#
                + geometry + "}"
            return try JSONDecoder().decode(ParcelsByCropAPI.CropParcel.self, from: Data(json.utf8))
        }
        let polygon = try one(#"{"type":"Polygon","coordinates":[[[24,42],[24.01,42],[24.01,42.01],[24,42]]]}"#)
        XCTAssertEqual(polygon.geometry?.type, "MultiPolygon")
        XCTAssertEqual(polygon.geometry?.coordinates.count, 1)
        let multi = try one(#"{"type":"MultiPolygon","coordinates":[[[[24,42],[24.01,42],[24.01,42.01],[24,42]]]]}"#)
        XCTAssertEqual(multi.geometry?.coordinates.count, 1, "positive control")
        XCTAssertNil(try one(#"{"type":"Point","coordinates":[24,42]}"#).geometry)
        XCTAssertNil(try one(#"{"type":"Polygon","coordinates":"broken"}"#).geometry, "a bad outline cost the parcel")
        XCTAssertNil(try one("null").geometry)
        XCTAssertNil(polygon.areaHa)
        XCTAssertEqual(polygon.parcel.cropType, "Wheat")
    }

    func testTheTotalIsTheChosenParcelsAndSaysWhatItLeftOut() {
        let fields = [field(parcel("a", "1", crop: "Wheat", ha: 1.5)),
                      field(parcel("c", "2", crop: "Wheat", ha: nil)),
                      field(parcel("d", "3", crop: "Wheat", ha: 2.25))]
        let total = TreatmentPlace.total(fields)
        XCTAssertEqual(total.area, Area(hectares: 3.75))
        XCTAssertEqual(total.parcels, 3)
        XCTAssertEqual(total.withoutArea, 1)
        XCTAssertEqual(TreatmentPlace.total([]).parcels, 0)
    }

    /// A tap inside a field finds it; outside, nothing; where two overlap,
    /// the smaller first.
    func testATapOnTheMapFindsTheFieldUnderIt() {
        let fields = [
            field(parcel("big", "1", crop: "Wheat", ha: 40, geometry: square(lon: 24.0, lat: 42.0, side: 0.02))),
            field(parcel("small", "2", crop: "Wheat", ha: 2, geometry: square(lon: 24.005, lat: 42.005, side: 0.005))),
            field(parcel("none", "3", crop: "Wheat", ha: 1)),
        ]
        let outlines = TreatmentPlace.outlines(fields)
        let inSmall = CLLocationCoordinate2D(latitude: 42.007, longitude: 24.007)
        XCTAssertEqual(TreatmentPlace.fields(at: inSmall, in: fields, outlines: outlines).map(\.id), ["small", "big"])
        let inBigOnly = CLLocationCoordinate2D(latitude: 42.018, longitude: 24.018)
        XCTAssertEqual(TreatmentPlace.fields(at: inBigOnly, in: fields, outlines: outlines).map(\.id), ["big"])
        let outside = CLLocationCoordinate2D(latitude: 43.0, longitude: 25.0)
        XCTAssertEqual(TreatmentPlace.fields(at: outside, in: fields, outlines: outlines), [])
    }

    func testAHoleIsNotPartOfTheField() {
        let outer = [[24.0, 42.0], [24.02, 42.0], [24.02, 42.02], [24.0, 42.02], [24.0, 42.0]]
        let hole = [[24.005, 42.005], [24.015, 42.005], [24.015, 42.015], [24.005, 42.015], [24.005, 42.005]]
        guard let polygon = ParcelGeometry(type: "MultiPolygon", coordinates: [[outer, hole]]).mapPolygons.first else {
            return XCTFail("positive control: the fixture draws")
        }
        XCTAssertFalse(TreatmentPlace.contains(polygon, MKMapPoint(CLLocationCoordinate2D(latitude: 42.01, longitude: 24.01))),
                       "a tap in the hole chose the field")
        XCTAssertTrue(TreatmentPlace.contains(polygon, MKMapPoint(CLLocationCoordinate2D(latitude: 42.002, longitude: 24.002))),
                      "positive control: the ring itself")
    }

    // MARK: - The record

    func testTheRecordNeedsAParcelAndCarriesTheStoredName() throws {
        let fields = [field(parcel("p1", "1", crop: "Wheat", ha: 1))]
        var draft = TreatmentDraft(date: today)
        draft.productText = "  познат препарат "
        draft.pestText = " Листни въшки "
        draft.doseText = "40"
        draft.doseUnit = mlPerDca
        draft.quarantineText = "14"
        draft.technique = .ground
        let catalogue = [item("Познат препарат", quarantine: 14)]

        XCTAssertNil(TreatmentRecord.make(draft, catalogue: catalogue, fields: [], now: today), "no parcel, no record")
        let record = try XCTUnwrap(TreatmentRecord.make(draft, catalogue: catalogue, fields: fields, now: today))
        XCTAssertEqual(record.productName, "Познат препарат", "the stored name, so the server meets that row")
        XCTAssertNil(record.newProduct)
        XCTAssertEqual(record.pest, "Листни въшки")
        XCTAssertEqual(record.quarantineDays, 14)
        XCTAssertEqual(record.technique, .ground)
        XCTAssertEqual(record.doseUnitID, "u-ml")
        XCTAssertEqual(record.parcelIDs, ["p1"])
    }

    func testANewPesticideCarriesItsRegistrationAndFertilisingCarriesNoChemicalColumns() throws {
        let fields = [field(parcel("p1", "1", crop: "Wheat", ha: 1))]
        var spray = TreatmentDraft(date: today)
        spray.productText = "Нов препарат"
        spray.registrationText = " 0123 "
        spray.pestText = "Плевели"
        spray.doseText = "1"; spray.doseUnit = mlPerDca; spray.quarantineText = "0"
        let new = try XCTUnwrap(TreatmentRecord.make(spray, catalogue: [], fields: fields, now: today))
        XCTAssertEqual(new.newProduct, .init(pppRegistrationNo: "0123", quarantineDays: 0))

        var fert = spray
        fert.kind = .fertilize
        let fertilising = try XCTUnwrap(TreatmentRecord.make(fert, catalogue: [], fields: fields, now: today))
        XCTAssertNil(fertilising.newProduct)
        XCTAssertNil(fertilising.quarantineDays)
        XCTAssertNil(fertilising.pest)
        XCTAssertNil(fertilising.technique)
    }

    // MARK: - Начален час (agri-saas #4146)

    /// Optional, of a spraying only, and out as it was picked.
    func testTheStartTimeGoesOutWithASprayingOnly() throws {
        let fields = [field(parcel("p1", "1", crop: "Wheat", ha: 1))]
        func sent(_ draft: TreatmentDraft) throws -> String? {
            let record = try XCTUnwrap(TreatmentRecord.make(draft, catalogue: [], fields: fields, now: today))
            let data = try JSONEncoder().encode(TreatmentAPI.Body(record))
            return try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])["startTime"] as? String
        }
        var draft = spraying(phenophase: "")
        XCTAssertNil(try sent(draft), "never required")
        draft.startTime = "07:30"
        XCTAssertEqual(try sent(draft), "07:30")
        draft.kind = .fertilize
        XCTAssertNil(try sent(draft))
    }

    /// The picker's instant and the text are one time of day, in any zone.
    func testATimeOfDayIsTheSameBothWays() throws {
        for zone in ["Europe/Sofia", "America/New_York"] {
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = try XCTUnwrap(TimeZone(identifier: zone))
            for time in ["00:00", "07:05", "23:59"] {
                let date = try XCTUnwrap(StartTime.date(time, on: today, calendar: calendar))
                XCTAssertEqual(StartTime.text(date, calendar: calendar), time, zone)
            }
        }
        for wrong in ["", "7", "24:00", "07:60"] { XCTAssertNil(StartTime.date(wrong), wrong) }
    }

    // MARK: - Фенофаза/BBCH (#363, agri-saas #2083)

    private func spraying(phenophase: String) -> TreatmentDraft {
        var draft = TreatmentDraft(date: today)
        draft.productText = "Нов препарат"
        draft.registrationText = "0123"
        draft.pestText = "Листни въшки"
        draft.doseText = "1"; draft.doseUnit = mlPerDca; draft.quarantineText = "14"
        draft.phenophaseText = phenophase
        return draft
    }

    /// Optional (owner, 2026-10-20), trimmed, and capped where the server
    /// caps it: free text, because the register takes a code or a name.
    func testThePhenophaseIsOptionalTrimmedAndCapped() {
        XCTAssertNil(spraying(phenophase: "  ").phenophase, "blank is not captured")
        XCTAssertEqual(spraying(phenophase: "  BBCH 31 ").phenophase, "BBCH 31")
        XCTAssertEqual(spraying(phenophase: "").problems(catalogue: [], now: today), [], "never required")
        XCTAssertEqual(spraying(phenophase: String(repeating: "я", count: 64)).problems(catalogue: [], now: today), [])
        XCTAssertEqual(spraying(phenophase: String(repeating: "я", count: 65)).problems(catalogue: [], now: today),
                       [.phenophaseTooLong])
        XCTAssertTrue(TreatmentDraft.Problem.phenophaseTooLong.text.hasSuffix("."))
    }

    /// On a spraying it goes out with every line; left out when not given,
    /// which the server stores as "not captured". On fertilising too since the
    /// owner put it at the top of the entry (2026-12-31); never on a sowing.
    func testThePhenophaseGoesOutWithASprayingAndAFertilising() throws {
        let fields = [field(parcel("p1", "1", crop: "Wheat", ha: 1))]
        func body(_ draft: TreatmentDraft) throws -> [String: Any] {
            let record = try XCTUnwrap(TreatmentRecord.make(draft, catalogue: [], fields: fields, now: today))
            let data = try JSONEncoder().encode(TreatmentAPI.Body(record))
            return try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        }
        XCTAssertEqual(try body(spraying(phenophase: " BBCH 31 "))["phenophase"] as? String, "BBCH 31")
        XCTAssertNil(try body(spraying(phenophase: ""))["phenophase"], "not sent as null or blank")

        var fertilising = spraying(phenophase: "BBCH 31")
        fertilising.kind = .fertilize
        XCTAssertEqual(try body(fertilising)["phenophase"] as? String, "BBCH 31")
        var sowing = spraying(phenophase: String(repeating: "я", count: 65))
        sowing.kind = .seed
        XCTAssertNil(try body(sowing)["phenophase"])
        XCTAssertFalse(sowing.problems(catalogue: [], now: today).contains(.phenophaseTooLong), "it is not asked there")
    }

    /// A correction offers the stages of what the treated parcel grows
    /// (agri-saas #4123): the list has to be read there as well.
    @MainActor func testACorrectionHasTheCropsStages() throws {
        let crops = [TreatmentPlace.Crop(key: "пшеница", label: "Пшеница", values: ["Wheat"], parcelCount: 1, stages: ["Братене (BBCH 21–29)"])]
        XCTAssertEqual(TreatmentEntryFlow.stages(for: parcel("p1", "1", crop: "wheat", ha: 1), in: crops), ["Братене (BBCH 21–29)"])
        XCTAssertEqual(TreatmentEntryFlow.stages(for: parcel("p2", "2", crop: "Sunflower", ha: 1), in: crops), [])
        XCTAssertEqual(TreatmentEntryFlow.stages(for: nil, in: crops), [])
        let form = try String(contentsOf: URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Agrent/Journal/Treatment/TreatmentCorrectionForm.swift"), encoding: .utf8)
        XCTAssertTrue(form.contains(".task { await place.load() }"))
    }

    // MARK: - Treated area per parcel (#363, agri-saas #2086)

    /// Empty is the whole parcel; less is sent; the shown figure typed back
    /// is still the whole parcel; a parcel with no area takes any positive.
    func testOnlyAPartlyTreatedParcelCarriesAnArea() {
        let fields = [field(parcel("p1", "Север", crop: "Wheat", ha: 2.4567)),
                      field(parcel("p2", "Юг", crop: "Wheat", ha: 1)),
                      field(parcel("p3", "Без площ", crop: "Wheat", ha: nil))]
        let areas = TreatmentDraft.treatedAreas(["p1": "24,57", "p2": "4", "p3": " 3,5 "], for: fields)
        XCTAssertNil(areas["p1"], "24,57 is p1's own 24,567 shown rounded: the whole parcel")
        XCTAssertEqual(areas["p2"]?.decares ?? 0, 4, accuracy: 0.0001)
        XCTAssertEqual(areas["p3"]?.decares ?? 0, 3.5, accuracy: 0.0001)
        XCTAssertTrue(TreatmentDraft.treatedAreas(["p2": "  "], for: fields).isEmpty, "blank is the whole parcel")
    }

    func testAnAreaThatCantGoOutIsSaid() {
        let fields = [field(parcel("p1", "Север", crop: "Wheat", ha: 1))]
        XCTAssertNil(TreatmentDraft.treatedProblem([:], for: fields))
        XCTAssertNil(TreatmentDraft.treatedProblem(["p1": "10"], for: fields), "exactly the parcel is fine")
        XCTAssertEqual(TreatmentDraft.treatedProblem(["p1": "12"], for: fields),
                       "Площта на «Север» е по-голяма от парцела (10 дка).")
        XCTAssertEqual(TreatmentDraft.treatedProblem(["p1": "0"], for: fields),
                       "Въведете площ над нула за «Север» или оставете полето празно.")
        XCTAssertEqual(TreatmentDraft.treatedProblem(["p1": "две"], for: fields),
                       "Въведете площ над нула за «Север» или оставете полето празно.")
        XCTAssertNil(TreatmentDraft.treatedProblem(["p9": "12"], for: fields), "only chosen parcels count")
    }

    /// `parcels` refines `parcelIds`: hectares, in their order, each once.
    /// A parcel treated whole goes out as its own exact area, so the register
    /// keeps the number (owner, 2026-10-25); only one with no recorded area
    /// is left out.
    func testThePartlyTreatedParcelsGoOutInHectares() throws {
        let fields = [field(parcel("p1", "1", crop: "Wheat", ha: 1)),
                      field(parcel("p2", "2", crop: "Wheat", ha: 2))]
        func body(_ treated: [String: String]) throws -> [String: Any] {
            var draft = spraying(phenophase: "")
            draft.treatedText = treated
            let record = try XCTUnwrap(TreatmentRecord.make(draft, catalogue: [], fields: fields, now: today))
            let data = try JSONEncoder().encode(TreatmentAPI.Body(record))
            return try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        }
        let whole = try XCTUnwrap(try body([:])["parcels"] as? [[String: Any]])
        XCTAssertEqual(whole.map { $0["parcelId"] as? String }, ["p1", "p2"])
        XCTAssertEqual(whole.map { $0["treatedAreaHa"] as? Double }, [1, 2], "each whole parcel's own area")
        let partly = try XCTUnwrap(try body(["p2": "5"])["parcels"] as? [[String: Any]])
        XCTAssertEqual(partly.count, 2)
        XCTAssertEqual(partly[1]["parcelId"] as? String, "p2")
        XCTAssertEqual(partly[1]["treatedAreaHa"] as? Double ?? 0, 0.5, accuracy: 0.0000001)
        // The size the form shows, typed back, is the exact own area, never
        // the rounded figure, which could exceed it.
        XCTAssertEqual((try body(["p1": "10"])["parcels"] as? [[String: Any]])?.first?["treatedAreaHa"] as? Double, 1)
        XCTAssertEqual(try body(["p2": "5"])["parcelIds"] as? [String], ["p1", "p2"], "every parcel still named")

        var tooBig = spraying(phenophase: "")
        tooBig.treatedText = ["p1": "50"]
        XCTAssertNil(TreatmentRecord.make(tooBig, catalogue: [], fields: fields, now: today), "never sent over the bound")
    }

    /// A parcel with no recorded area has no number to keep: it alone goes
    /// out as the whole parcel, by being left out of `parcels`.
    func testAParcelWithNoAreaIsTheWholeParcel() throws {
        let fields = [field(parcel("p1", "1", crop: "Wheat", ha: 1)),
                      field(parcel("p3", "3", crop: "Wheat", ha: nil))]
        let record = try XCTUnwrap(TreatmentRecord.make(spraying(phenophase: ""), catalogue: [], fields: fields, now: today))
        let sent = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(TreatmentAPI.Body(record)))
            as? [String: Any])
        XCTAssertEqual((sent["parcels"] as? [[String: Any]])?.map { $0["parcelId"] as? String }, ["p1"])
        XCTAssertEqual(sent["parcelIds"] as? [String], ["p1", "p3"])
    }

    /// The total is what was treated: the ДНЕВНИК prints per-row areas, and
    /// the list's `totalAreaHa` sums them too.
    func testTheTotalIsTheTreatedArea() {
        let fields = [field(parcel("p1", "1", crop: "Wheat", ha: 1)),
                      field(parcel("p2", "2", crop: "Wheat", ha: 0.4)),
                      field(parcel("p3", "3", crop: "Wheat", ha: nil))]
        let total = TreatmentPlace.total(fields, treated: ["p1": 0.2, "p3": 0.1])
        XCTAssertEqual(total.area.decares, 7, accuracy: 0.0001, "2 + 4 + 1 дка")
        XCTAssertEqual(total.withoutArea, 0, "a typed area is an area")
        XCTAssertEqual(TreatmentPlace.total(fields).withoutArea, 1)
    }

    /// A changed area is a changed entry: a reused key would be replayed
    /// as the old body (agri-saas #1765), so it must mint a new one.
    func testAChangedAreaMintsANewSaveKey() {
        var attempt = TreatmentAttempt()
        var draft = spraying(phenophase: "")
        let first = attempt.key(for: draft, parcels: ["p1"])
        draft.treatedText = ["p1": "5"]
        XCTAssertNotEqual(attempt.key(for: draft, parcels: ["p1"]), first)
    }

    /// The folded row carries it with no product fallback: absent or null
    /// is "not captured", and a value of the wrong type is not a value.
    func testTheFoldedRowReadsThePhenophaseLeniently() throws {
        func row(_ json: String) throws -> JournalTreatment {
            try JSONDecoder().decode(JournalTreatment.self, from: Data(json.utf8))
        }
        XCTAssertEqual(try row(#"{"parcelCount":2,"phenophase":"BBCH 31"}"#).phenophase, "BBCH 31")
        XCTAssertNil(try row(#"{"parcelCount":2,"phenophase":null}"#).phenophase)
        XCTAssertNil(try row(#"{"parcelCount":2}"#).phenophase)
        XCTAssertNil(try row(#"{"parcelCount":2,"phenophase":31}"#).phenophase)
        XCTAssertEqual(try row(#"{"parcelCount":2,"phenophase":31}"#).parcelCount, 2, "the rest still reads")
    }
}

/// The store asks for the crop list, then a crop's parcels — every spelling
/// of it — and a crop it cannot read wholly is a failure, never a part.
@MainActor
final class TreatmentPlaceStoreTests: XCTestCase {

    private func answer(_ crop: String, _ ids: [String]) throws -> ParcelsByCropAPI.CropParcels {
        let rows = ids.map { #"{"id":"\#($0)","name":"\#($0)","cropType":"\#(crop)","areaHa":1,"locationId":"b","locationName":"Блок","geometry":null}"# }
        let json = #"{"cropType":"\#(crop)","parcels":["# + rows.joined(separator: ",") + "]}"
        return try JSONDecoder().decode(ParcelsByCropAPI.CropParcels.self, from: Data(json.utf8))
    }

    func testACropIsAskedForByEverySpelling() async throws {
        let wheatLabel = try XCTUnwrap(CommodityName.freeText("Wheat"))
        let a = try answer("Wheat", ["p1", "p2"])
        let b = try answer(wheatLabel, ["p3"])
        let store = TreatmentPlaceStore(
            loadCrops: { .loaded(.init(crops: [.init(cropType: "Wheat", parcelCount: 2, areaHaTotal: 2),
                                               .init(cropType: wheatLabel, parcelCount: 1, areaHaTotal: 1)]), .fresh) },
            loadCrop: { value in .loaded(value == "Wheat" ? a : b, .fresh) }
        )
        await store.load()
        let crop = try XCTUnwrap(store.state.value?.first)
        XCTAssertEqual(store.state.value?.count, 1)
        await store.loadFields(for: crop)
        XCTAssertEqual(store.fields[crop.key]?.value?.map(\.id).sorted(), ["p1", "p2", "p3"])
        XCTAssertEqual(store.outlines.count, 3, "the outlines were not built with the parcels")
    }

    func testACropReadInPartIsAFailure() async throws {
        let wheatLabel = try XCTUnwrap(CommodityName.freeText("Wheat"))
        let a = try answer("Wheat", ["p1"])
        let store = TreatmentPlaceStore(
            loadCrops: { .loaded(.init(crops: [.init(cropType: "Wheat", parcelCount: 1, areaHaTotal: 1),
                                               .init(cropType: wheatLabel, parcelCount: 1, areaHaTotal: 1)]), .fresh) },
            loadCrop: { value in value == "Wheat" ? .loaded(a, .fresh) : .failed("Няма връзка.") }
        )
        await store.load()
        let crop = try XCTUnwrap(store.state.value?.first)
        await store.loadFields(for: crop)
        XCTAssertEqual(store.fields[crop.key], .failed("Няма връзка."),
                       "a crop shown with part of its parcels reads as the whole crop")
    }

    func testTheCropListFailingIsAFailureThatARetryRecovers() async {
        let reads = Reads()
        let store = TreatmentPlaceStore(
            loadCrops: {
                reads.count += 1
                return reads.count == 1
                    ? .failed("Сървърът не отговори.")
                    : .loaded(.init(crops: [.init(cropType: "Wheat", parcelCount: 1, areaHaTotal: 1)]), .fresh)
            },
            loadCrop: { _ in .failed("x") }
        )
        await store.load()
        XCTAssertEqual(store.state, .failed("Сървърът не отговори."))
        // Step two's «Опитайте отново».
        await store.load()
        XCTAssertEqual(store.state.value?.map(\.values), [["Wheat"]], "a retry after a failed crop list did not load it")
    }
}

@MainActor
private final class Reads {
    var count = 0
}
