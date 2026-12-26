import SwiftUI
import XCTest
@testable import Agrent

/// ✨ and the controls around it (owner, 2026-12-20): on the block map it sat
/// on the column of map buttons in the bottom-right corner, so in full screen
/// it moves under the magnifier; and nothing new may claim that corner unseen.
///
/// The screenshot walk checks the RENDERED screens for any two overlapping
/// controls (`A11yShotsTests.assertNoOverlappingControls`). That walk needs a
/// simulator signed in on fixtures, so it does not run in CI; this file is
/// the half that does.
final class AssistantSpotTests: XCTestCase {

    // MARK: - Placement

    private let screen = CGSize(width: 393, height: 760)

    func testWithNoSpotItKeepsTheBottomRightCorner() {
        let c = AssistantSpot.centre(under: nil, in: screen, bottomChrome: 49)
        XCTAssertEqual(c.x, 393 - 16 - 26)
        XCTAssertEqual(c.y, 760 - 49 - 12 - 26)
    }

    func testUnderASpotItSitsBelowItRightAligned() {
        // The magnifier's 64-point footprint in the map's top-right corner.
        let spot = CGRect(x: 393 - 64, y: 120, width: 64, height: 64)
        let c = AssistantSpot.centre(under: spot, in: screen, bottomChrome: 49)
        let disc = CGRect(x: c.x - 26, y: c.y - 26, width: 52, height: 52)
        XCTAssertGreaterThanOrEqual(disc.minY, spot.maxY, "✨ overlaps the control it sits under")
        XCTAssertEqual(disc.maxX, spot.maxX - 10, accuracy: 0.001, "not right-aligned with the magnifier's disc")
        XCTAssertLessThanOrEqual(disc.maxX, screen.width - 8)
        // Positive control: the corner placement WOULD have been far below.
        XCTAssertGreaterThan(AssistantSpot.centre(under: nil, in: screen, bottomChrome: 49).y, c.y + 300)
    }

    /// Under the magnifier only while the map is the whole screen (owner,
    /// 2026-12-21, #868): rendered, so the preference itself is read.
    @MainActor
    func testTheSpotIsNamedOnlyWhileActive() {
        XCTAssertNotNil(spot(active: true), "positive control: an active spot reaches the launcher")
        XCTAssertNil(spot(active: false))
    }

    @MainActor
    private func spot(active: Bool) -> Anchor<CGRect>? {
        final class Seen { var spot: Anchor<CGRect>? }
        let seen = Seen()
        let view = Color.clear
            .frame(width: 64, height: 64)
            .placesAssistantBelow(active)
            .overlayPreferenceValue(AssistantSpotKey.self) { value in
                let _ = seen.spot = value
                Color.clear
            }
        _ = ImageRenderer(content: view).uiImage
        return seen.spot
    }

    func testTheBlockMapNamesItOnlyInFullScreen() throws {
        let map = try String(contentsOf: Self.root.appendingPathComponent("Agrent/Locations/ParcelMapView.swift"),
                             encoding: .utf8)
        XCTAssertTrue(map.contains(".placesAssistantBelow(mapFullScreen)"))
    }

    // MARK: - The bottom-right corner is ✨'s

    private static let root = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent()

    /// Screens that put their own controls in a bottom-right corner, and why
    /// ✨ is not on them. A new one is either a reason here or it calls
    /// `placesAssistantBelow()`.
    private static let cornerOwners: [String: String] = [
        "Agrent/Journal/Treatment/TreatmentParcelMap.swift":
            "a map at the TOP of «Нов запис» and the task forms, with the parcels list under it: the screen's bottom-right corner is the list's",
        "Agrent/Mechanisator/MechanisatorHomeView.swift":
            "the mechanisator's farm map heads the screen, with the counts and tasks under it",
    ]

    func testEveryScreenWithCornerControlsMakesRoomForTheAssistant() throws {
        let app = Self.root.appendingPathComponent("Agrent")
        let walker = try XCTUnwrap(FileManager.default.enumerator(at: app, includingPropertiesForKeys: nil))
        var claimants: [String] = []
        var unresolved: [String] = []
        for case let url as URL in walker where url.pathExtension == "swift" {
            let text = try String(contentsOf: url, encoding: .utf8)
            guard text.contains(".overlay(alignment: .bottomTrailing)") else { continue }
            let file = url.path.replacingOccurrences(of: Self.root.path + "/", with: "")
            claimants.append(file)
            if !text.contains(".placesAssistantBelow("), Self.cornerOwners[file] == nil {
                unresolved.append(file)
            }
        }
        XCTAssertTrue(claimants.contains("Agrent/Locations/ParcelMapView.swift"),
                      "positive control: the block map's corner column was found")
        XCTAssertEqual(unresolved, [], """
            controls in a bottom-right corner, where ✨ floats — call placesAssistantBelow() on a \
            control at the top, or give the reason ✨ cannot reach them in cornerOwners
            """)
        for owner in Self.cornerOwners.keys {
            XCTAssertTrue(claimants.contains(owner), "\(owner) no longer claims the corner — drop its entry")
        }
    }

    /// The block map's column, top to bottom (owner, 2026-12-26).
    func testTheMapsButtonsStandInTheOwnersOrder() throws {
        let map = try String(contentsOf: URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("Agrent/Locations/ParcelMapView.swift"), encoding: .utf8)
        let column = try XCTUnwrap(map.components(separatedBy: ".overlay(alignment: .bottomTrailing) {").dropFirst().first)
        let places = try ["targetButton(drawable)", "windToggle", "MapLocationButton {", "fullScreenToggle"].map {
            try XCTUnwrap(column.range(of: $0), $0).lowerBound
        }
        XCTAssertEqual(places, places.sorted())
    }
}
