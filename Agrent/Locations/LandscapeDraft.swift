import CoreLocation

/// An outline being drawn on the parcel map, corner by corner (agrent-ios
/// #778; owner 2026-12-19: «draw its outline»). Values only, so the editor's
/// rules are tested without a map.
struct LandscapeDraft: Equatable {
    private(set) var corners: [CLLocationCoordinate2D] = []

    /// Fewer than three corners is not an area.
    static let minimumCorners = 3

    var canSave: Bool { corners.count >= Self.minimumCorners }
    var canUndo: Bool { !corners.isEmpty }

    mutating func add(_ point: CLLocationCoordinate2D) { corners.append(point) }
    mutating func undo() { if !corners.isEmpty { corners.removeLast() } }
    mutating func clear() { corners.removeAll() }

    /// A redraw starts from the feature's own outline (its first ring, open).
    init(seed: [CLLocationCoordinate2D] = []) {
        var open = seed
        if let first = open.first, let last = open.last, open.count > 1,
           first.latitude == last.latitude, first.longitude == last.longitude {
            open.removeLast()
        }
        corners = open
    }

    /// `[[lon, lat], …]`, open; the API closes it.
    var ring: [LandscapeFeaturesAPI.LonLat] { corners.map { [$0.longitude, $0.latitude] } }

    static func == (a: LandscapeDraft, b: LandscapeDraft) -> Bool {
        a.corners.count == b.corners.count
            && zip(a.corners, b.corners).allSatisfy { $0.latitude == $1.latitude && $0.longitude == $1.longitude }
    }
}
