import XCTest
@testable import Agrent

/// Every page under a floating corner button ends with room for it (owner,
/// 2026-12-19: «the last row is never clean for reading»; #790). The room is
/// a content margin, which reaches every scroll view below — so each sideways
/// strip and text editor gives it back (`clearsNoCorner`), or it would grow
/// by the clearance at its foot.
final class CornerClearanceTests: XCTestCase {
    private let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()

    private func sources() throws -> [(String, String)] {
        let base = root.appendingPathComponent("Agrent")
        let files = FileManager.default.enumerator(at: base, includingPropertiesForKeys: nil)?
            .compactMap { $0 as? URL }.filter { $0.pathExtension == "swift" } ?? []
        return try files.map { ($0.lastPathComponent, try String(contentsOf: $0, encoding: .utf8)) }
    }

    private func count(_ needle: String, in text: String) -> Int {
        text.components(separatedBy: needle).count - 1
    }

    func testEverySidewaysStripAndTextEditorGivesTheRoomBack() throws {
        var checked = 0
        for (name, text) in try sources() {
            let strips = count("ScrollView(.horizontal", in: text) + count("TextEditor(", in: text)
            guard strips > 0 else { continue }
            checked += strips
            XCTAssertGreaterThanOrEqual(count(".clearsNoCorner()", in: text), strips,
                                        "\(name): a sideways ScrollView or a TextEditor without .clearsNoCorner()")
        }
        XCTAssertGreaterThan(checked, 0, "positive control: the app has sideways strips")
    }

    func testTheCornerButtonsAndTheAssistantLeaveTheRoom() throws {
        let all = Dictionary(try sources(), uniquingKeysWith: { a, _ in a })
        let floating = try XCTUnwrap(all["FloatingBack.swift"])
        XCTAssertEqual(count(".clearsFloatingCorner()", in: floating), 2, "FloatingBack and FloatingClose")
        XCTAssertTrue(all.values.contains { $0.contains("func assistantLauncher") && $0.contains(".clearsFloatingCorner()") })
        XCTAssertEqual(FloatingCorner.clearance, 76)
    }
}
