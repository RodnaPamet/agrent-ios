import MapKit

extension ParcelGeometry {
    /// THE ONE PLACE THE AXES CROSS, and the only place they should.
    ///
    /// GeoJSON orders a position `[longitude, latitude]`.
    /// `CLLocationCoordinate2D` takes `latitude` FIRST. Getting it backwards
    /// is silent in every way that matters: no crash, no warning, and a
    /// perfectly well-formed polygon — drawn in the Red Sea, because a farm at
    /// 43°N 24°E becomes a shape at 24°N 43°E.
    ///
    /// Every conversion in the app goes through here so there is exactly one
    /// line to get right, and a test asserts the RESULT lands inside Bulgaria
    /// rather than asserting that the code says what it says.
    static func coordinate(from point: [Double]) -> CLLocationCoordinate2D? {
        guard point.count >= 2 else { return nil }
        let coordinate = CLLocationCoordinate2D(latitude: point[1], longitude: point[0])
        // A RANGE CHECK, because one bad vertex used to cost the whole map.
        //
        // `boundingMapPolygon` takes the extent of every point, so a single
        // out-of-range value — a sentinel, a units mix-up, a NaN from a
        // failed conversion upstream — turns a five-hectare field into a
        // rectangle spanning a hemisphere, and `MKCoordinateRegion(fitting:)`
        // frames the farm to match. `CLLocationCoordinate2DIsValid` rejects
        // NaN as well as out-of-range, which is the case no bounds check
        // written by hand remembers.
        //
        // Dropped rather than clamped: a clamped vertex is a shape the
        // server never sent, drawn as if it had. A ring that loses points
        // falls below three and is dropped whole, one field lost instead of
        // every field misframed.
        guard CLLocationCoordinate2DIsValid(coordinate) else { return nil }
        return coordinate
    }

    /// Whether anything would actually be drawn for this geometry.
    ///
    /// `Parcel.isDrawable` asked only whether geometry was non-nil, so a
    /// parcel whose rings are all degenerate — two points, or points the
    /// check above now rejects — counted as drawable, drew nothing, got no
    /// «без очертание» marker, and was not counted by the note that exists
    /// to say how many parcels are missing from the map. The target button
    /// would fly to it as well.
    ///
    /// Counts points rather than building `MKPolygon`s: this is called once
    /// per parcel per render, and the polygons would be allocated and thrown
    /// away every time.
    var hasDrawableRing: Bool {
        coordinates.contains { polygon in
            guard let outer = polygon.first else { return false }
            return outer.filter { $0.count >= 2 }.count >= 3
        }
    }

    /// One `MKPolygon` per GeoJSON polygon, with ring 0 as the outline and
    /// every further ring as an interior hole.
    ///
    /// Flattening the rings into a single polygon instead would draw the holes
    /// as solid land. That is not a theoretical concern: the owner's parcel
    /// `00000-19` is one polygon with five rings, so four holes, across 32
    /// hectares.
    ///
    /// A ring with fewer than three points is dropped rather than passed to
    /// MapKit — degenerate geometry should cost one shape, not the map.
    var mapPolygons: [MKPolygon] {
        coordinates.compactMap { polygon -> MKPolygon? in
            guard let rings = Self.rings(of: polygon) else { return nil }
            return MKPolygon(
                coordinates: rings.outer,
                count: rings.outer.count,
                interiorPolygons: rings.holes
            )
        }
    }

    /// The same shapes as a search's results (#711): `FoundPolygon`s, a
    /// class of their own, so the map never takes one for the block's parcel.
    func foundPolygons(farms: Bool) -> [FoundPolygon] {
        coordinates.compactMap { polygon -> FoundPolygon? in
            guard let rings = Self.rings(of: polygon) else { return nil }
            let found = FoundPolygon(coordinates: rings.outer, count: rings.outer.count,
                                     interiorPolygons: rings.holes)
            found.isFarms = farms
            return found
        }
    }

    /// The outline of a ONE-part, hole-free shape, as corners — what the
    /// landscape editor can redraw (agrent-ios #778); nil for anything else,
    /// which the editor does not offer, as the web does not.
    var firstRing: [CLLocationCoordinate2D]? {
        guard coordinates.count == 1, let polygon = coordinates.first, polygon.count == 1,
              let ring = polygon.first else { return nil }
        let points = ring.compactMap(Self.coordinate(from:))
        return points.count >= 3 ? points : nil
    }

    /// One GeoJSON polygon's outline and holes, or nil when the outline has
    /// fewer than three usable points.
    private static func rings(of polygon: [[[Double]]]) -> (outer: [CLLocationCoordinate2D], holes: [MKPolygon]?)? {
        guard let outerRing = polygon.first else { return nil }
        let outer = outerRing.compactMap(coordinate(from:))
        guard outer.count >= 3 else { return nil }

        let holes = polygon.dropFirst().compactMap { ring -> MKPolygon? in
            let points = ring.compactMap(coordinate(from:))
            guard points.count >= 3 else { return nil }
            return MKPolygon(coordinates: points, count: points.count)
        }
        return (outer, holes.isEmpty ? nil : holes)
    }

    /// Whether a point falls on the parcel: inside an outline and outside
    /// its holes, by ray casting on the raw rings. For naming what the map
    /// is centred on (#642), so it needs no MapKit renderer.
    func contains(_ point: CLLocationCoordinate2D) -> Bool {
        func inside(_ ring: [CLLocationCoordinate2D]) -> Bool {
            guard ring.count >= 3 else { return false }
            var hit = false
            var j = ring.count - 1
            for i in ring.indices {
                let a = ring[i], b = ring[j]
                if (a.latitude > point.latitude) != (b.latitude > point.latitude),
                   point.longitude < (b.longitude - a.longitude) * (point.latitude - a.latitude)
                       / (b.latitude - a.latitude) + a.longitude {
                    hit.toggle()
                }
                j = i
            }
            return hit
        }
        return coordinates.contains { polygon in
            guard let outer = polygon.first, inside(outer.compactMap(Self.coordinate(from:))) else { return false }
            return !polygon.dropFirst().contains { inside($0.compactMap(Self.coordinate(from:))) }
        }
    }

    /// ONE rectangle for the whole parcel — the simplified map's shape.
    ///
    /// Built by unioning what `mapPolygons` produces rather than by walking
    /// the coordinates again. That is the point: the box then covers exactly
    /// what the precise map draws, including its rule that a ring of fewer
    /// than three points is dropped, and the two modes cannot come to
    /// different conclusions about where a field is. Walking the raw
    /// coordinates a second time would be one more place for the axes to
    /// cross, and this file exists to have exactly one.
    ///
    /// The corners are taken in PROJECTED space, not in degrees. MapKit draws
    /// a polygon's edges straight in the projection, so a box built from
    /// min/max latitude would have edges that bow on screen; built from the
    /// map rect it is a rectangle, which is what the owner asked to see.
    ///
    /// Holes do not survive, and that is the simplification, not a loss:
    /// `00000-19` is one polygon with four holes across 32 hectares and its
    /// box is a plain quadrilateral. What that costs is spelled out where it
    /// costs something — see `Coordinator.handleTap`.
    ///
    /// Nil when there is nothing to draw, so the caller can tell "no shape"
    /// from "a shape of zero size".
    var boundingMapPolygon: MKPolygon? {
        let polygons = mapPolygons
        guard var union = polygons.first?.boundingMapRect else { return nil }
        for polygon in polygons.dropFirst() {
            union = union.union(polygon.boundingMapRect)
        }

        let corners = [
            MKMapPoint(x: union.minX, y: union.minY),
            MKMapPoint(x: union.maxX, y: union.minY),
            MKMapPoint(x: union.maxX, y: union.maxY),
            MKMapPoint(x: union.minX, y: union.maxY),
        ].map(\.coordinate)

        return MKPolygon(coordinates: corners, count: corners.count)
    }
}

extension BoundingBox {
    /// The camera, built from named fields rather than array positions.
    ///
    /// Fed `[minLon, minLat, maxLon, maxLat]` positionally, an
    /// `MKCoordinateRegion` centres near 24°N 43°E and the parcels are simply
    /// off-screen — which reads as "this farm has no fields" rather than as a
    /// bug, and is therefore worse than drawing them in the wrong place.
    ///
    /// Padded so boundaries are not flush against the edge, and floored so a
    /// single small parcel does not zoom to street level.
    var region: MKCoordinateRegion {
        MKCoordinateRegion.framing(minLat: minLat, minLon: minLon, maxLat: maxLat, maxLon: maxLon) ?? .bulgaria
    }
}

extension MKCoordinateRegion {
    /// The camera over an extent, and the ONE place a camera is built from
    /// numbers the server sent.
    ///
    /// Padded, floored, and CAPPED at the poles and one turn of the globe:
    /// `MKMapView.setRegion` raises an exception for a span wider than the
    /// Earth, and 1.25 × a very wide extent is one.
    /// Nil for a corner that is not on the Earth (NaN included), where the
    /// callers fall back to `.bulgaria`.
    static func framing(minLat: Double, minLon: Double, maxLat: Double, maxLon: Double) -> MKCoordinateRegion? {
        guard CLLocationCoordinate2DIsValid(CLLocationCoordinate2D(latitude: minLat, longitude: minLon)),
              CLLocationCoordinate2DIsValid(CLLocationCoordinate2D(latitude: maxLat, longitude: maxLon))
        else { return nil }
        let centerLat = (minLat + maxLat) / 2
        let toTheNearerPole = max(180 - 2 * abs(centerLat), 0.005)
        return MKCoordinateRegion(
            center: CLLocationCoordinate2D(latitude: centerLat, longitude: (minLon + maxLon) / 2),
            span: MKCoordinateSpan(
                latitudeDelta: min(max((maxLat - minLat) * 1.25, 0.005), toTheNearerPole),
                longitudeDelta: min(max((maxLon - minLon) * 1.25, 0.005), 360)
            )
        )
    }

    /// Bulgaria, as the last resort — NOT the world.
    ///
    /// `MKCoordinateRegion(.world)` was the terminal fallback here. The web
    /// hit the same thing and fixed it: `MapCanvas.tsx` defines
    /// `BULGARIA_VIEW` at 42.73N 25.49E with a comment reading "approx.
    /// geographic centre, not the world". Same centre constant here so the
    /// two clients frame an empty location identically.
    ///
    /// The span is not the web's `zoom: 6.4`, because a zoom level is a
    /// function of viewport width and does not transfer — a phone at 6.4
    /// would show about 3° of longitude, which is half the country. This is
    /// the country's own extent plus a margin, which is what that zoom is
    /// FOR on a desktop viewport.
    ///
    /// It matters because `boundsJson` is derived from a spatial import, so
    /// a location with no shapefile and no parcel geometry has null bounds
    /// correctly rather than by omission — and one of this tenant's two
    /// locations is exactly that. There is nothing to derive a camera from,
    /// so the question is only which wrong-but-harmless view to show, and
    /// "somewhere in Bulgaria" beats "the planet".
    static let bulgaria = MKCoordinateRegion(
        center: CLLocationCoordinate2D(latitude: 42.73, longitude: 25.49),
        span: MKCoordinateSpan(latitudeDelta: 3.6, longitudeDelta: 7.5)
    )

    /// A camera that fits the parcels themselves.
    ///
    /// The satellite branch used to read `response.bounds ?? location.boundsJson`
    /// and fall back to `MKCoordinateRegion(.world)`. Both of those are
    /// optional on the wire and one of this tenant's two locations returns
    /// NEITHER — so the fallback is not hypothetical, it is one server field
    /// away, and what it does is open the map on the whole planet. A farmer
    /// would read that as "my fields are gone".
    ///
    /// Geometry is the better source anyway: it is the thing being drawn, so
    /// a camera derived from it cannot disagree with what is on screen, and
    /// it exists whenever there is anything to show. Server bounds stay
    /// first — they are what the web uses, so the two clients open on the
    /// same view — and this sits between them and `.bulgaria`.
    ///
    /// Note what this canNOT fix: the location with null bounds has null
    /// bounds *because* it has no geometry, so it falls past this too. The
    /// two fallbacks answer different failures — stale or missing bounds
    /// over real fields, and no spatial data at all.
    init?(fitting parcels: [Parcel]) {
        self.init(fittingOutlines: parcels.compactMap(\.geometry))
    }

    /// The same camera for outlines that are not the block's parcels: a
    /// search's results (#711), from another block or the national cadastre.
    init?(fittingOutlines geometries: [ParcelGeometry]) {
        var lats: [Double] = [], lons: [Double] = []
        for geometry in geometries {
            for polygon in geometry.coordinates {
                for ring in polygon {
                    // The drawing's own rule: a point it drops does not move
                    // the camera either.
                    for point in ring.compactMap(ParcelGeometry.coordinate(from:)) {
                        lats.append(point.latitude)
                        lons.append(point.longitude)
                    }
                }
            }
        }
        guard let minLat = lats.min(), let maxLat = lats.max(),
              let minLon = lons.min(), let maxLon = lons.max(),
              // The same framing as BoundingBox.region, so switching source
              // does not also switch how tight the camera is.
              let framed = Self.framing(minLat: minLat, minLon: minLon, maxLat: maxLat, maxLon: maxLon)
        else { return nil }
        self = framed
    }
}

extension ParcelGeometry {
    /// The outline's area on the Earth, for a parcel the server sends no area
    /// for — the cadastre's имоти (owner, 2026-12-08: «Имоти в полето» shows
    /// each one's size in дка).
    ///
    /// The spherical-excess sum Turf.js and PostGIS's geography use
    /// (Chamberlain & Duquette), on WGS84's equatorial radius: within a
    /// fraction of a percent of the server's `ST_Area(geography)` for a
    /// field-sized polygon. Each polygon is its outer ring less its holes.
    /// Nil when nothing usable is there, never zero for "unknown".
    var geodesicArea: Area? {
        var squareMetres = 0.0
        for polygon in coordinates {
            guard let outer = polygon.first, outer.count >= 4 else { continue }
            squareMetres += abs(Self.ringArea(outer))
            for hole in polygon.dropFirst() where hole.count >= 4 {
                squareMetres -= abs(Self.ringArea(hole))
            }
        }
        guard squareMetres > 0 else { return nil }
        return Area(hectares: squareMetres / 10_000)
    }

    private static let earthRadius = 6_378_137.0

    /// A closed ring's signed area in m², positions as [lon, lat].
    private static func ringArea(_ ring: [[Double]]) -> Double {
        let points = ring.filter { $0.count >= 2 }
        let n = points.count
        guard n >= 3 else { return 0 }
        func rad(_ degrees: Double) -> Double { degrees * .pi / 180 }
        var total = 0.0
        for i in 0..<n {
            let lower = points[i], middle = points[(i + 1) % n], upper = points[(i + 2) % n]
            total += (rad(upper[0]) - rad(lower[0])) * sin(rad(middle[1]))
        }
        return total * earthRadius * earthRadius / 2
    }
}
