import XCTest
@testable import Agrent

/// The top right of every screen (owner, 2026-12-21, #846): «+» a button of
/// its own; one other action a button; two or more behind a single ⋯.
@MainActor
final class BarActionsTests: XCTestCase {
    func testOneActionIsAButtonAndTwoAreTheMenu() {
        XCTAssertEqual(BarActionsLayout.of(0), .none)
        XCTAssertEqual(BarActionsLayout.of(1), .single)
        XCTAssertEqual(BarActionsLayout.of(2), .menu)
        XCTAssertEqual(BarActionsLayout.of(4), .menu)
    }

    func testAnAbsentActionIsNotCounted() {
        let actions = BarActions([nil, BarAction("Времето", systemImage: "cloud.sun") {}, nil])
        XCTAssertEqual(actions.actions.map(\.title), ["Времето"])
        XCTAssertEqual(BarActionsLayout.of(actions.actions.count), .single)
    }

    /// No `.toolbar { … }` puts two loose top-right items side by side: the
    /// others go through `BarActions`, «+» through `ScreenAction`.
    func testNoToolbarHasTwoLooseTopRightItems() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Agrent")
        let files = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil)!
            .compactMap { $0 as? URL }.filter { $0.pathExtension == "swift" }
        XCTAssertGreaterThan(files.count, 100, "positive control: the app's sources were found")
        var crowded: [String] = []
        var blocks = 0
        for file in files {
            let source = try String(contentsOf: file, encoding: .utf8)
            for block in Self.toolbarBlocks(source) {
                blocks += 1
                let loose = [".primaryAction)", ".topBarTrailing)"]
                    .map { block.components(separatedBy: "ToolbarItem(placement: \($0)").count - 1 }
                    .reduce(0, +)
                if loose > 1 { crowded.append("\(file.lastPathComponent): \(loose)") }
            }
        }
        XCTAssertGreaterThan(blocks, 20, "positive control: toolbars were found")
        XCTAssertEqual(crowded, [], "screens with two or more loose top-right items")
    }

    /// The text of each `.toolbar {` up to its closing brace.
    static func toolbarBlocks(_ source: String) -> [Substring] {
        var blocks: [Substring] = []
        var search = source.startIndex
        while let open = source.range(of: ".toolbar {", range: search..<source.endIndex) {
            var depth = 0
            var index = source.index(before: open.upperBound)
            while index < source.endIndex {
                if source[index] == "{" { depth += 1 }
                if source[index] == "}" { depth -= 1; if depth == 0 { break } }
                index = source.index(after: index)
            }
            blocks.append(source[open.lowerBound..<min(index, source.endIndex)])
            search = open.upperBound
        }
        return blocks
    }
}
