import XCTest
@testable import Agrent

/// «Почва» (owner, 2026-11-26): the soil guide reads as the server sends it,
/// every topic names its documents, and an assistant answer drawn from the
/// guide offers a way into it on the phone.
final class SoilGuideTests: XCTestCase {

    /// `GET /api/t/{farm}/knowledge/soil-guide?lang=bg` as the server sends it
    /// (`Tests/Fixtures/soil-guide.json`, dumped from the server's module).
    private func guide() throws -> SoilGuide {
        let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "soil-guide", withExtension: "json"))
        return try JSONDecoder().decode(SoilGuide.self, from: Data(contentsOf: url))
    }

    func testTheServersAnswerReadsWithEveryTopicSourced() throws {
        let guide = try guide()
        XCTAssertEqual(guide.sections.count, 30)
        XCTAssertEqual(guide.groups?.count, 8)
        for section in guide.sections {
            XCTAssertFalse(section.points.isEmpty, section.id)
            XCTAssertFalse(section.sources.isEmpty, "\(section.id) names no document")
            for source in section.sources {
                XCTAssertNotNil(source.link, "\(source.id) has no address Safari opens")
            }
        }
        let nitrogen = try XCTUnwrap(guide.sections.first { $0.id == "nitrogen" })
        XCTAssertEqual(nitrogen.title, "Азотни торове: кога и колко")
        XCTAssertTrue(nitrogen.points.contains { $0.contains("17 кг азот на декар") })
    }

    /// A topic or source the server adds later is shown, not a decode failure.
    func testAnUnknownTopicAndAnExtraFieldStillRead() throws {
        let json = #"""
        {"sections":[{"id":"something-new","title":"Ново","summary":"Кратко.","points":["Точка."],
          "sources":[{"id":"later","title":"Документ","publisher":"МЗХ","year":2027,"url":"https://example.org/x","kind":"official","extra":1}]}],
         "updated":"2027-01-01"}
        """#
        let guide = try JSONDecoder().decode(SoilGuide.self, from: Data(json.utf8))
        XCTAssertEqual(guide.sections.first?.id, "something-new")
        XCTAssertEqual(SoilWords.sourceMeta(try XCTUnwrap(guide.sections.first?.sources.first)), "МЗХ, 2027")
    }

    /// Owner, 2026-12-17: browsed by subject — every topic under its group,
    /// in the server's order, the textbook's topics among them.
    func testTheTopicsReadUnderTheirSubjectGroups() throws {
        let blocks = try guide().blocks
        XCTAssertEqual(blocks.compactMap(\.group?.title).first, "Какво е почвата")
        XCTAssertEqual(blocks.count, 8)
        XCTAssertTrue(blocks.allSatisfy { $0.group != nil && !$0.sections.isEmpty })
        XCTAssertEqual(blocks.flatMap(\.sections).count, 30)
        let bulgarian = try XCTUnwrap(blocks.first { $0.group?.id == "bulgarian-soils" })
        XCTAssertTrue(bulgarian.sections.contains { $0.id == "chernozems" })
        XCTAssertEqual(bulgarian.sections.first { $0.id == "chernozems" }?.sources.first?.title, "Почвознание")
    }

    /// A server from before the groups: one untitled block, every topic in it.
    func testWithoutGroupsTheListStaysFlat() throws {
        let json = #"{"sections":[{"id":"a","title":"А","summary":"С.","points":["Т."],"sources":[]}]}"#
        let guide = try JSONDecoder().decode(SoilGuide.self, from: Data(json.utf8))
        XCTAssertEqual(guide.blocks.count, 1)
        XCTAssertNil(guide.blocks.first?.group)
        XCTAssertEqual(guide.blocks.first?.sections.map(\.id), ["a"])
    }

    /// A topic no group names is still listed, last — never dropped.
    func testATopicNoGroupNamesIsStillShown() throws {
        let json = #"{"sections":[{"id":"a","title":"А","summary":"С.","points":["Т."],"sources":[]},{"id":"b","title":"Б","summary":"С.","points":["Т."],"sources":[]}],"groups":[{"id":"g","title":"Група","intro":"Въведение.","sectionIds":["a","missing"]}]}"#
        let blocks = try JSONDecoder().decode(SoilGuide.self, from: Data(json.utf8)).blocks
        XCTAssertEqual(blocks.map { $0.sections.map(\.id) }, [["a"], ["b"]])
        XCTAssertEqual(blocks.map { $0.group?.id }, ["g", nil])
    }

    func testOnlyAWebAddressBecomesALink() {
        let source = SoilGuide.Source(id: "x", title: "Документ", publisher: "МЗХ", year: 2024, url: "javascript:alert(1)")
        XCTAssertNil(source.link)
    }

    func testThePathIsTheOpenFarmsAndBulgarian() {
        XCTAssertTrue(SoilGuideAPI.path.hasPrefix(FarmPath.prefix))
        XCTAssertTrue(SoilGuideAPI.path.hasSuffix("/knowledge/soil-guide?lang=bg"))
    }

    /// The assistant's soil answers link the web page; the phone opens its
    /// own «Почва» for that, with or without the farm in front of the route.
    @MainActor
    func testAnAnswerFromTheGuideOffersTheGuide() {
        let soil = AssistantLink(route: "/knowledge/soil", label: "Азотни торове: кога и колко")
        let withFarm = AssistantLink(route: "/t/synthetic-farm/knowledge/soil", label: "Почва")
        XCTAssertTrue(AssistantSheet.opensSoilGuide(soil))
        XCTAssertTrue(AssistantSheet.opensSoilGuide(withFarm))
        XCTAssertEqual(AssistantSheet.followable([soil], bar: [], farm: nil), [soil], "no farm or bar needed to read it")
        let other = AssistantLink(route: "/knowledge/satellite", label: "Сателит")
        XCTAssertFalse(AssistantSheet.opensSoilGuide(other))
        XCTAssertEqual(AssistantSheet.followable([other], bar: [], farm: "synthetic-farm"), [])
    }
}
