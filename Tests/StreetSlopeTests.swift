import XCTest
@testable import Agrent

/// «Наклон на улица» on the phone (agri-saas #3597): the routes, the decode
/// of both answers (with and without elevation data), the words, and the busy
/// answer read as «wait», not as a failure.
@MainActor
final class StreetSlopeTests: XCTestCase {

    /// The platform farm only, for now (owner 2026-12-19): every member
    /// there, nobody elsewhere, and no on a farm whose flag is not yet known.
    func testOnlyThePlatformFarmIsOffered() {
        XCTAssertTrue(Farm(slug: "p", name: nil, role: "MECHANISATOR", isPlatform: true).offersStreetSlope)
        XCTAssertTrue(Farm(slug: "p", name: nil, role: "OWNER", isPlatform: true).offersStreetSlope)
        XCTAssertFalse(Farm(slug: "a", name: nil, role: "OWNER", isPlatform: false).offersStreetSlope)
        XCTAssertFalse(Farm(slug: "a", name: nil, role: "OWNER").offersStreetSlope)
    }

    private let slopeJSON = #"""
    {"osmId":"W101935356","name":"Baldwin Street","place":"Baldwin Street, Dunedin","lines":[[[170.53,-45.85],[170.532,-45.849]]],
     "stretchM":100,"surfaceModel":true,"attribution":{"street":"x","elevation":"y"},"available":true,
     "lengthM":189,"startElevationM":52,"endElevationM":106,"climbM":54,"descentM":0,
     "overall":{"percent":28.8,"degrees":16.1,"uphillFromStart":true},
     "steepest":{"percent":32.8,"degrees":18.2,"fromM":80,"toM":180,"uphillFromStart":true,"line":[[170.531,-45.85],[170.532,-45.849]]},
     "profile":[{"distanceM":0,"elevationM":52}]}
    """#

    private let noElevationJSON = #"""
    {"osmId":"W7","name":"Sea Road","place":"Somewhere","lines":[[[0,0],[0.001,0]]],"stretchM":100,"surfaceModel":true,
     "attribution":{"street":"x","elevation":"y"},"available":false,"reason":"no-elevation"}
    """#

    func testThePaths() {
        XCTAssertTrue(StreetSlopeAPI.searchPath("ул. Шипка, София").contains("/terrain/streets?q="))
        XCTAssertFalse(StreetSlopeAPI.searchPath("ул. Шипка, София").contains(" "))
        XCTAssertTrue(StreetSlopeAPI.slopePath("W1").hasSuffix("/terrain/streets/W1/slope?lang=bg"))
    }

    func testDecodeBothAnswers() async throws {
        let s = try await StreetSlopeAPI.decode(Data(slopeJSON.utf8), as: StreetSlope.self)
        XCTAssertTrue(s.available)
        XCTAssertEqual(s.overall?.percent, 28.8)
        XCTAssertEqual(s.steepest?.line.count, 2)
        XCTAssertEqual(s.osmURL?.absoluteString, "https://www.openstreetmap.org/way/101935356")

        let none = try await StreetSlopeAPI.decode(Data(noElevationJSON.utf8), as: StreetSlope.self)
        XCTAssertFalse(none.available)
        XCTAssertNil(none.overall)
        XCTAssertEqual(none.lines.count, 1)
    }

    func testTheWords() {
        XCTAssertEqual(StreetSlopeWords.grade(percent: 28.8, degrees: 16.1), "28,8 % (16,1°)")
        XCTAssertEqual(StreetSlopeWords.steepestLabel(100), "Най-стръмните 100 м (в оранжево на картата)")
        XCTAssertEqual(StreetSlopeWords.fromTo(52, 106), "от 52 м до 106 м надморска височина")
        XCTAssertEqual(StreetSlopeWords.lengthParts(length: 189, climb: 54, descent: 0),
                       ["Дължина 189 м", "изкачване 54 м", "спускане 0 м"])
    }

    func testSearchNeedsThreeCharacters() {
        XCTAssertFalse(StreetSlopeStore.canSearch("  ab "))
        XCTAssertTrue(StreetSlopeStore.canSearch("abc"))
    }

    func testABusySearchSaysWaitAndAStreetIsChosen() async {
        let busy = StreetSlopeStore(
            searchStreets: { _ in throw APIClient.APIError.http(status: 429, code: StreetSlopeAPI.busyCode, message: nil) },
            readSlope: { _ in throw APIClient.APIError.http(status: 404, code: "STREET_NOT_FOUND", message: nil) }
        )
        await busy.find("Baldwin Street")
        XCTAssertEqual(busy.search, .failed(StreetSlopeWords.busy))

        let json = slopeJSON
        let ok = StreetSlopeStore(
            searchStreets: { _ in StreetSearch(streets: [.init(osmId: "W101935356", name: "Baldwin Street", place: "Dunedin")], attribution: "x") },
            readSlope: { _ in try JSONDecoder().decode(StreetSlope.self, from: Data(json.utf8)) }
        )
        await ok.find("Baldwin Street")
        guard case .found(let streets) = ok.search else { return XCTFail("no streets") }
        await ok.choose(streets[0])
        guard case .read(let s) = ok.slope else { return XCTFail("no slope") }
        XCTAssertEqual(s.steepest?.percent, 32.8)
        ok.clearChoice()
        XCTAssertEqual(ok.slope, .none)
    }
}
