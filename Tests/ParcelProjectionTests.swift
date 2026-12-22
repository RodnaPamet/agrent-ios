import XCTest
import CoreGraphics
@testable import Agrent

/// Vectors for an INVENTED farm: a box of round numbers and four points in it.
/// The expected pixels were computed outside Swift, from the formulas alone,
/// for 390×520 with padding 16:
///
///     k     = cos(mean latitude)                              = 0.74265
///     scale = min(358 / (0.1 × k), 488 / 0.085)               = 4820.6
///     x     = 16 + (lon − 25.0) × k × scale
///     y     = 16 + (488 − 0.085 × scale) / 2 + (42.085 − lat) × scale
///
/// The box keeps what the test needs from a farm: one axis fills the view, the
/// other leaves slack, and the points sit near the corners.
///
/// They exist because the schematic map has no imagery behind it. Every failure
/// this file guards against renders a picture that still looks like a farm:
/// transposed axes, an unflipped y, a missing longitude correction and a
/// top-left anchor all produce well-formed polygons in the wrong place. There is
/// nothing on screen to notice any of them against — which is precisely what
/// made schematic-by-default worth testing rather than trusting.
final class ParcelProjectionTests: XCTestCase {

    /// Wider than tall once corrected, so x has no slack and y has some.
    private let bounds = ParcelProjection.Bounds(
        minLon: 25.0, minLat: 42.0,
        maxLon: 25.1, maxLat: 42.085
    )
    private let size = CGSize(width: 390, height: 520)

    private func projection() -> ParcelProjection {
        ParcelProjection(bounds: bounds, size: size, padding: 16)
    }

    /// name -> (lon, lat, expected x, expected y)
    private let vectors: [(String, Double, Double, CGFloat, CGFloat)] = [
        ("00000-1", 25.01,  42.005, 51.8,  440.8),
        ("00000-2", 25.002, 42.008, 23.2,  426.3),
        ("00000.3", 25.09,  42.08,  338.2, 79.2),
        ("00000.4", 25.097, 42.033, 363.3, 305.8),
    ]

    func testProjectsTheFourPointsToTheirComputedPixels() {
        let p = projection()
        for (name, lon, lat, ex, ey) in vectors {
            let got = p.point(lon: lon, lat: lat)
            XCTAssertEqual(got.x, ex, accuracy: 0.15, "\(name) x")
            XCTAssertEqual(got.y, ey, accuracy: 0.15, "\(name) y")
        }
    }

    /// North must map UP. A missing y-flip still fills the view — the map looks
    /// fine and the farm is mirrored. Nothing on a schematic render catches it.
    func testNorthIsUp() {
        let p = projection()
        let north = p.point(lon: 25.09,  lat: 42.08)  // 00000.3
        let mid   = p.point(lon: 25.097, lat: 42.033) // 00000.4
        let south = p.point(lon: 25.01,  lat: 42.005) // 00000-1
        XCTAssertLessThan(north.y, mid.y, "the northernmost parcel must have the smallest y")
        XCTAssertLessThan(mid.y, south.y, "y must increase going south")
    }

    /// East must map RIGHT — a transpose is a different failure from an unflipped
    /// y, so it needs its own assertion.
    func testEastIsRight() {
        let p = projection()
        let east = p.point(lon: 25.097, lat: 42.033) // 00000.4
        let west = p.point(lon: 25.002, lat: 42.008) // 00000-2
        XCTAssertGreaterThan(east.x, west.x, "the easternmost parcel must have the largest x")
    }

    /// The content is CENTRED on the slack axis, not pinned to the padding.
    ///
    /// Its own test because top-left anchoring reproduces every x above exactly
    /// — x has zero slack on these bounds — while putting y 39.1px out. A suite
    /// that only checked the vectors' x would pass on the wrong implementation.
    func testContentIsCentredOnTheSlackAxis() {
        let p = projection()
        XCTAssertEqual(p.contentOrigin.x, 16.0, accuracy: 0.15, "x has no slack here")
        XCTAssertEqual(p.contentOrigin.y, 55.1, accuracy: 0.15, "y slack is split, not dropped at the top")
        XCTAssertNotEqual(p.contentOrigin.y, p.padding, "padding-anchored y is the bug this guards")

        let slackY = (size.height - 2 * p.padding) - p.contentSize.height
        XCTAssertEqual(p.contentOrigin.y - p.padding, slackY / 2, accuracy: 0.15)
    }

    /// The longitude correction, and what dropping it costs.
    func testLongitudeIsScaledByCosineOfMeanLatitude() {
        let p = projection()
        XCTAssertEqual(p.longitudeCorrection, 0.74265, accuracy: 0.00001)

        // Uncorrected, the uniform scale would be 3580.0 rather than 4820.6, and
        // the farm would render at 74% of its true height.
        let uncorrected = (size.width - 32) / CGFloat(bounds.maxLon - bounds.minLon)
        XCTAssertEqual(p.scale, 4820.6, accuracy: 1.0)
        XCTAssertEqual(uncorrected, 3580.0, accuracy: 1.0)
        XCTAssertEqual(p.contentSize.height / (CGFloat(bounds.maxLat - bounds.minLat) * uncorrected),
                       1 / 0.74265, accuracy: 0.01,
                       "dropping the correction flattens the map by cos(meanLat)")
    }

    /// The scale is one number for both axes. Per-axis scales would fill the box
    /// exactly and distort every parcel doing it.
    func testScaleIsUniformSoShapesSurvive() {
        let p = projection()
        let degLon = 0.001, degLat = 0.001
        let a = p.point(lon: bounds.minLon,          lat: bounds.maxLat)
        let b = p.point(lon: bounds.minLon + degLon, lat: bounds.maxLat)
        let c = p.point(lon: bounds.minLon,          lat: bounds.maxLat - degLat)
        let xPerCorrectedDegree = (b.x - a.x) / CGFloat(degLon * p.longitudeCorrection)
        let yPerDegree = (c.y - a.y) / CGFloat(degLat)
        XCTAssertEqual(xPerCorrectedDegree, yPerDegree, accuracy: 0.5)
    }

    /// A malformed `bounds` must refuse rather than draw something confident.
    func testWireBoundsRejectMalformedInput() {
        XCTAssertNil(ParcelProjection.Bounds(wire: [24.2, 43.1, 24.3]))
        XCTAssertNil(ParcelProjection.Bounds(wire: [24.3, 43.1, 24.2, 43.2]), "maxLon < minLon")
        XCTAssertNil(ParcelProjection.Bounds(wire: [24.2, 43.2, 24.3, 43.1]), "maxLat < minLat")
        XCTAssertNil(ParcelProjection.Bounds(wire: [.nan, 43.1, 24.3, 43.2]))
        XCTAssertNotNil(ParcelProjection.Bounds(wire: [24.2, 43.1, 24.3, 43.2]))
    }

    /// One parcel, or several at one point, has zero span. It must centre rather
    /// than divide by zero — a crash in a field is worse than a dot.
    func testDegenerateBoundsDoNotDivideByZero() {
        let point = ParcelProjection.Bounds(minLon: 24.2, minLat: 43.1, maxLon: 24.2, maxLat: 43.1)
        let p = ParcelProjection(bounds: point, size: size, padding: 16)
        let got = p.point(lon: 24.2, lat: 43.1)
        XCTAssertTrue(got.x.isFinite && got.y.isFinite)
        XCTAssertEqual(got.x, size.width / 2, accuracy: 0.15)
        XCTAssertEqual(got.y, size.height / 2, accuracy: 0.15)
    }
}
