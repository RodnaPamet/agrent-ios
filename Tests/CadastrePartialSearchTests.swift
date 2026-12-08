import MapKit
import XCTest
@testable import Agrent

// Partial numbers on the orthophoto map's search (#743; owner, 2026-12-07):
// a ФБ by the start of its number, a cadastral number by its start, and a
// field's имоти. Synthetic numbers only: ЕКАТТЕ 00000 names no settlement.

private let square = ParcelGeometry(type: "MultiPolygon", coordinates: [[[
    [25.11, 42.51], [25.12, 42.51], [25.12, 42.52], [25.11, 42.52], [25.11, 42.51],
]]])

private func parcel(_ id: String, name: String, cadastral: String? = nil, ekatte: String? = nil) -> Parcel {
    Parcel(id: id, name: name, displayName: nil, cropType: nil, areaHa: 1, geometry: square,
           soilType: nil, cadastralId: cadastral, ekatte: ekatte, hasActiveLease: nil, absentFromImportAt: nil)
}

private func national(_ upi: String) -> CadastreParcel {
    CadastreParcel(upi: upi, ekatte: "00000", geometry: square)
}

private func block(_ id: String) -> OrthoBlock {
    OrthoBlock(id: id, usage: "Обработваеми земи", polygons: square.coordinates)
}

// MARK: - Reading what was typed

final class CadastrePrefixQueryTests: XCTestCase {

    /// THE DEFECT: «00000-1365», a ФБ, was dotted into «00000.1365» — a
    /// cadastral number one part short — and found nothing. A ФБ keeps its
    /// dash (owner, 2026-12-06); a three-part dashed number is still dotted.
    func testAФБKeepsItsDashAndACadastralNumberIsStillDotted() {
        XCTAssertEqual(CadastreQuery.numbers(in: "00000-1365 00000-8360-729"), ["00000-1365", "00000.8360.729"])
    }

    func testWhatAФБPrefixIs() {
        for typed in ["00000-", "00000-136", "00000-1365"] {
            XCTAssertTrue(CadastreQuery.isBlockPrefix(typed), typed)
        }
        for typed in ["00000.136", "00000", "0000-1", "00000-1-2", "SYNTH-1"] {
            XCTAssertFalse(CadastreQuery.isBlockPrefix(typed), typed)
        }
    }

    func testWhatACadastralPrefixIs() {
        for typed in ["00000", "00000.", "00000.13", "00000.13."] {
            XCTAssertTrue(CadastreQuery.isCadastralPrefix(typed), typed)
            XCTAssertFalse(CadastreQuery.isMalformedNumber(typed), "\(typed) is not told the format")
        }
        // A whole number is the lookup's, not a prefix; a ФБ is the other kind.
        for typed in ["00000.13.2", "00000-13", "0000.1", "00000.1.2.3", "нива"] {
            XCTAssertFalse(CadastreQuery.isCadastralPrefix(typed), typed)
        }
    }

    /// As agri-saas reads it (`fieldSettlement`): the ЕКАТТЕ, else the start
    /// of the cadastral number, else of a numbered name — which is all the
    /// farm's numbered fields have (measured 2026-12-07).
    func testTheFieldsSettlement() {
        XCTAssertEqual(CadastreQuery.fieldSettlement(of: parcel("p", name: "11111.1", cadastral: "22222.1.1", ekatte: "33333")), "33333")
        XCTAssertEqual(CadastreQuery.fieldSettlement(of: parcel("p", name: "11111.1", cadastral: "22222.1.1")), "22222")
        XCTAssertEqual(CadastreQuery.fieldSettlement(of: parcel("p", name: "00000.13")), "00000")
        XCTAssertEqual(CadastreQuery.fieldSettlement(of: parcel("p", name: "00000-19")), "00000")
        XCTAssertNil(CadastreQuery.fieldSettlement(of: parcel("p", name: "North block")))
        XCTAssertNil(CadastreQuery.fieldSettlement(of: parcel("p", name: "000001.1")))
    }
}

// MARK: - The contract

final class CadastrePrefixContractTests: XCTestCase {

    func testThePrefixAnswerReads() throws {
        let json = """
        {"configured":true,"state":"ok","truncated":true,"invalid":false,"retryAfterSeconds":null,"features":[
          {"type":"Feature","geometry":{"type":"Polygon","coordinates":[[[25.11,42.51],[25.12,42.51],[25.12,42.52],[25.11,42.51]]]},
           "properties":{"upi":"00000.13.2","ekatte":"00000","nusetype":"2100"}},
          {"type":"Feature","geometry":{"type":"Point","coordinates":[25.1,42.5]},
           "properties":{"upi":"00000.13.3","ekatte":"00000","nusetype":null}}
        ]}
        """
        let answer = try JSONDecoder().decode(CadastrePrefixAnswer.self, from: Data(json.utf8))
        XCTAssertEqual(answer.state, .ok)
        XCTAssertTrue(answer.truncated)
        XCTAssertEqual(answer.parcels.map(\.upi), ["00000.13.2"], "a feature that does not read costs that feature")
    }

    /// A state this app does not know is «did not answer», never «nothing there».
    func testAnUnknownStateIsUnavailable() throws {
        let answer = try JSONDecoder().decode(CadastrePrefixAnswer.self,
                                              from: Data(#"{"state":"later","features":[]}"#.utf8))
        XCTAssertEqual(answer.state, .unavailable)
    }

    func testTheBlockSearchReads() throws {
        let json = """
        {"type":"FeatureCollection","year":2025,"truncated":false,"unavailable":false,"invalid":false,"features":[
          {"type":"Feature","geometry":{"type":"MultiPolygon","coordinates":[[[[25.11,42.51],[25.12,42.51],[25.12,42.52],[25.11,42.51]]]]},
           "properties":{"id":"00000-136","usage":"Обработваеми земи","usageCode":"010"}}
        ]}
        """
        let found = try JSONDecoder().decode(OrthoBlockSearch.self, from: Data(json.utf8))
        XCTAssertEqual(found.blocks.map(\.id), ["00000-136"])
        XCTAssertFalse(found.unavailable)
    }

    func testThePathsAreTheFarmsAndEscapeTheNumber() {
        XCTAssertTrue(CadastreAPI.searchPath("00000.13").hasSuffix("/cadastre/parcels/search?q=00000.13"))
        XCTAssertTrue(OrthophotoAPI.blockSearchPath("00000-136").hasSuffix("/ortho/blocks/search?q=00000-136"))
        XCTAssertTrue(CadastreAPI.fieldPath(locationID: "loc_a", parcelID: "p1")
            .hasSuffix("/locations/loc_a/parcels/p1/cadastre"))
    }
}

// MARK: - The store

@MainActor
final class CadastrePartialSearchStoreTests: XCTestCase {

    private actor Calls {
        private(set) var asked: [String] = []
        func record(_ q: String) { asked.append(q) }
    }

    private static func openBlock() throws -> Location {
        try JSONDecoder().decode(Location.self, from: Data("""
        {"id":"loc_a","name":"Блок А","status":"ACTIVE","boundsJson":null}
        """.utf8))
    }

    private func index(_ open: Location) -> FarmParcelIndex {
        FarmParcelIndex(loadBlocks: { publish in publish(.loaded([open], .fresh)) },
                        loadParcels: { id, publish in
                            publish(.loaded(ParcelsResponse(locationId: id, bounds: nil, parcels: []), .fresh))
                        })
    }

    /// A ФБ number reaches the ФБ search, never the cadastre, and its blocks
    /// are results the map draws and the button walks.
    func testAФБNumberFindsItsBlocks() async throws {
        let open = try Self.openBlock()
        let calls = Calls()
        let store = CadastreSearchStore(
            index: index(open),
            lookup: { _ in XCTFail("not a cadastral number"); return CadastreLookup() },
            prefixSearch: { _ in XCTFail("not a cadastral prefix"); return CadastrePrefixAnswer() },
            blockSearch: { q in
                await calls.record(q)
                return OrthoBlockSearch(blocks: [block("00000-136"), block("00000-1365")])
            })
        await store.search("00000-136", in: open, parcels: [], national: true)
        XCTAssertTrue(store.isChecking, "the search is still being asked")
        await store.checkCadastre()
        let asked = await calls.asked
        XCTAssertEqual(asked, ["00000-136"])
        XCTAssertEqual(store.results.map(\.id), ["fb:00000-136", "fb:00000-1365"])
        XCTAssertEqual(store.results.first?.place, [CadastreSearchWords.physicalBlock, "Обработваеми земи"])
        XCTAssertEqual(store.drawable.count, 2)
        XCTAssertTrue(store.outcome?.notInFarm.isEmpty ?? false)
    }

    /// A partial cadastral number: the farm's own exact match FIRST, then
    /// everything that starts with it; a cut list says so.
    func testACadastralPrefixFindsTheFarmsFieldThenItsИмоти() async throws {
        let open = try Self.openBlock()
        let store = CadastreSearchStore(
            index: index(open),
            prefixSearch: { q in
                XCTAssertEqual(q, "00000.13")
                return CadastrePrefixAnswer(parcels: [national("00000.13.2"), national("00000.13.10")], truncated: true)
            })
        await store.search("00000.13", in: open, parcels: [parcel("p1", name: "00000.13")], national: true)
        XCTAssertEqual(store.results.map(\.id), ["parcel:p1"], "the farm's answer at once")
        await store.checkCadastre()
        let outcome = try XCTUnwrap(store.outcome)
        XCTAssertEqual(outcome.results.map(\.id), ["parcel:p1", "upi:00000.13.2", "upi:00000.13.10"])
        XCTAssertEqual(outcome.truncated, ["00000.13"])
        XCTAssertTrue(CadastreSearchWords.notes(outcome).contains { $0.contains("Показани са първите 50") })
    }

    /// Nothing starts with it: «не е намерен». The Ministry did not answer:
    /// unchecked, with the reason — never «не е намерен».
    func testNothingFoundIsNotFoundAndNoAnswerIsUnchecked() async throws {
        let open = try Self.openBlock()
        let store = CadastreSearchStore(
            index: index(open),
            prefixSearch: { _ in CadastrePrefixAnswer(parcels: []) },
            blockSearch: { _ in OrthoBlockSearch(blocks: [], unavailable: true) })
        await store.search("00000.99 00000-77", in: open, parcels: [], national: true)
        await store.checkCadastre()
        let outcome = try XCTUnwrap(store.outcome)
        XCTAssertEqual(outcome.notFound, ["00000.99"])
        XCTAssertEqual(outcome.unchecked, ["00000-77"])
        XCTAssertEqual(outcome.problem, .unavailable)
    }

    /// A settlement still downloading is asked again, that piece only.
    func testAPendingPrefixIsAskedAgain() async throws {
        let open = try Self.openBlock()
        let calls = Calls()
        let store = CadastreSearchStore(
            index: index(open),
            prefixSearch: { q in
                await calls.record(q)
                return await calls.asked.count == 1
                    ? CadastrePrefixAnswer(state: .pending, retryAfterSeconds: 5)
                    : CadastrePrefixAnswer(parcels: [national("00000.13.2")])
            },
            retryDelay: { _ in .zero })
        await store.search("00000.13", in: open, parcels: [], national: true)
        await store.checkCadastre()
        let asked = await calls.asked
        XCTAssertEqual(asked, ["00000.13", "00000.13"])
        XCTAssertEqual(store.results.map(\.id), ["upi:00000.13.2"])
        XCTAssertFalse(store.isChecking)
    }

    /// A MECHANISATOR is never sent to the server's searches.
    func testAMechanisatorAsksNoOne() async throws {
        let open = try Self.openBlock()
        let store = CadastreSearchStore(
            index: index(open),
            prefixSearch: { _ in XCTFail("asked"); return CadastrePrefixAnswer() },
            blockSearch: { _ in XCTFail("asked"); return OrthoBlockSearch(blocks: []) })
        await store.search("00000.13 00000-1", in: open, parcels: [], national: false)
        await store.checkCadastre()
        XCTAssertEqual(store.outcome?.notInFarm, ["00000.13", "00000-1"])
        XCTAssertFalse(store.isChecking)
    }
}

// MARK: - «Парцели в блока»

@MainActor
final class FieldCadastreStoreTests: XCTestCase {

    func testWaitsForTheSettlementThenLists() async {
        var rounds = 0
        let store = FieldCadastreStore(read: {
            await MainActor.run { rounds += 1 }
            return await MainActor.run { rounds } == 1
                ? CadastrePrefixAnswer(state: .pending, retryAfterSeconds: 5)
                : CadastrePrefixAnswer(parcels: [national("00000.13.2")])
        }, delay: { _ in .zero })
        await store.load()
        XCTAssertEqual(rounds, 2)
        XCTAssertEqual(store.phase.parcels.map(\.upi), ["00000.13.2"])
    }

    func testPastTheBudgetItSaysStillLoading() async {
        let store = FieldCadastreStore(read: { CadastrePrefixAnswer(state: .pending) },
                                       delay: { _ in .milliseconds(10) }, retryBudget: .milliseconds(25))
        await store.load()
        XCTAssertEqual(store.phase, .failed(CadastreSearchWords.reason(.stillLoading)))
    }

    func testUnavailableIsSaidAsTheCadastreNotAnswering() async {
        let store = FieldCadastreStore(read: { CadastrePrefixAnswer(state: .unavailable) })
        await store.load()
        XCTAssertEqual(store.phase, .failed(CadastreSearchWords.reason(.unavailable)))
    }

    func testTheWordsAreBulgarian() {
        XCTAssertEqual(FieldCadastreWords.count(1), "1 парцел")
        XCTAssertEqual(FieldCadastreWords.count(118), "118 парцела")
    }
}

// MARK: - The имоти's sizes (owner, 2026-12-08)

final class GeodesicAreaTests: XCTestCase {

    private func ring(_ lon: Double, _ lat: Double, _ d: Double) -> [[Double]] {
        [[lon, lat], [lon + d, lat], [lon + d, lat + d], [lon, lat + d], [lon, lat]]
    }

    /// A 0.01° square at 42.5°N: 913 дка on the sphere, 912.9 on the WGS84
    /// ellipsoid (worked by hand) — the server's `ST_Area(geography)` side.
    func testASquaresAreaInDecares() throws {
        let square = ParcelGeometry(type: "MultiPolygon", coordinates: [[ring(25.0, 42.5, 0.01)]])
        let area = try XCTUnwrap(square.geodesicArea)
        XCTAssertEqual(area.decares, 913, accuracy: 913 * 0.01)
        XCTAssertEqual(area.text, "\(Num.text(area.decares)) дка")
    }

    func testAHoleIsTakenOutAndPolygonsAdd() throws {
        let outer = ring(25.0, 42.5, 0.01), hole = ring(25.002, 42.502, 0.005)
        let holed = try XCTUnwrap(ParcelGeometry(type: "MultiPolygon", coordinates: [[outer, hole]]).geodesicArea)
        let whole = try XCTUnwrap(ParcelGeometry(type: "MultiPolygon", coordinates: [[outer]]).geodesicArea)
        let small = try XCTUnwrap(ParcelGeometry(type: "MultiPolygon", coordinates: [[hole]]).geodesicArea)
        XCTAssertEqual(holed.decares, whole.decares - small.decares, accuracy: 0.01)
        let two = try XCTUnwrap(ParcelGeometry(type: "MultiPolygon", coordinates: [[outer], [hole]]).geodesicArea)
        XCTAssertEqual(two.decares, whole.decares + small.decares, accuracy: 0.01)
    }

    func testNothingUsableIsNoAreaNotZero() {
        XCTAssertNil(ParcelGeometry(type: "MultiPolygon", coordinates: []).geodesicArea)
        XCTAssertNil(ParcelGeometry(type: "MultiPolygon", coordinates: [[[[25, 42], [25.1, 42]]]]).geodesicArea)
    }
}

final class FieldCadastreWordsTests: XCTestCase {
    /// Owner, 2026-12-08: «Парцели в блока» — the field is the block, the
    /// cadastre's имоти in it are its parcels — throughout the page.
    func testThePageSpeaksOfTheBlocksParcels() {
        XCTAssertEqual(FieldCadastreWords.title, "Парцели в блока")
        XCTAssertEqual(FieldCadastreWords.row, "Парцели в блока")
        for text in [FieldCadastreWords.rowHint, FieldCadastreWords.loading, FieldCadastreWords.none,
                     FieldCadastreWords.noSettlement, FieldCadastreWords.truncated] {
            XCTAssertFalse(text.contains("имот"), text)
            XCTAssertFalse(text.contains("пол"), text)
            XCTAssertTrue(text.contains("парцел"), text)
        }
    }
}

final class FieldCadastreSelectionTests: XCTestCase {

    private func ring(_ lon: Double, _ lat: Double, _ d: Double) -> [[Double]] {
        [[lon, lat], [lon + d, lat], [lon + d, lat + d], [lon, lat + d], [lon, lat]]
    }

    private func parcel(_ upi: String, _ lon: Double, _ lat: Double, _ d: Double) -> CadastreParcel {
        CadastreParcel(upi: upi, geometry: ParcelGeometry(type: "MultiPolygon", coordinates: [[ring(lon, lat, d)]]))
    }

    /// «Общо»: every parcel while none is picked, the picked ones otherwise.
    func testTheTotalIsAllThenThePicked() throws {
        let a = parcel("00000.13.1", 25.0, 42.5, 0.001), b = parcel("00000.13.2", 25.001, 42.5, 0.001)
        let all = try XCTUnwrap(FieldCadastreRules.total([a, b], selected: []))
        let one = try XCTUnwrap(FieldCadastreRules.total([a, b], selected: ["00000.13.2"]))
        XCTAssertEqual(all.decares, (a.geometry.geodesicArea?.decares ?? 0) + (b.geometry.geodesicArea?.decares ?? 0),
                       accuracy: 0.001)
        XCTAssertEqual(one.decares, b.geometry.geodesicArea?.decares ?? 0, accuracy: 0.001)
        let bare = CadastreParcel(upi: "00000.13.3", geometry: ParcelGeometry(type: "MultiPolygon", coordinates: []))
        XCTAssertNil(FieldCadastreRules.total([bare], selected: []), "no outline, no total — never zero")
    }

    /// A tap picks the parcel under it — the smaller where two overlap —
    /// and nothing outside every parcel.
    func testATapFindsTheParcelUnderIt() {
        let big = parcel("00000.13.1", 25.0, 42.5, 0.01), small = parcel("00000.13.2", 25.002, 42.502, 0.002)
        let inBoth = CLLocationCoordinate2D(latitude: 42.503, longitude: 25.003)
        let inBigOnly = CLLocationCoordinate2D(latitude: 42.508, longitude: 25.008)
        let outside = CLLocationCoordinate2D(latitude: 42.6, longitude: 25.1)
        XCTAssertEqual(FieldCadastreRules.parcel(at: inBoth, in: [big, small]), "00000.13.2")
        XCTAssertEqual(FieldCadastreRules.parcel(at: inBigOnly, in: [big, small]), "00000.13.1")
        XCTAssertNil(FieldCadastreRules.parcel(at: outside, in: [big, small]))
    }

    /// A hole is not part of the parcel.
    func testAHoleIsOutside() {
        let holed = ParcelGeometry(type: "MultiPolygon", coordinates: [[ring(25.0, 42.5, 0.01), ring(25.004, 42.504, 0.002)]])
        XCTAssertFalse(holed.contains(CLLocationCoordinate2D(latitude: 42.505, longitude: 25.005)))
        XCTAssertTrue(holed.contains(CLLocationCoordinate2D(latitude: 42.501, longitude: 25.001)))
    }

    func testTheWords() {
        XCTAssertEqual(FieldCadastreWords.total, "Общо")
        XCTAssertEqual(FieldCadastreWords.picked(3, of: 118), "Избрани: 3 от 118")
        for text in [FieldCadastreWords.rowHint(chosen: true), FieldCadastreWords.rowHint(chosen: false),
                     FieldCadastreWords.clear] {
            XCTAssertNil(text.range(of: "[A-Za-z]", options: .regularExpression), "a Latin letter in «\(text)»")
        }
    }
}
