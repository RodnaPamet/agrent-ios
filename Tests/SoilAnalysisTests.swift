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
        XCTAssertEqual(report.report.figures.map(\.label), ["pH в KCl", "Общ азот, %", "Фосфор (P₂O₅, mg/100 g)", "Калий (K, mg/kg)"])
        XCTAssertEqual(report.report.figures.map(\.text), ["5,6", "0,145", "8,4", "270"])
        XCTAssertEqual(report.report.origin, ["Лаборатория", "0–30 см"])
        XCTAssertFalse(report.report.figures.contains { $0.spoken.contains("₂") }, "a formula is not read aloud")
    }

    /// One end of a depth, or a unit this build does not know, is not guessed.
    func testWhatIsHalfKnownIsLeftOut() async throws {
        let report = try await analysis(#","depthFromCm":0,"phosphorus":8,"phosphorusUnit":"P_FROM_THE_FUTURE""#)
        XCTAssertEqual(report.report.origin, [])
        XCTAssertEqual(report.report.figures.map(\.label), ["Фосфор"])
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
        let archive = ParcelHistoryStore.Archive(page)
        XCTAssertEqual(archive.soil, [])
        XCTAssertFalse(archive.soilIsPartial)
    }

    // MARK: - Read from the paper

    private func scan(_ samples: String, more: Int = 0) throws -> SoilReportScan {
        try APIClientTestDecoder.decode(SoilReportScan.self, from: #"{"samples":[\#(samples)],"more":\#(more)}"#)
    }
    private let sample = #"{"place":"Горно поле","analysis":{"sampledOn":"2026-09-14","laboratory":"Лаборатория","phKcl":5.6,"phosphorus":null,"phosphorusUnit":null},"leftOut":["phosphorus"]}"#
    private let dayless = #"{"place":null,"analysis":{"sampledOn":null,"humusPct":2.1},"leftOut":[]}"#

    @MainActor private func reader(_ answer: @escaping () throws -> SoilReportScan) -> SoilReportReader { SoilReportReader { _ in try answer() } }
    private func paper() throws -> AttachedFile {
        try XCTUnwrap(AttachedFile.photo(UIGraphicsImageRenderer(size: .init(width: 40, height: 40)).image { $0.fill(.init(x: 0, y: 0, width: 40, height: 40)) }))
    }

    /// One sample is taken at once; of several the person says which.
    @MainActor
    func testTheOnlySampleIsTakenAndOneOfSeveralIsAskedFor() async throws {
        let one = reader { try self.scan(self.sample) }
        let taken = await one.read(try paper())
        XCTAssertEqual(taken?.name(1), "Горно поле")
        XCTAssertEqual(one.phase, .read)
        XCTAssertEqual(one.leftOut, "Не попълних: Фосфор. Мярката липсва или стойността изглежда сгрешена.")

        let several = reader { try self.scan(self.sample + "," + self.dayless, more: 2) }
        let none = await several.read(try paper())
        XCTAssertNil(none, "nothing is guessed")
        XCTAssertEqual(several.samples.enumerated().map { $1.name($0 + 1) }, ["Горно поле", "Проба 2"])
        XCTAssertEqual(several.more, 2)
        several.choose(1)
        XCTAssertNil(several.leftOut)
        XCTAssertNil(several.samples[1].day, "the day is not made up")
    }

    @MainActor
    func testAPaperThatCannotBeReadSaysWhy() async throws {
        let refused = reader { throw APIClient.APIError.http(status: 422, code: "SOIL_REPORT_NOT_RECOGNISED", message: "English nobody sees.", params: nil) }
        let taken = await refused.read(try paper())
        XCTAssertNil(taken)
        guard case .failed(let why) = refused.phase else { return XCTFail("\(refused.phase)") }
        XCTAssertTrue(UserMessage.isBulgarianSentence(why), why)
    }

    /// What was typed gives way to the paper, and the note does not.
    func testThePaperFillsTheFormAndLeavesTheNote() throws {
        var draft = SoilAnalysisDraft()
        draft.values[.humusPct] = "9"
        draft.notes = "Моя бележка"
        draft.fill(try XCTUnwrap(scan(sample).samples.first).report)
        XCTAssertEqual(draft.values[.phKcl], "5,6")
        XCTAssertNil(draft.values[.humusPct] ?? nil, "not in the report")
        XCTAssertEqual(draft.notes, "Моя бележка")
        XCTAssertEqual(draft.laboratory, "Лаборатория")
    }
}
