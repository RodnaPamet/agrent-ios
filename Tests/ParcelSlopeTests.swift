import XCTest
@testable import Agrent

/// The slope on the parcel's map (owner, 2026-12-18): the route, the label
/// inside the field and when it is NOT drawn, and the words behind its «i».
final class ParcelSlopeTests: XCTestCase {

    private func slope(_ json: String) async throws -> ParcelSlope {
        try await ParcelSlopeAPI.decode(from: Data(json.utf8))
    }

    private let measured = #"""
    {"parcelId":"p1","status":"measured","unknownReason":null,"box":{"west":24.6,"south":43.4,"east":24.61,"north":43.41},
     "labelPoint":{"lon":24.605,"lat":43.404},"meanDeg":7.9,"medianDeg":7.5,"p90Deg":11.2,"meanPct":13.9,"medianPct":13.2,
     "bands":{"degrees":{"under3":0.05,"from3to6":0.2,"from6to12":0.7,"over12":0.05},"percent":{"upTo5":0.05,"from5to10":0.15,"over10":0.8}},
     "pixels":412,"pixelM":25.7,"lowConfidence":false,"attribution":"© DLR … COPERNICUS"}
    """#

    func testTheParcelIsAPathSegment() {
        let path = ParcelSlopeAPI.path("par 1")
        XCTAssertTrue(path.hasSuffix("/agro/parcels/par%201/slope"), path)
        XCTAssertFalse(path.contains("?"), path)
    }

    func testTheLabelIsTheMedianAtTheLabelPoint() async throws {
        let s = try await slope(measured)
        let label = try XCTUnwrap(SlopeWords.mapLabel(s))
        XCTAssertEqual(label.text, "13,2%")
        XCTAssertEqual(label.coordinate.latitude, 43.404, accuracy: 1e-9)
        XCTAssertEqual(label.coordinate.longitude, 24.605, accuracy: 1e-9)
    }

    /// Unknown is never drawn as flat, and a server without the point draws nothing.
    func testNoLabelWithoutAMeasuredSlopeOrAPoint() async throws {
        let pending = #"{"parcelId":"p1","status":"unknown","unknownReason":"elevation-pending","labelPoint":{"lon":24.6,"lat":43.4},"meanDeg":null,"medianDeg":null,"p90Deg":null,"meanPct":null,"medianPct":null,"bands":null,"pixels":null,"pixelM":null,"lowConfidence":false,"attribution":"x"}"#
        let pendingSlope = try await slope(pending)
        XCTAssertNil(SlopeWords.mapLabel(pendingSlope))
        let noPoint = measured.replacingOccurrences(of: #""labelPoint":{"lon":24.605,"lat":43.404},"#, with: "")
        let noPointSlope = try await slope(noPoint)
        XCTAssertNil(SlopeWords.mapLabel(noPointSlope))
        XCTAssertNil(SlopeWords.mapLabel(nil))
    }

    func testTheDetailsBehindTheInfoButton() async throws {
        let w = SlopeWords(try await slope(measured))
        XCTAssertEqual(w.summary, [
            "Медиана: 13,2% (7,5°) — колкото е по-голямата част от парцела.",
            "Среден: 13,9% (7,9°).",
            "Една десета от парцела е по-стръмна от 11,2°.",
        ])
        XCTAssertEqual(w.dzes, ["до 5%: 5%", "5–10%: 15%", "над 10%: 80%"])
        XCTAssertEqual(w.programme, ["под 3°: 5%", "3–6°: 20%", "6–12°: 70%", "над 12°: 5%"])
        XCTAssertTrue(w.notes.contains("Изчислено от 412 точки през около 26 м."))
        XCTAssertNil(w.caution)
        XCTAssertTrue(w.credit.hasPrefix("Наклон по Copernicus GLO-30"))
    }

    func testFewPointsSaySo() async throws {
        let few = measured.replacingOccurrences(of: #""lowConfidence":false"#, with: #""lowConfidence":true"#)
        let fewSlope = try await slope(few)
        let words = SlopeWords(fewSlope)
        XCTAssertEqual(words.caution, "Изчислено на малко точки — проверете на място.")
        // The notes are folded behind «ⓘ»; a warning among them would be too.
        XCTAssertFalse(words.notes.contains { $0.contains("малко точки") })
    }
}
