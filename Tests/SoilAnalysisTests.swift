import XCTest
@testable import Agrent

/// «Почвен анализ» (agri-saas #4012). The reports are invented.
final class SoilAnalysisTests: XCTestCase {
    private func analysis(_ fields: String) async throws -> SoilAnalysis {
        try await APIClient.shared.decode(
            Data(#"{"id":"s1","sampledOn":"2026-09-14"\#(fields)}"#.utf8), as: SoilAnalysis.self)
    }

    private func sent(_ draft: SoilAnalysisDraft) throws -> [String: Any] {
        let data = try JSONEncoder().encode(draft.body)
        return try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    func testAFigureIsShownWithTheUnitOfItsReportAndNothingForTheRest() async throws {
        let report = try await analysis(#"""
        ,"laboratory":"Лаборатория","depthFromCm":0,"depthToCm":30,"phKcl":5.6,"totalNitrogenPct":0.145,
        "phosphorus":8.4,"phosphorusUnit":"P2O5_MG_100G","potassium":270,"potassiumUnit":"K_MG_KG"
        """#)
        XCTAssertEqual(report.figures.map(\.label), ["pH в KCl", "Общ азот, %", "Фосфор (P₂O₅, mg/100 g)", "Калий (K, mg/kg)"])
        XCTAssertEqual(report.figures.map(\.text), ["5,6", "0,145", "8,4", "270"])
        XCTAssertEqual(report.origin, ["Лаборатория", "0–30 см"])
        XCTAssertFalse(report.figures.contains { $0.spoken.contains("₂") }, "a formula is not read aloud")
    }

    /// One end of a depth, or a unit this build does not know, is not guessed.
    func testWhatIsHalfKnownIsLeftOut() async throws {
        let report = try await analysis(#","depthFromCm":0,"phosphorus":8,"phosphorusUnit":"P_FROM_THE_FUTURE""#)
        XCTAssertEqual(report.origin, [])
        XCTAssertEqual(report.figures.map(\.label), ["Фосфор"])
    }

    func testTheFormSaysWhatIsInTheWay() {
        var draft = SoilAnalysisDraft()
        XCTAssertEqual(draft.problem, "Въведете поне една стойност.")
        draft.values[.phKcl] = "56"
        XCTAssertEqual(draft.problem, "pH в KCl: число между 2 и 12.")
        draft.values[.phKcl] = "5,6"
        XCTAssertNil(draft.problem)
        draft.values[.phosphorus] = "8,4"
        XCTAssertEqual(draft.problem, "Фосфор: изберете мярката, както е в протокола.")
        draft.units[.phosphorus] = .p2o5Per100g
        XCTAssertNil(draft.problem)
        (draft.from, draft.to) = ("30", "0")
        XCTAssertEqual(draft.problem?.hasPrefix("Дълбочината"), true)
        (draft.from, draft.to) = ("0", "")
        XCTAssertNotNil(draft.problem, "one end is not a depth")
    }

    /// Everything is named, so a correction empties what was emptied; a unit
    /// goes only with its number.
    func testWhatIsSent() throws {
        let calendar = Calendar(identifier: .gregorian)
        var draft = SoilAnalysisDraft(day: try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 9, day: 14))))
        draft.values = [.phKcl: "5,6", .potassium: " "]
        draft.units = [.potassium: .kPerKg]
        draft.laboratory = "  "
        let body = try sent(draft)
        XCTAssertEqual(Set(body.keys), [
            "sampledOn", "laboratory", "depthFromCm", "depthToCm", "phWater", "phKcl", "humusPct", "mineralNitrogen",
            "totalNitrogenPct", "phosphorus", "phosphorusUnit", "potassium", "potassiumUnit", "notes",
        ])
        XCTAssertEqual(body["sampledOn"] as? String, "2026-09-14")
        XCTAssertEqual((body["phKcl"] as? NSNumber)?.doubleValue ?? 0, 5.6, accuracy: 0.0001)
        for name in ["laboratory", "depthFromCm", "potassium", "potassiumUnit", "notes"] { XCTAssertTrue(body[name] is NSNull, name) }
    }

    func testACorrectionStartsFromTheReport() async throws {
        let report = try await analysis(#","depthFromCm":0,"depthToCm":30,"humusPct":2.35,"potassium":27,"potassiumUnit":"K2O_MG_100G","notes":"Горният край""#)
        let draft = SoilAnalysisDraft(report)
        XCTAssertEqual(draft.values[.humusPct], "2,35")
        XCTAssertEqual(draft.units[.potassium], .k2oPer100g)
        XCTAssertEqual([draft.from, draft.to, draft.notes], ["0", "30", "Горният край"])
        XCTAssertNil(draft.problem)
        let body = try sent(draft)
        XCTAssertEqual(body["sampledOn"] as? String, "2026-09-14")
        XCTAssertEqual(body["potassiumUnit"] as? String, "K2O_MG_100G")
    }

    /// A kept copy from before the field existed still opens.
    func testAnArchiveWithoutItHasNone() async throws {
        let page = try await ParcelHistoryAPI.decodeHistory(from: Data(#"""
        {"parcel":{"id":"p","name":"A","cropType":null},"cropSeasons":[],"operations":[],"weedObservations":[],
        "cropSeasonsCursor":null,"operationsCursor":null,"weedObservationsCursor":null}
        """#.utf8))
        let archive = await ParcelHistoryStore.Archive(page)
        XCTAssertEqual(archive.soil, [])
        XCTAssertFalse(archive.soilIsPartial)
    }
}
