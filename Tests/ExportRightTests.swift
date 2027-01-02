import XCTest
@testable import Agrent

/// No download of the farm's files is offered to a role the server refuses
/// every export (agri-saas #3877). `ActiveFarmTests` holds the right itself
/// (`CurrentUser.mayExport`); this holds that each way in asks for it.
///
/// Read from the source: a toolbar's items cannot be read at runtime without
/// a window. Each entry is counted with and without its condition, so one that
/// was renamed or moved fails here rather than passes.
@MainActor
final class ExportRightTests: XCTestCase {
    /// The code of one file, comments out and every run of whitespace one
    /// space, so re-wrapping a line is not a change.
    private func code(_ path: String) throws -> String {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        let text = try String(contentsOf: root.appendingPathComponent("Agrent").appendingPathComponent(path),
                              encoding: .utf8)
        return SignOutHygieneTests.code(text)
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
    }

    private func count(_ needle: String, in text: String) -> Int {
        text.components(separatedBy: needle).count - 1
    }

    private let right = "var offersExport: Bool { people.user?.mayExport ?? true }"

    /// «Дневник (PDF)» over the journal.
    func testTheJournalsDiaryAsksForTheRight() throws {
        let view = try code("Journal/JournalListView.swift")
        XCTAssertTrue(view.contains(right))
        XCTAssertEqual(count("BarAction(\"Дневник (PDF)\"", in: view), 1, "positive control")
        XCTAssertEqual(count("offersExport ? BarAction(\"Дневник (PDF)\"", in: view), 1)
        XCTAssertEqual(count("exportingRecord = true", in: view), 1, "one way in")
        XCTAssertEqual(count("offersExport ? BarAction(SprayRecordsWords.title", in: view), 1)
        XCTAssertEqual(count("exportingSprayings = true", in: view), 1, "one way in")
    }

    /// «Изтегли PDF» and «Дневник на стопанството» on one entry.
    func testAnEntrysPDFAsksForTheRight() throws {
        let view = try code("Journal/JournalDetailView.swift")
        XCTAssertTrue(view.contains(right))
        XCTAssertEqual(count("pdf.download(", in: view), 1, "positive control")
        XCTAssertEqual(count("excel.download(", in: view), 1, "positive control")
        XCTAssertEqual(count("guard treatment.treatmentKind == .spray, offersExport else { return nil }", in: view), 1)
        XCTAssertEqual(count("guard kind != nil, offersExport else { return nil } let title = pdf.generating", in: view), 1)
    }

    /// «Изтегли PDF» after recording, and the note that promises it later.
    func testTheSavedTreatmentsPDFAsksForTheRight() throws {
        let view = try code("Journal/Treatment/TreatmentSavedView.swift")
        XCTAssertTrue(view.contains(right))
        XCTAssertTrue(view.contains(
            "!saved.record.kind.isInBabhRegister || !offersExport { EmptyView() } else if saved.waiting != nil"))
        // The button and the note sit in the branches under it, once each.
        XCTAssertEqual(count("Text(Self.documentLaterNote)", in: view), 1, "positive control")
        XCTAssertEqual(count("} else { documentSection }", in: view), 1, "positive control")
    }

    /// «Файлове за СЕУ и GPS», over all the blocks and on one.
    func testThePacksAskForTheRight() throws {
        for path in ["Locations/LocationsView.swift", "Locations/ParcelMapView.swift"] {
            let view = try code(path)
            XCTAssertTrue(view.contains(right), path)
            XCTAssertEqual(count("BarAction(ExportsWords.title", in: view), 1, "positive control: \(path)")
            XCTAssertEqual(count("offersExport ? BarAction(ExportsWords.title", in: view), 1, path)
            XCTAssertEqual(count(" exporting = true", in: view), 1, "one way in: \(path)")
        }
    }

    /// Selecting ФБ leads only to «Изтегли за СЕУ», so all three ways into it
    /// ask: holding the map, holding a block, and the button on its page.
    func testSelectingBlocksForSeuAsksForTheRight() throws {
        let view = try code("Locations/ParcelMapView.swift")
        XCTAssertTrue(view.contains("var offersBlockSelection: Bool { mode == .orthophoto "
                                    + "&& !(people.user?.isOperator ?? false) && offersExport }"))
        XCTAssertTrue(view.contains("onBlockLongPress: offersBlockSelection ? { startSelection(with: $0) } : nil"))
        XCTAssertTrue(view.contains("let onBlock = offersBlockSelection && block != nil"))
        XCTAssertTrue(view.contains("if offersExport { Button { blockShown = nil startSelection(with: block)"))
        // Those three, the question a hold may ask, and the function itself.
        XCTAssertEqual(count("startSelection(with", in: view), 5, "a new way into the selection")

        // A hold on a block then does what it does off one.
        XCTAssertEqual(MarkerHold.outcome(onBlock: false, mayAdd: false, remembered: nil), .nothing)
        XCTAssertEqual(MarkerHold.outcome(onBlock: false, mayAdd: true, remembered: .block), .addMarker)
    }

    /// The ДНЕВНИК the assistant offers.
    func testTheAssistantsDocumentAsksForTheRight() throws {
        let view = try code("Assistant/AssistantSheet.swift")
        XCTAssertEqual(count("AssistantDocumentButton(document:", in: view), 1, "positive control")
        XCTAssertTrue(view.contains("documents.filter { !$0.isExport || people.user?.mayExport ?? true }"))
    }

    /// Every screen that opens an export is one of those above, so a new one
    /// fails here until it asks too.
    func testNoOtherScreenOpensAnExport() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        let paths = try FileManager.default.subpathsOfDirectory(atPath: root.appendingPathComponent("Agrent").path)
            .filter { $0.hasSuffix(".swift") }
        let openers = ["FarmRecordSheet()", "SprayRecordsSheet()", "ExportsSheet(locationID:", "SeuBlocksSheet(blocks:",
                       "AssistantDocumentButton(document:", "TreatmentDocument()", "TreatmentSpreadsheet()", "TreatmentDocumentButton(document:",
                       "recorder.document(forTreatment: saved"]
        var found: Set<String> = []
        for path in paths {
            let text = try code(path)
            if openers.contains(where: { text.contains($0) }) { found.insert(path) }
        }
        XCTAssertEqual(found, ["Journal/JournalListView.swift", "Journal/JournalDetailView.swift",
                               "Journal/Treatment/TreatmentSavedView.swift", "Locations/LocationsView.swift",
                               "Locations/ParcelMapView.swift", "Assistant/AssistantSheet.swift"])
    }

    /// With its only action hidden the bar has nothing: no empty ⋯, and no
    /// item with nothing in it.
    func testABarWithNothingToOfferHasNoItem() throws {
        XCTAssertEqual(BarActionsLayout.of(BarActions([nil, nil]).actions.count), .none)
        let bar = try code("Design/BarActions.swift")
        XCTAssertEqual(count("ToolbarItem(placement: .primaryAction)", in: bar), 2, "positive control: one button, or ⋯")
        XCTAssertFalse(bar.contains("EmptyView()"))
    }
}
