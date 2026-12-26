import XCTest
import CoreLocation
@testable import Agrent

/// ДЗЕС 8 landscape features on the phone (agri-saas #3576): the routes, the
/// decode (an unknown kind still reads), the words, and «Изтрий» going
/// through the five seconds of «Отмени» before it is sent.
@MainActor
final class LandscapeFeaturesTests: XCTestCase {

    private let json = #"""
    {"parcelId":"p1","scannedAt":"2026-12-18T04:20:00.000Z","scanPending":false,"woodlandM2":51440,
     "noCutting":{"from":"03-01","to":"07-31"},"attribution":"x",
     "features":[
       {"id":"f1","kind":"SINGLE_TREE","status":"SUGGESTED","geometry":{"type":"MultiPolygon","coordinates":[[[[24.6,43.4],[24.601,43.4],[24.601,43.401],[24.6,43.4]]]]},
        "areaM2":80,"lengthM":10.2,"widthM":8.9,"maxHeightM":12,"imageryDate":"2020-02-18","source":"meta-chm-v1","satelliteCheck":"CLEARED_SUSPECT","satelliteCheckedAt":"2026-12-18T05:00:00.000Z"},
       {"id":"f2","kind":"SOMETHING_NEW","status":"CONFIRMED","geometry":null,
        "areaM2":300,"lengthM":80,"widthM":4,"maxHeightM":3,"imageryDate":null,"source":"farmer"}]}
    """#

    /// The row's height is never animated: a List keeps the content in the
    /// middle while it grows, and the title slid through the text (2026-12-26).
    func testAFoldingTitleMovesOnlyItsArrow() throws {
        let file = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Agrent/Design/FoldingTitle.swift")
        let source = try String(contentsOf: file, encoding: .utf8)
        XCTAssertFalse(source.contains("withAnimation"))
        XCTAssertTrue(source.contains(".geometryGroup()"), "the press's own animation carries the title along")
        XCTAssertTrue(source.contains(".animation(still ? nil : .easeInOut(duration: 0.2)) {"))
    }

    /// Folded until the title is pressed (owner, 2026-12-26), and what a
    /// button of the section could not do is said either way.
    func testTheLandSectionsStartFolded() throws {
        let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Agrent/Locations")
        for file in ["NitrateZoneSection.swift", "LandscapeFeaturesSection.swift"] {
            let source = try String(contentsOf: folder.appendingPathComponent(file), encoding: .utf8)
            XCTAssertTrue(source.contains("@State private var open = false"), file)
            XCTAssertTrue(source.contains("FoldingTitle("), file)
        }
        let landscape = try String(contentsOf: folder.appendingPathComponent("LandscapeFeaturesSection.swift"), encoding: .utf8)
        let body = try XCTUnwrap(landscape.components(separatedBy: "private var details").first)
        XCTAssertTrue(body.contains("if let failure = store.failure"), "a refusal would be hidden with the section")
    }

    private func answer() async throws -> ParcelLandscapeFeatures {
        try await LandscapeFeaturesAPI.decode(from: Data(json.utf8))
    }

    func testThePaths() {
        XCTAssertTrue(LandscapeFeaturesAPI.path("p 1").hasSuffix("/agro/parcels/p%201/landscape-features"))
        XCTAssertTrue(LandscapeFeaturesAPI.featurePath("f 1").hasSuffix("/agro/landscape-features/f%201"))
    }

    func testDecodeAndAnUnknownKind() async throws {
        let a = try await answer()
        XCTAssertEqual(a.features.map(\.kind), [.singleTree, .other])
        XCTAssertFalse(a.features[0].isConfirmed)
        XCTAssertTrue(a.features[1].isConfirmed)
        XCTAssertEqual(a.features[0].geometry?.mapPolygons.count, 1)
    }

    func testTheWords() async throws {
        let a = try await answer()
        XCTAssertEqual(LandscapeWords.kind(a.features[0].kind), "Отделно дърво")
        XCTAssertEqual(LandscapeWords.measures(a.features[0]), "10 × 9 м, до 12 м височина")
        XCTAssertEqual(LandscapeWords.imagery(a.features[0]), "снимка от 2020")
        XCTAssertNil(LandscapeWords.imagery(a.features[1]))
        // The 12-month Sentinel-2 check (agri-saas #3583); absent reads as no line.
        XCTAssertEqual(a.features[0].satelliteCheck, .clearedSuspect)
        XCTAssertEqual(LandscapeWords.satellite(a.features[0]), "Вероятно изсечен — проверете на място. Миналото лято не е зелен като дървета (Sentinel-2).")
        XCTAssertNil(a.features[1].satelliteCheck)
        XCTAssertNil(LandscapeWords.satellite(a.features[1]))
        XCTAssertEqual(LandscapeWords.noCutting(a.noCutting), "Без рязане на живи плетове и дървета от 1 март до 31 юли (ДЗЕС 8в).")
        XCTAssertEqual(LandscapeWords.woodland(a.woodlandM2), "Гора над 0,3 ха наблизо: 5,1 ха — тя не е елемент на ландшафта.")
    }

    /// Low scrub (agri-saas #3584): its own name, no height, and the note
    /// that it is an area to check, not a ДЗЕС 8 feature.
    func testLowScrubReadsAsAnAreaToCheck() async throws {
        let one = #"""
        {"parcelId":"p1","scannedAt":null,"scanPending":false,"woodlandM2":0,"noCutting":{"from":"03-01","to":"07-31"},"attribution":"x",
         "features":[{"id":"s1","kind":"LOW_SCRUB","status":"SUGGESTED","geometry":null,"areaM2":1600,"lengthM":42.4,"widthM":37.8,
                      "maxHeightM":0,"imageryDate":null,"source":"sentinel2-ndvi-v1"}]}
        """#
        let f = try await LandscapeFeaturesAPI.decode(from: Data(one.utf8)).features[0]
        XCTAssertEqual(f.kind, .lowScrub)
        XCTAssertEqual(LandscapeWords.kind(f.kind), "Храсти за проверка")
        XCTAssertEqual(LandscapeWords.measures(f), "42 × 38 м, зелено, докато нивата е гола")
        XCTAssertEqual(LandscapeWords.note(f), "Това не е елемент по ДЗЕС 8. Проверете дали нивата не обраства с храсти или плевели.")
        XCTAssertNil(LandscapeWords.imagery(f))
    }

    /// Over 1 ha (owner 2026-12-19): a part of the field, said by its area.
    func testAGreenPartIsSaidByItsArea() async throws {
        let one = #"""
        {"parcelId":"p1","scannedAt":null,"scanPending":false,"woodlandM2":0,"noCutting":{"from":"03-01","to":"07-31"},"attribution":"x",
         "features":[{"id":"g1","kind":"GREEN_PART","status":"SUGGESTED","geometry":null,"areaM2":64538,"lengthM":1064,"widthM":263,
                      "maxHeightM":0,"imageryDate":null,"source":"sentinel2-ndvi-v1"}]}
        """#
        let f = try await LandscapeFeaturesAPI.decode(from: Data(one.utf8)).features[0]
        XCTAssertEqual(f.kind, .greenPart)
        XCTAssertEqual(LandscapeWords.kind(f.kind), "Част от нивата, зелена цял сезон")
        XCTAssertEqual(LandscapeWords.measures(f), "6,5 ха, зелена, докато останалата нива е гола")
        XCTAssertEqual(LandscapeWords.note(f), "Друга култура, ливада или неизползвана част? Това не е елемент по ДЗЕС 8.")
    }

    func testOnlyLowScrubCarriesTheNote() async throws {
        let tree = try await answer().features[0]
        XCTAssertNil(LandscapeWords.note(tree))
    }

    /// Hidden at once, sent only after the window; «Отмени» sends nothing.
    func testDeleteWaitsOutTheUndoWindow() async throws {
        let a = try await answer()
        var sent: [String] = []
        let store = LandscapeFeaturesStore(parcelID: "p1", window: .milliseconds(50), api: .init(
            list: { a.features }, forget: { sent.append($0) }, forgetAll: {}))
        await store.load()
        XCTAssertEqual(store.features.count, 2)

        store.delete(a.features[0])
        XCTAssertEqual(store.features.map(\.id), ["f2"])
        store.list.undo()
        XCTAssertEqual(store.features.count, 2)
        try await Task.sleep(for: .milliseconds(150))
        XCTAssertEqual(sent, [])

        store.delete(a.features[0])
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertEqual(sent, ["f1"])
    }

    // MARK: - Marking on the parcel (#778)

    func testTheDraftNeedsThreeCornersAndUndoesTheLast() {
        var d = LandscapeDraft()
        XCTAssertFalse(d.canSave)
        XCTAssertFalse(d.canUndo)
        d.add(.init(latitude: 43.4, longitude: 24.6))
        d.add(.init(latitude: 43.4, longitude: 24.61))
        XCTAssertFalse(d.canSave)
        d.add(.init(latitude: 43.41, longitude: 24.61))
        XCTAssertTrue(d.canSave)
        XCTAssertEqual(d.ring, [[24.6, 43.4], [24.61, 43.4], [24.61, 43.41]])
        d.undo()
        XCTAssertEqual(d.corners.count, 2)
        d.clear()
        XCTAssertFalse(d.canUndo)
    }

    func testARedrawStartsFromTheOutlineOpen() {
        let closed = [CLLocationCoordinate2D(latitude: 43.4, longitude: 24.6), .init(latitude: 43.4, longitude: 24.61),
                      .init(latitude: 43.41, longitude: 24.61), .init(latitude: 43.4, longitude: 24.6)]
        XCTAssertEqual(LandscapeDraft(seed: closed).corners.count, 3)
    }

    func testTheBodiesAreGeoJSONWithAClosedRing() throws {
        let ring: [LandscapeFeaturesAPI.LonLat] = [[24.6, 43.4], [24.61, 43.4], [24.61, 43.41]]
        let create = try JSONSerialization.jsonObject(with: JSONEncoder().encode(
            LandscapeFeaturesAPI.CreateBody(kind: "HEDGEROW", geometry: .init(ring: ring)))) as! [String: Any]
        XCTAssertEqual(create["kind"] as? String, "HEDGEROW")
        let geometry = create["geometry"] as! [String: Any]
        XCTAssertEqual(geometry["type"] as? String, "Polygon")
        let coords = geometry["coordinates"] as! [[[Double]]]
        XCTAssertEqual(coords[0].count, 4)
        XCTAssertEqual(coords[0].first, coords[0].last)
        let kind = try JSONSerialization.jsonObject(with: JSONEncoder().encode(LandscapeFeaturesAPI.KindBody(kind: "TREE_ROW"))) as! [String: Any]
        XCTAssertEqual(kind as? [String: String], ["kind": "TREE_ROW"])
        XCTAssertTrue(LandscapeFeaturesAPI.geometryPath("f 1").hasSuffix("/agro/landscape-features/f%201/geometry"))
    }

    func testADrawnFeatureSaysItsSizeOnlyAndOnlyDZES8KindsAreOffered() async throws {
        let one = #"""
        {"parcelId":"p1","scannedAt":null,"scanPending":false,"woodlandM2":0,"noCutting":{"from":"03-01","to":"07-31"},"attribution":"x",
         "features":[{"id":"d1","kind":"HEDGEROW","status":"CONFIRMED","geometry":null,"areaM2":480,"lengthM":80.2,"widthM":6.1,
                      "maxHeightM":0,"imageryDate":null,"source":"farmer"}]}
        """#
        let f = try await LandscapeFeaturesAPI.decode(from: Data(one.utf8)).features[0]
        XCTAssertTrue(f.isDrawn)
        XCTAssertEqual(LandscapeWords.measures(f), "80 × 6 м")
        XCTAssertEqual(LandscapeFeature.farmerKinds, [.singleTree, .treeRow, .treeGroup, .hedgerow])
    }

    // A redraw's seed is thinned (owner, 2026-12-19: «a very big lag»): a
    // pixel-traced outline of 200 corners comes down to its shape.
    func testATracedOutlineIsThinnedToItsShape() {
        // A 120 × 20 m strip near Lovech, traced with a corner every metre
        // and a few centimetres of jitter on the long sides.
        let lat = 43.13, lon = 24.71
        let m = (lat: 1 / 110_540.0, lon: 1 / (111_320.0 * cos(lat * .pi / 180)))
        var ring: [CLLocationCoordinate2D] = []
        for x in 0...120 { ring.append(.init(latitude: lat, longitude: lon + Double(x) * m.lon)) }
        for x in stride(from: 120, through: 0, by: -1) {
            let jitter = x % 2 == 0 ? 0.05 : -0.05
            ring.append(.init(latitude: lat + (20 + jitter) * m.lat, longitude: lon + Double(x) * m.lon))
        }
        let draft = LandscapeDraft(seed: ring)
        XCTAssertLessThanOrEqual(draft.corners.count, LandscapeDraft.seedMaxCorners)
        XCTAssertGreaterThanOrEqual(draft.corners.count, 4, "the strip keeps its four corners")
        // The far corners survive.
        XCTAssertTrue(draft.corners.contains { abs($0.longitude - (lon + 120 * m.lon)) < 1e-9 })
    }

    func testAFewCornersAreLeftAlone() {
        let triangle = [CLLocationCoordinate2D(latitude: 43, longitude: 24),
                        .init(latitude: 43.001, longitude: 24), .init(latitude: 43, longitude: 24.001)]
        XCTAssertEqual(LandscapeDraft(seed: triangle).corners.count, 3)
        let square = triangle + [.init(latitude: 43.001, longitude: 24.001)]
        XCTAssertEqual(LandscapeDraft.thinned(square).count, 4, "every corner of a square changes its shape")
    }
}
