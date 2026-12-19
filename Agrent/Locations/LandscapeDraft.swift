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
    ///
    /// A suggestion's outline is traced from the satellite image, a corner at
    /// every pixel edge — dozens, each a marker to draw and to undo one by
    /// one (owner, 2026-12-19: «a very big lag»). So it is thinned first to
    /// the corners that change its shape by more than `seedToleranceM`.
    init(seed: [CLLocationCoordinate2D] = []) {
        var open = seed
        if let first = open.first, let last = open.last, open.count > 1,
           first.latitude == last.latitude, first.longitude == last.longitude {
            open.removeLast()
        }
        corners = Self.thinned(open)
    }

    /// Below this, a corner does not change the outline anyone could see on
    /// a 10 m satellite pixel.
    static let seedToleranceM = 2.0
    /// And never more corners than a person would place by hand.
    static let seedMaxCorners = 40

    /// Douglas–Peucker over the ring, in metres on a local flat projection;
    /// the tolerance doubles until the ring fits `seedMaxCorners`.
    static func thinned(_ ring: [CLLocationCoordinate2D]) -> [CLLocationCoordinate2D] {
        guard ring.count > minimumCorners else { return ring }
        let lat0 = ring.map(\.latitude).reduce(0, +) / Double(ring.count) * .pi / 180
        let points = ring.map { (x: $0.longitude * 111_320 * cos(lat0), y: $0.latitude * 110_540) }
        var tolerance = seedToleranceM
        while true {
            // Closed for the split: the ring's first corner is also its last.
            var keep = [Bool](repeating: false, count: points.count)
            keep[0] = true
            let far = points.indices.max { distance(points[$0], points[0]) < distance(points[$1], points[0]) } ?? 0
            keep[far] = true
            simplify(points, from: 0, to: far, tolerance, &keep)
            simplify(points + [points[0]], from: far, to: points.count, tolerance, &keep)
            let kept = ring.indices.filter { keep[$0] }.map { ring[$0] }
            if kept.count <= seedMaxCorners || tolerance > 1_000 {
                return kept.count >= minimumCorners ? kept : ring
            }
            tolerance *= 2
        }
    }

    private typealias Point = (x: Double, y: Double)

    private static func distance(_ a: Point, _ b: Point) -> Double {
        ((a.x - b.x) * (a.x - b.x) + (a.y - b.y) * (a.y - b.y)).squareRoot()
    }

    private static func offLine(_ p: Point, _ a: Point, _ b: Point) -> Double {
        let length = distance(a, b)
        guard length > 0 else { return distance(p, a) }
        return abs((b.x - a.x) * (a.y - p.y) - (a.x - p.x) * (b.y - a.y)) / length
    }

    private static func simplify(_ points: [Point], from: Int, to: Int, _ tolerance: Double, _ keep: inout [Bool]) {
        guard to - from > 1 else { return }
        var worst = 0.0, at = from
        for i in (from + 1)..<to {
            let d = offLine(points[i], points[from], points[to])
            if d > worst { worst = d; at = i }
        }
        guard worst > tolerance else { return }
        if at < keep.count { keep[at] = true }
        simplify(points, from: from, to: at, tolerance, &keep)
        simplify(points, from: at, to: to, tolerance, &keep)
    }

    /// `[[lon, lat], …]`, open; the API closes it.
    var ring: [LandscapeFeaturesAPI.LonLat] { corners.map { [$0.longitude, $0.latitude] } }

    static func == (a: LandscapeDraft, b: LandscapeDraft) -> Bool {
        a.corners.count == b.corners.count
            && zip(a.corners, b.corners).allSatisfy { $0.latitude == $1.latitude && $0.longitude == $1.longitude }
    }
}
