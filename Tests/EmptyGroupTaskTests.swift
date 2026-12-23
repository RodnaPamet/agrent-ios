import XCTest

/// No read hangs on a view that can be nothing (#428).
///
/// `Group { if loaded { … } }.task { load() }` never loads. Before the
/// read the `Group` holds no view, and a modifier on no view never runs.
/// `UnfinishedTreatmentSection` (#326) had exactly this shape and never
/// showed; «Корекции» (#392) was written the same way and was caught under
/// the fixture seam. A source-reading test, as there is no runtime hook to
/// ask whether a `.task` ever started.
final class EmptyGroupTaskTests: XCTestCase {

    private static let root = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent()

    /// A view that can be nothing, followed by a `.task`, `.onAppear` or
    /// `.onChange`. Two shapes, line-based for this repo's formatting (a
    /// closing brace sits at its opener's own indent):
    ///
    /// - a `Group {` whose whole content is one `if` chain with no final
    ///   `else` — an `else if` is still a condition (#894 widened it from a
    ///   bare `if`, and `.onChange` joined: it too never fires on no view);
    /// - a `@ViewBuilder var` of the same shape, used by name with such a
    ///   modifier after it: «Дом»'s overview hung its consent read on
    ///   exactly this, and never read on a cold launch (#894).
    static func offenders(in text: String) -> [String] {
        let lines = text.components(separatedBy: "\n")
        var found: [String] = []
        for (i, line) in lines.enumerated() where line.trimmingCharacters(in: .whitespaces) == "Group {" {
            let indent = String(line.prefix { $0 == " " })
            guard let body = Self.conditionalBody(lines, after: i, indent: indent) else { continue }
            if Self.modifiers(lines, from: i + 2 + body.count).contains(where: Self.isRead),
               let first = body.first(where: { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }) {
                found.append(first.trimmingCharacters(in: .whitespaces))
            }
        }
        var maybeEmpty: Set<String> = []
        for (i, line) in lines.enumerated() where i > 0
            && lines[i - 1].trimmingCharacters(in: .whitespaces) == "@ViewBuilder" {
            guard let name = Self.viewProperty(line) else { continue }
            if Self.conditionalBody(lines, after: i, indent: String(line.prefix { $0 == " " })) != nil {
                maybeEmpty.insert(name)
            }
        }
        for (i, line) in lines.enumerated() {
            let name = line.trimmingCharacters(in: .whitespaces)
            guard maybeEmpty.contains(name) else { continue }
            if Self.modifiers(lines, from: i + 1).contains(where: Self.isRead) { found.append(name) }
        }
        return found
    }

    /// The lines between an opener at `after` and its closing brace, when
    /// they are one `if` chain with no final `else`; nil otherwise. Comment
    /// lines are left out of the shape but counted in the length.
    private static func conditionalBody(_ lines: [String], after i: Int, indent: String) -> [String]? {
        guard let close = lines[(i + 1)...].firstIndex(where: { $0 == indent + "}" }) else { return nil }
        let all = Array(lines[(i + 1)..<close])
        let code = all.filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }
        guard code.first?.trimmingCharacters(in: .whitespaces).hasPrefix("if ") == true,
              !code.contains(indent + "    } else {"),
              // One chain and nothing beside it: its own closing brace is
              // the body's last line.
              code.last == indent + "    }" else { return nil }
        return all
    }

    /// The name in `var name: some View {`, `private` or not.
    private static func viewProperty(_ line: String) -> String? {
        var rest = line.trimmingCharacters(in: .whitespaces)
        for prefix in ["private ", "fileprivate "] where rest.hasPrefix(prefix) { rest.removeFirst(prefix.count) }
        guard rest.hasPrefix("var "), rest.hasSuffix(": some View {") else { return nil }
        let name = rest.dropFirst(4).dropLast(": some View {".count)
        return name.allSatisfy { $0.isLetter || $0.isNumber || $0 == "_" } && !name.isEmpty ? String(name) : nil
    }

    /// The modifier lines that follow, comments skipped.
    private static func modifiers(_ lines: [String], from start: Int) -> [String] {
        guard start < lines.count else { return [] }
        var out: [String] = []
        for line in lines[start...] {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("//") { continue }
            guard trimmed.hasPrefix(".") else { break }
            out.append(trimmed)
        }
        return out
    }

    private static func isRead(_ modifier: String) -> Bool {
        modifier.contains(".task") || modifier.contains(".onAppear") || modifier.contains(".onChange")
    }

    func testNoReadHangsOnAGroupThatCanBeEmpty() throws {
        let app = Self.root.appendingPathComponent("Agrent")
        let walker = try XCTUnwrap(FileManager.default.enumerator(at: app, includingPropertiesForKeys: nil))
        var files = 0
        for case let url as URL in walker where url.pathExtension == "swift" {
            files += 1
            let text = try String(contentsOf: url, encoding: .utf8)
            XCTAssertEqual(Self.offenders(in: text), [], url.lastPathComponent)
        }
        XCTAssertGreaterThan(files, 100, "positive control: the app's sources were found")
    }

    /// Positive control: #326's own shape is found, and a Group with an
    /// `else`, or with more beside the `if`, is not.
    func testTheCheckSeesTheShape() {
        let broken = """
                Group {
                    if let progress, !progress.complete {
                        unfinished(progress)
                    }
                }
                .task(id: handle) { await read() }
        """
        XCTAssertEqual(Self.offenders(in: broken), ["if let progress, !progress.complete {"])

        let withElse = """
                Group {
                    if let value {
                        Text(value)
                    } else {
                        ProgressView()
                    }
                }
                .task { await load() }
        """
        XCTAssertEqual(Self.offenders(in: withElse), [])

        let elseIfChain = """
                Group {
                    if a {
                        Text("a")
                    } else if let b {
                        Text(b)
                    }
                }
                .onChange(of: a) { load() }
        """
        XCTAssertEqual(Self.offenders(in: elseIfChain), ["if a {"], "an else-if chain can still be empty")
    }

    /// Positive control for the second shape: «Дом»'s overview as #894
    /// first had it — a `@ViewBuilder` chain with no final `else`, its
    /// consent read hung on the property's name.
    func testTheCheckSeesAViewBuilderThatCanBeEmpty() {
        let broken = """
            @ViewBuilder
            private var briefingSection: some View {
                briefingContent
                    .onChange(of: aiConsent.farmDataOn) { _, on in load() }
                    .task { await aiConsent.refreshIfUnknown() }
            }

            @ViewBuilder
            private var briefingContent: some View {
                // Before the person has agreed.
                if aiConsent.needsConsent {
                    Text("a")
                } else if asks {
                    Text("b")
                } else if let payload {
                    Text(payload)
                }
            }
        """
        XCTAssertEqual(Self.offenders(in: broken), ["briefingContent"])

        let fine = broken.replacingOccurrences(of: """
                    Text(payload)
                }
        """, with: """
                    Text(payload)
                } else {
                    ProgressView()
                }
        """)
        XCTAssertNotEqual(fine, broken, "the replacement applied")
        XCTAssertEqual(Self.offenders(in: fine), [], "with a final else it always draws")
    }
}
