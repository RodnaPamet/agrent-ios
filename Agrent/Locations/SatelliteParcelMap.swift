import MapKit
import SwiftUI

/// The satellite map, behind `MKMapView` rather than SwiftUI's `Map`.
///
/// ── Why this replaced a four-line SwiftUI `Map` ──
///
/// SwiftUI's MapKit has `MapPolygon`, `MapCircle` and friends, and no tile
/// overlay of any kind. There is no `MapTileOverlay`, and `MKTileOverlay`
/// cannot be reached through `MapContentBuilder`. Raster imagery from
/// somewhere other than Apple means an `MKMapView`, so the map moved down a
/// layer. It serves all three modes the button cycles — true outlines with
/// index tiles, simplified rectangles coloured sown or fallow, and the
/// Ministry's orthophoto with its physical blocks (`Base.orthophoto`, #458) —
/// from one view, because a second representable in an if/else would tear
/// this down on every switch. See `ParcelShape` and `Base`.
///
/// ── Overlay order is the whole design ──
///
/// Three layers, bottom to top: Apple's hybrid imagery, the index tiles, the
/// parcel outlines. The tiles go in at `.aboveRoads` and the outlines at
/// `.aboveLabels`, which is not decoration — an operator has to see WHICH
/// field a colour belongs to, and an index tile painted over its own boundary
/// makes a five-hectare block of dark red that could be either of two
/// parcels. Level, not insertion order, because MapKit is free to reorder
/// within a level.
struct SatelliteParcelMap: UIViewRepresentable {
    /// What a parcel is drawn AS.
    ///
    /// Two modes on one `MKMapView`, not two views: a second
    /// `UIViewRepresentable` in an `if`/`else` gives SwiftUI different
    /// structural identity, which tears the map view down, re-runs
    /// `makeUIView` and re-fires the index refresh on every toggle. A
    /// property costs one overlay remount instead.
    enum ParcelShape {
        /// The true GeoJSON outline, holes and all.
        case outlines
        /// One rectangle per parcel — `ParcelGeometry.boundingMapPolygon`.
        case boundingBoxes
    }

    /// What the map is drawn ON.
    enum Base: Equatable {
        /// Apple's hybrid imagery.
        case apple
        /// «Ортофотокарта»: the МЗХ orthophoto replaces Apple's imagery
        /// (`OrthophotoTileOverlay`), the parcels are named, and the
        /// physical blocks (ФБ) are drawn under them with their numbers.
        case orthophoto
    }

    let parcels: [Parcel]
    let region: MKCoordinateRegion

    var base: Base = .apple

    /// The physical blocks in view, on the orthophoto only.
    var blocks: [OrthoBlock] = []

    /// The visible area once a pan or a zoom settles: what the blocks are
    /// read for.
    var onRegionChange: ((MKCoordinateRegion) -> Void)?
    /// Every frame of a pan or zoom, not only its end: for a layer drawn
    /// over the map that must stay on the land it describes (the wind,
    /// owner 2026-11-07). Nil costs nothing.
    var onVisibleRegion: ((MapArea) -> Void)?
    /// A layer is drawn over the map (the wind): the map stays flat and
    /// north-up, and does not zoom out past `layerZoomOutLimit`, so the
    /// layer's flat projection matches the map (owner's screenshots,
    /// 2026-11-16: zoomed out, the streaks stopped matching the map).
    var overlayLocked = false

    /// The XYZ template, or nil for imagery alone.
    let tileTemplate: String?

    var shape: ParcelShape = .outlines

    /// Passed in rather than read from the environment, because this is a
    /// `UIViewRepresentable` and MapKit's renderers are not SwiftUI views —
    /// nothing inside the coordinator would ever be re-evaluated when the
    /// setting changes. See `Palette.Map.fillOpacity(_:)`: on the simplified
    /// map the fill IS the data, which is the case that setting exists for.
    var contrast: ColorSchemeContrast = .standard

    /// A camera move to make ONCE.
    ///
    /// A COUNTER, not a region comparison, and the difference is the feature.
    /// Pressing the target button again after panning away sends the same
    /// region and must still move; on a one-parcel farm every press sends the
    /// identical region and each one is a deliberate recentre. Comparing
    /// regions would make both of those do nothing.
    struct CameraCommand {
        let tick: Int
        let region: MKCoordinateRegion
    }

    var camera: CameraCommand?

    /// nil when the signed-in member may not create operations — see
    /// `CurrentUser.mayCreateOperations`, which fails open. Passing nil
    /// removes the gesture rather than swallowing the tap, so a map that
    /// cannot act does not absorb touches pretending it might.
    ///
    /// Receives EVERY parcel under the finger, smallest first — not a
    /// winner. Picking one was a judgement this type is not in a position
    /// to make: in simplified mode the shapes are bounding boxes, so two
    /// fields whose true outlines merely touch have rectangles that
    /// overlap, and resolving that by box area silently opened the
    /// operation sheet for a field the farmer was not pointing at. On a
    /// screen that writes real work records.
    var onTap: (([Parcel]) -> Void)?

    /// A tap on a physical block (ФБ) where no parcel of the farm is under
    /// the finger (owner, 2026-12-08, #747): any block, the farm's or a
    /// neighbour's. The farm's own field wins where both are hit.
    var onBlockTap: ((OrthoBlock) -> Void)?

    /// Holding a physical block down: select mode for a СЕУ pack (#796).
    var onBlockLongPress: ((OrthoBlock) -> Void)?
    /// The ФБ picked for that pack, drawn filled.
    var selectedBlocks: Set<String> = []
    /// In select mode a tap means the block under the finger even inside a
    /// parcel of the farm, which a tap otherwise opens.
    var blocksFirst = false

    /// A number on each parcel that has one, by parcel id: the
    /// mechanisator's own current tasks on it (#465). Empty everywhere else.
    var badges: [String: Int] = [:]

    /// The phone's dot (#492), once the location is allowed: MapKit's own,
    /// drawn from the position on the phone and sent nowhere. The caller
    /// reads `DeviceLocation.access`, so a change of mind redraws this.
    var showsDeviceLocation = false

    /// A search's results (#711): every mode, over the block's own parcels,
    /// each outlined in amber and labelled with its number. Empty when
    /// nothing is searched.
    var found: [FoundOutline] = []

    /// The farm's own markers (#805): a pin each, a tap opening it.
    var markers: [FarmMarkersAPI.Marker] = []
    var onMarkerTap: ((FarmMarkersAPI.Marker) -> Void)?
    /// Holding any spot (#805): the point, and the ФБ under it when one is
    /// drawn there. Set, it replaces `onBlockLongPress`, and the screen
    /// decides between a marker and the ФБ selection (`MarkerHold`).
    var onPointLongPress: ((CLLocationCoordinate2D, OrthoBlock?) -> Void)?

    /// The block's own parcel, as opposed to a physical block or a search
    /// result drawn over it. The one test for the three places that remount,
    /// restyle and render the parcels.
    static func isParcel(_ overlay: any MKOverlay) -> Bool {
        overlay is MKPolygon && !(overlay is OrthoBlockPolygon) && !(overlay is FoundPolygon)
    }

    /// Metres from the ground: all of Bulgaria and its neighbours in view,
    /// well short of the globe.
    static let layerZoomOutLimit: CLLocationDistance = 2_500_000

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> MKMapView {
        let view = MKMapView()
        view.delegate = context.coordinator
        view.mapType = .hybrid
        view.pointOfInterestFilter = .excludingAll
        view.showsCompass = false
        // The opening camera is `region`, and a command that arrived before
        // this view existed is DISCARDED rather than honoured.
        //
        // Honouring it was wrong in a way that stuck. The mode button lives
        // on the screen's own toolbar, outside the `switch store.state`, so
        // it is live while the parcels are still loading. Pressed then,
        // `mapRegion` finds no response, no drawable parcels, and falls back
        // to the location's bounds or — where the server sent none, which is
        // one field away on this tenant — to `.bulgaria`, 3.6° by 7.5°. That
        // command then beat the `region` computed from the loaded response,
        // AND was seeded as applied, so `region` was never honoured again
        // and the farm opened on a view of the whole country until something
        // else moved the camera.
        //
        // Seeding the tick without obeying the command keeps the other half
        // of the bargain: the stale command cannot replay as a second jump
        // either. `region` is computed fresh here from whatever state the
        // view is actually being built with, which is the better answer in
        // every case.
        view.setRegion(region, animated: false)
        view.showsUserLocation = showsDeviceLocation
        context.coordinator.seed(camera?.tick)
        context.coordinator.shape = shape
        context.coordinator.contrast = contrast
        context.coordinator.syncParcels(parcels, shape: shape, in: view)
        context.coordinator.syncBase(base, in: view)
        context.coordinator.syncBlocks(base == .orthophoto ? blocks : [], in: view)
        context.coordinator.syncSelection(selectedBlocks, in: view)
        context.coordinator.syncLabels(base == .orthophoto ? parcels : [], in: view)
        context.coordinator.syncBadges(badges, on: parcels, in: view)
        context.coordinator.syncFound(found, in: view)
        context.coordinator.syncMarkers(markers, in: view)

        let tap = UITapGestureRecognizer(
            target: context.coordinator,
            action: #selector(Coordinator.handleTap(_:)))
        // MKMapView zooms on double tap, and a single-tap recogniser fires
        // on the first of the two. Without this, double-tapping to zoom in
        // on a field opens the spray sheet on the way.
        for existing in view.gestureRecognizers ?? [] {
            if let other = existing as? UITapGestureRecognizer,
               other.numberOfTapsRequired == 2 {
                tap.require(toFail: other)
            }
        }
        view.addGestureRecognizer(tap)
        context.coordinator.tap = tap
        let hold = UILongPressGestureRecognizer(
            target: context.coordinator,
            action: #selector(Coordinator.handleLongPress(_:)))
        view.addGestureRecognizer(hold)
        context.coordinator.hold = hold
        return view
    }

    func updateUIView(_ view: MKMapView, context: Context) {
        // THE CAMERA IS NOT MOVED BY `region`, AND NEVER WILL BE.
        //
        // `updateUIView` runs on every state change, including each index
        // selection. Honouring `region` here would throw the farmer back to
        // the whole-farm view every time they switched index — so the one
        // gesture the screen exists for, zooming into a patch and comparing
        // NDVI against NDMI over it, would undo itself on each tap.
        //
        // `camera` is the deliberate exception, and is why it carries a tick:
        // it moves the map when, and only when, something asked it to.
        context.coordinator.onTap = onTap
        context.coordinator.onBlockTap = onBlockTap
        context.coordinator.onBlockLongPress = onBlockLongPress
        context.coordinator.onPointLongPress = onPointLongPress
        context.coordinator.onMarkerTap = onMarkerTap
        context.coordinator.blocksFirst = blocksFirst
        context.coordinator.hold?.isEnabled = onBlockLongPress != nil || onPointLongPress != nil
        context.coordinator.onRegionChange = onRegionChange
        context.coordinator.onVisibleRegion = onVisibleRegion
        context.coordinator.lockForOverlay(overlayLocked, in: view)
        // The gesture is removed rather than made a no-op, so the map does
        // not consume a touch it will do nothing with.
        context.coordinator.tap?.isEnabled = onTap != nil || onBlockTap != nil

        context.coordinator.shape = shape
        context.coordinator.contrast = contrast
        // Solid fills hide the data underneath them, so a parcel is filled
        // only when there is nothing to hide. The outline stays either way.
        context.coordinator.hasOverlay = tileTemplate != nil

        context.coordinator.syncParcels(parcels, shape: shape, in: view)
        context.coordinator.syncTiles(to: tileTemplate, in: view)
        context.coordinator.syncBase(base, in: view)
        context.coordinator.syncBlocks(base == .orthophoto ? blocks : [], in: view)
        context.coordinator.syncSelection(selectedBlocks, in: view)
        context.coordinator.syncLabels(base == .orthophoto ? parcels : [], in: view)
        context.coordinator.syncBadges(badges, on: parcels, in: view)
        // After the parcels: a remount puts them back on top, and a result
        // must stay above the parcel it outlines (`syncParcels` asks for it).
        context.coordinator.syncFound(found, in: view)
        context.coordinator.syncMarkers(markers, in: view)
        context.coordinator.apply(camera, in: view)
        if view.showsUserLocation != showsDeviceLocation { view.showsUserLocation = showsDeviceLocation }

        // Repaint what MapKit has already drawn. `renderer(for:)` returns nil
        // for anything not yet on screen, which is fine — those get their
        // style from `rendererFor` when they are first drawn. Both routes go
        // through the same `style` call so they cannot drift apart.
        for overlay in view.overlays where overlay is MKPolygon && !(overlay is OrthoBlockPolygon) {
            guard let renderer = view.renderer(for: overlay) as? MKPolygonRenderer else { continue }
            if let found = overlay as? FoundPolygon {
                context.coordinator.styleFound(renderer, for: found)
            } else if Self.isParcel(overlay), let polygon = overlay as? MKPolygon {
                context.coordinator.style(renderer, for: polygon)
            }
            renderer.setNeedsDisplay()
        }
    }

    /// MapKit holds the renderers; SwiftUI rebuilds the struct. Anything that
    /// must survive a rebuild — the template currently mounted, so identical
    /// updates do not tear down a loaded tile layer — lives here.
    @MainActor
    final class Coordinator: NSObject, MKMapViewDelegate {
        private var mountedTemplate: String?
        private var mountedParcels: [Parcel] = []
        private var mountedShape: ParcelShape?
        private var appliedTick = 0

        /// Which parcel each `MKPolygon` came from. One parcel can produce
        /// several — `00000-19` is one polygon with five rings — and MapKit
        /// hands the delegate the overlay, not the model, so the way back
        /// has to be kept here.
        private var owners: [ObjectIdentifier: Parcel] = [:]

        var hasOverlay = false
        var shape: ParcelShape = .outlines
        var contrast: ColorSchemeContrast = .standard
        var onTap: (([Parcel]) -> Void)?
        var onBlockTap: ((OrthoBlock) -> Void)?
        var onRegionChange: ((MKCoordinateRegion) -> Void)?
        var onVisibleRegion: ((MapArea) -> Void)?
        private var lockedForOverlay = false

        /// Flat and north-up while a layer is drawn over the map, and no
        /// further out than a little past Bulgaria: past that MapKit's
        /// satellite imagery turns into a globe a flat layer cannot follow.
        /// Released, the map gets its gestures and range back.
        func lockForOverlay(_ locked: Bool, in view: MKMapView) {
            guard locked != lockedForOverlay else { return }
            lockedForOverlay = locked
            view.isRotateEnabled = !locked
            view.isPitchEnabled = !locked
            view.cameraZoomRange = locked
                ? MKMapView.CameraZoomRange(maxCenterCoordinateDistance: SatelliteParcelMap.layerZoomOutLimit)
                : MKMapView.CameraZoomRange()
            if locked, view.camera.heading != 0 || view.camera.pitch != 0 {
                let camera = view.camera.copy() as? MKMapCamera ?? view.camera
                camera.heading = 0
                camera.pitch = 0
                view.setCamera(camera, animated: !UIAccessibility.isReduceMotionEnabled)
            }
        }
        weak var tap: UITapGestureRecognizer?
        weak var hold: UILongPressGestureRecognizer?
        var onBlockLongPress: ((OrthoBlock) -> Void)?
        var onPointLongPress: ((CLLocationCoordinate2D, OrthoBlock?) -> Void)?
        var onMarkerTap: ((FarmMarkersAPI.Marker) -> Void)?
        private var mountedMarkers: [FarmMarkersAPI.Marker]?
        var blocksFirst = false
        private var selected: Set<String> = []
        private var mountedBase: Base?
        private var mountedBlocks: [OrthoBlock] = []
        private var mountedLabels: [Parcel] = []
        private var mountedBadges: [String: Int] = [:]
        /// Nil until the first sync, and again after the parcels remount, so
        /// the results go back on top of them.
        private var mountedFound: [FoundOutline]?

        /// Whether the overlays on screen still describe the data.
        ///
        /// COMPARES THE PARCELS THEMSELVES, not their ids, and this went
        /// wrong twice in the same guard.
        ///
        /// First it compared ids alone, which are identical in both shapes —
        /// same fields, drawn differently — so switching mode returned early
        /// and left the old overlays mounted. A control that changes nothing
        /// is indistinguishable from a broken one.
        ///
        /// Then, with the shape folded in, ids were still all it knew about
        /// the parcels. `CachedResource.loadShowingCacheFirst` publishes
        /// TWICE by design — the cached copy, then the fresh one — and those
        /// two carry the same ids with different contents. A crop recorded
        /// on the web, or a corrected boundary, arrives in the second publish
        /// and was dropped: the simplified map would keep drawing a field
        /// fallow-dashed while the list directly beneath it, reading the same
        /// fresh response, named the crop.
        ///
        /// `Parcel`'s `==` is synthesised over every stored property,
        /// geometry included. Its `hash(into:)` is NOT — it is narrowed to
        /// `id` deliberately — so this must never become a hash comparison.
        static func needsRemount(
            _ parcels: [Parcel], _ shape: ParcelShape,
            mountedParcels: [Parcel], mountedShape: ParcelShape?
        ) -> Bool {
            shape != mountedShape || parcels != mountedParcels
        }

        /// Records a command as already honoured, without moving anything.
        func seed(_ tick: Int?) {
            appliedTick = tick ?? 0
        }

        /// The bookkeeping, split from the camera move so the rule can be
        /// tested — no test can drive an `MKMapView`'s camera, and both ways
        /// of getting this wrong are invisible in a code review.
        func consume(_ tick: Int) -> Bool {
            guard tick > appliedTick else { return false }
            appliedTick = tick
            return true
        }

        func apply(_ command: CameraCommand?, in view: MKMapView) {
            guard let command, consume(command.tick) else { return }
            // Instant under Reduce Motion. A camera flight across a farm is
            // precisely what someone turns that setting on to stop, and the
            // destination is the point rather than the journey.
            view.setRegion(command.region, animated: !UIAccessibility.isReduceMotionEnabled)
        }

        func syncParcels(_ parcels: [Parcel], shape: ParcelShape, in view: MKMapView) {
            guard Self.needsRemount(parcels, shape,
                                    mountedParcels: mountedParcels,
                                    mountedShape: mountedShape) else { return }
            mountedParcels = parcels
            mountedShape = shape

            // A parcel's polygons only: the blocks and a search's results are
            // their own classes and their own remounts (`syncBlocks`,
            // `syncFound`).
            for overlay in view.overlays where SatelliteParcelMap.isParcel(overlay) {
                view.removeOverlay(overlay)
            }
            owners.removeAll()
            for parcel in parcels {
                for polygon in Self.polygons(for: parcel, shape: shape) {
                    owners[ObjectIdentifier(polygon)] = parcel
                    view.addOverlay(polygon, level: .aboveLabels)
                }
            }
            // The parcels went on top of any result; the next `syncFound`
            // puts the results back over them.
            mountedFound = nil
        }

        /// One parcel's overlays. A box is ONE rectangle for the parcel, not
        /// one per polygon — the simplified map draws a field as a field.
        static func polygons(for parcel: Parcel, shape: ParcelShape) -> [MKPolygon] {
            switch shape {
            case .outlines:
                return parcel.geometry?.mapPolygons ?? []
            case .boundingBoxes:
                return [parcel.geometry?.boundingMapPolygon].compactMap { $0 }
            }
        }

        /// The one place a parcel's colours are decided.
        ///
        /// On OUTLINES the fill is uniform green over imagery, because the
        /// index tiles are the data there and a crop-coloured fill would
        /// argue with them. The outline is the one thing Increase Contrast
        /// can strengthen without covering them, so it is what answers the
        /// setting here (#303): this is the map Локации opens in, and it
        /// looked the same with the setting on and off.
        ///
        /// On BOXES there are no tiles, so sown against fallow is what the
        /// map has to say, in the schematic's own palette. The dash is the
        /// non-colour channel and is what keeps the distinction alive in a
        /// monochrome screenshot or for a red-green colour-blind operator —
        /// it is not decoration.
        func style(_ renderer: MKPolygonRenderer, for polygon: MKPolygon) {
            switch shape {
            case .outlines:
                // A thin line and next to no fill (#804): the photo is what
                // the operator reads, the outline only says where it ends.
                renderer.fillColor = hasOverlay
                    ? .clear
                    : UIColor.systemGreen.withAlphaComponent(contrast == .increased ? 0.2 : 0.06)
                renderer.strokeColor = .systemGreen
                renderer.lineWidth = Palette.Map.outlineWidth(contrast)
                renderer.lineDashPattern = nil

            case .boundingBoxes:
                // Defaults to sown when the owner is unknown, which cannot
                // happen through `syncParcels` but would otherwise paint an
                // orphan overlay as fallow and assert something false.
                let sown = owners[ObjectIdentifier(polygon)]?.isSown ?? true
                let fill = sown ? Palette.Map.sownFill : Palette.Map.fallowFill
                let stroke = sown ? Palette.Map.sownStroke : Palette.Map.fallowStroke
                renderer.fillColor = UIColor(fill)
                    .withAlphaComponent(Palette.Map.fillOpacity(contrast))
                renderer.strokeColor = UIColor(stroke)
                renderer.lineWidth = Palette.Map.strokeWidth(contrast)
                renderer.lineDashPattern = sown
                    ? nil
                    : Palette.Map.dash.map { NSNumber(value: Double($0)) }
            }
        }

        /// A search's result (#711): an amber outline a little heavier than
        /// the simplified map's, over every mode. Colour is not the only channel:
        /// the width sets it apart from the block's green outline, and a
        /// parcel from the national cadastre is DASHED where the farm's own
        /// is solid. A light fill helps find it on the photo, and is left off
        /// over the index tiles, which are the data there.
        func styleFound(_ renderer: MKPolygonRenderer, for polygon: FoundPolygon) {
            let amber = UIColor(Palette.Map.found)
            renderer.strokeColor = amber
            renderer.lineWidth = Palette.Map.strokeWidth(contrast) + 0.5
            renderer.fillColor = hasOverlay ? .clear : amber.withAlphaComponent(contrast == .increased ? 0.3 : 0.18)
            renderer.lineDashPattern = polygon.isFarms
                ? nil
                : Palette.Map.dash.map { NSNumber(value: Double($0)) }
        }

        /// Tap a field, open its operation sheet.
        ///
        /// Two things this does that a bounding-box test would not.
        ///
        /// HOLES COUNT. `MKPolygonRenderer` builds interior rings into the
        /// same `CGPath`, so an even-odd containment test treats them as
        /// outside — which is what they are. This is not hypothetical
        /// tidiness: the owner's `00000-19` is a single polygon with five
        /// rings, so four holes, across 32 hectares. Tapping one of them
        /// should select nothing, exactly as tapping the grass beside the
        /// field does.
        ///
        /// SMALLEST FIRST, AND ALL OF THEM. Where parcels overlap or nest,
        /// the small one is drawn on top and is the likeliest intent, so it
        /// leads — but the rest travel with it. On the simplified map an
        /// overlap is routine rather than exceptional, because the shapes
        /// are bounding boxes and two fields whose true outlines merely
        /// touch have rectangles that cross. Choosing between them by box
        /// area is a guess, and the thing being guessed at is which field a
        /// work record gets written against.
        @objc func handleTap(_ recogniser: UITapGestureRecognizer) {
            guard onTap != nil || onBlockTap != nil, let view = recogniser.view as? MKMapView else { return }
            let coordinate = view.convert(recogniser.location(in: view), toCoordinateFrom: view)
            let mapPoint = MKMapPoint(coordinate)

            if blocksFirst, let onBlockTap {
                if let block = block(at: mapPoint, in: view) { onBlockTap(block) }
                return
            }

            var hits: [(parcel: Parcel, area: Double)] = []
            for overlay in view.overlays {
                guard let polygon = overlay as? MKPolygon,
                      let parcel = owners[ObjectIdentifier(polygon)],
                      polygon.boundingMapRect.contains(mapPoint),
                      let renderer = view.renderer(for: polygon) as? MKPolygonRenderer
                else { continue }

                // The path is built lazily and is nil until something has
                // drawn — including for a polygon scrolled off screen.
                if renderer.path == nil { renderer.createPath() }
                guard let path = renderer.path,
                      path.contains(renderer.point(for: mapPoint), using: .evenOdd)
                else { continue }

                let rect = polygon.boundingMapRect
                let area = rect.size.width * rect.size.height
                // One parcel can contribute several polygons — `00000-19`
                // is one polygon with five rings — so a parcel already hit
                // keeps its smallest area instead of appearing twice.
                if let seen = hits.firstIndex(where: { $0.parcel.id == parcel.id }) {
                    hits[seen].area = min(hits[seen].area, area)
                } else {
                    hits.append((parcel, area))
                }
            }
            if let onTap, !hits.isEmpty {
                onTap(hits.sorted { $0.area < $1.area }.map(\.parcel))
                return
            }
            // No field of the farm under the finger: the physical block, if
            // any — the smallest, where a ФБ's rings overlap another's.
            guard let onBlockTap, let block = block(at: mapPoint, in: view) else { return }
            onBlockTap(block)
        }

        /// The physical block under a point — the smallest, where a ФБ's
        /// rings overlap another's.
        private func block(at mapPoint: MKMapPoint, in view: MKMapView) -> OrthoBlock? {
            var blocks: [(id: String, area: Double)] = []
            for overlay in view.overlays {
                guard let polygon = overlay as? OrthoBlockPolygon,
                      polygon.boundingMapRect.contains(mapPoint),
                      let renderer = view.renderer(for: polygon) as? MKPolygonRenderer
                else { continue }
                if renderer.path == nil { renderer.createPath() }
                guard let path = renderer.path, path.contains(renderer.point(for: mapPoint), using: .evenOdd)
                else { continue }
                let rect = polygon.boundingMapRect
                blocks.append((polygon.blockID, rect.size.width * rect.size.height))
            }
            guard let id = blocks.min(by: { $0.area < $1.area })?.id else { return nil }
            return mountedBlocks.first { $0.id == id }
        }

        /// Holding a block: select mode starts with it (#796).
        @objc func handleLongPress(_ recogniser: UILongPressGestureRecognizer) {
            guard recogniser.state == .began, let view = recogniser.view as? MKMapView else { return }
            let coordinate = view.convert(recogniser.location(in: view), toCoordinateFrom: view)
            let block = block(at: MKMapPoint(coordinate), in: view)
            // Any spot, with the ФБ under it if there is one (#805).
            if let onPointLongPress {
                onPointLongPress(coordinate, block)
            } else if let onBlockLongPress, let block {
                onBlockLongPress(block)
            }
        }

        /// The farm's markers (#805), remounted only when they change.
        func syncMarkers(_ markers: [FarmMarkersAPI.Marker], in view: MKMapView) {
            guard markers != mountedMarkers else { return }
            mountedMarkers = markers
            view.removeAnnotations(view.annotations.filter { $0 is FarmMarkerAnnotation })
            view.addAnnotations(markers.map(FarmMarkerAnnotation.init))
        }

        func mapView(_ view: MKMapView, didSelect annotation: MKAnnotation) {
            guard let pin = annotation as? FarmMarkerAnnotation else { return }
            // Deselected at once, so the same pin can be tapped again.
            view.deselectAnnotation(annotation, animated: false)
            onMarkerTap?(pin.marker)
        }

        /// Restyle the blocks whose selection changed.
        func syncSelection(_ ids: Set<String>, in view: MKMapView) {
            guard ids != selected else { return }
            let changed = ids.symmetricDifference(selected)
            selected = ids
            for overlay in view.overlays {
                guard let polygon = overlay as? OrthoBlockPolygon, changed.contains(polygon.blockID),
                      let renderer = view.renderer(for: polygon) as? MKPolygonRenderer else { continue }
                styleBlock(renderer, selected: ids.contains(polygon.blockID))
                renderer.setNeedsDisplay()
            }
        }

        /// A block: a thin light line and no fill, so the photo and the parcel
        /// over it stay readable; a selected one filled and outlined in the
        /// action gold.
        private func styleBlock(_ renderer: MKPolygonRenderer, selected: Bool) {
            if selected {
                renderer.fillColor = UIColor(Palette.accent).withAlphaComponent(0.35)
                renderer.strokeColor = UIColor(Palette.accent)
                renderer.lineWidth = 2.5
            } else {
                renderer.fillColor = .clear
                renderer.strokeColor = UIColor(Palette.Map.blockStroke)
                renderer.lineWidth = 1
            }
        }

        /// Apple's imagery, or the orthophoto in its place. One map view for
        /// both, so a toggle remounts a layer rather than the view.
        func syncBase(_ base: Base, in view: MKMapView) {
            guard base != mountedBase else { return }
            mountedBase = base
            for overlay in view.overlays where overlay is OrthophotoTileOverlay {
                view.removeOverlay(overlay)
            }
            switch base {
            case .apple:
                view.mapType = .hybrid
            case .orthophoto:
                // Under the photo, which replaces it: the cheapest base
                // MapKit has, as nothing of it shows.
                view.mapType = .mutedStandard
                // ABOVE THE LABELS, at the bottom of that level: at
                // `.aboveRoads` Apple's road numbers drew over the photo.
                // The blocks and the parcels go above it in the same level
                // (`syncBlocks` inserts over it; parcels are added on top).
                view.insertOverlay(OrthophotoTileOverlay(), at: 0, level: .aboveLabels)
            }
        }

        /// The physical blocks (ФБ): thin outlines over the photo and under
        /// the parcels, each with its number.
        func syncBlocks(_ blocks: [OrthoBlock], in view: MKMapView) {
            guard blocks != mountedBlocks else { return }
            mountedBlocks = blocks
            view.removeOverlays(view.overlays.filter { $0 is OrthoBlockPolygon })
            view.removeAnnotations(view.annotations.filter { $0 is OrthoMapLabel && ($0 as? OrthoMapLabel)?.kind == .block })
            // Over the photo and under the parcels, in the photo's level.
            let photo = view.overlays(in: .aboveLabels).first { $0 is OrthophotoTileOverlay }
            for block in blocks {
                for polygon in block.mapPolygons {
                    if let photo {
                        view.insertOverlay(polygon, above: photo)
                    } else {
                        view.insertOverlay(polygon, at: 0, level: .aboveLabels)
                    }
                }
                if let point = block.labelPoint {
                    view.addAnnotation(OrthoMapLabel(kind: .block, text: block.id, coordinate: point))
                }
            }
        }

        /// The parcels' names, on the orthophoto only, as a ДФЗ map prints
        /// them. MapKit hides a label that would collide with another, the
        /// blocks' first (`OrthoMapLabelView`).
        func syncLabels(_ parcels: [Parcel], in view: MKMapView) {
            guard parcels != mountedLabels else { return }
            mountedLabels = parcels
            view.removeAnnotations(view.annotations.filter { ($0 as? OrthoMapLabel)?.kind == .parcel })
            for parcel in parcels {
                guard let point = parcel.geometry?.boundingMapPolygon?.coordinate else { continue }
                view.addAnnotation(OrthoMapLabel(kind: .parcel, text: parcel.mapTitle, coordinate: point))
            }
        }

        /// A search's results (#711): their outlines over the parcels, and
        /// their numbers, in every mode. A result's label outranks every
        /// other label, so where two would collide it is the one MapKit keeps.
        func syncFound(_ found: [FoundOutline], in view: MKMapView) {
            guard found != mountedFound else { return }
            mountedFound = found
            view.removeOverlays(view.overlays.filter { $0 is FoundPolygon })
            view.removeAnnotations(view.annotations.filter { ($0 as? OrthoMapLabel)?.kind == .found })
            for result in found {
                // Added last in the parcels' level, so drawn over them.
                for polygon in result.geometry.foundPolygons(farms: result.isFarms) {
                    view.addOverlay(polygon, level: .aboveLabels)
                }
                if let point = result.geometry.boundingMapPolygon?.coordinate {
                    view.addAnnotation(OrthoMapLabel(kind: .found, text: result.label, coordinate: point,
                                                     spoken: result.spoken))
                }
            }
        }

        /// A task count on each parcel that has one, where its name would be.
        func syncBadges(_ badges: [String: Int], on parcels: [Parcel], in view: MKMapView) {
            guard badges != mountedBadges else { return }
            mountedBadges = badges
            view.removeAnnotations(view.annotations.filter { $0 is ParcelTaskBadge })
            for parcel in parcels {
                guard let count = badges[parcel.id], count > 0,
                      let point = parcel.geometry?.boundingMapPolygon?.coordinate else { continue }
                view.addAnnotation(ParcelTaskBadge(parcelName: parcel.title, count: count, coordinate: point))
            }
        }

        func mapViewDidChangeVisibleRegion(_ view: MKMapView) {
            onVisibleRegion?(MapArea(region: view.region, mapRect: view.visibleMapRect))
        }

        func mapView(_ view: MKMapView, regionDidChangeAnimated animated: Bool) {
            onVisibleRegion?(MapArea(region: view.region, mapRect: view.visibleMapRect))
            onRegionChange?(view.region)
        }

        func mapView(_ view: MKMapView, viewFor annotation: MKAnnotation) -> MKAnnotationView? {
            if let pin = annotation as? FarmMarkerAnnotation {
                let shown = view.dequeueReusableAnnotationView(withIdentifier: FarmMarkerAnnotationView.reuse) as? FarmMarkerAnnotationView
                    ?? FarmMarkerAnnotationView(annotation: pin, reuseIdentifier: FarmMarkerAnnotationView.reuse)
                shown.annotation = pin
                shown.show(pin)
                return shown
            }
            if let badge = annotation as? ParcelTaskBadge {
                let shown = view.dequeueReusableAnnotationView(withIdentifier: ParcelTaskBadgeView.reuse) as? ParcelTaskBadgeView
                    ?? ParcelTaskBadgeView(annotation: badge, reuseIdentifier: ParcelTaskBadgeView.reuse)
                shown.annotation = badge
                shown.show(badge)
                return shown
            }
            guard let label = annotation as? OrthoMapLabel else { return nil }
            let reuse = switch label.kind {
            case .parcel: "orthoParcel"
            case .block: "orthoBlock"
            case .found: "orthoFound"
            }
            let shown = view.dequeueReusableAnnotationView(withIdentifier: reuse) as? OrthoMapLabelView
                ?? OrthoMapLabelView(annotation: label, reuseIdentifier: reuse)
            shown.annotation = label
            shown.activate = label.kind == .block && onBlockTap != nil
                ? { [weak self] in
                    guard let self, let block = self.mountedBlocks.first(where: { $0.id == label.text }) else { return }
                    self.onBlockTap?(block)
                }
                : nil
            shown.show(label)
            return shown
        }

        func syncTiles(to template: String?, in view: MKMapView) {
            guard template != mountedTemplate else { return }
            mountedTemplate = template

            // The index tiles only: the orthophoto is `syncBase`'s.
            for overlay in view.overlays where overlay is MKTileOverlay && !(overlay is OrthophotoTileOverlay) {
                view.removeOverlay(overlay)
            }
            guard let template else { return }

            // `NoURLCache.TileOverlay`, not a bare `MKTileOverlay`: the
            // tiles are clipped to the parcel outlines, and MapKit's own
            // loader would decide for itself where to cache them (#134).
            let overlay = NoURLCache.TileOverlay(urlTemplate: template)
            // FALSE, and this is the one that would be silently wrong.
            //
            // `true` tells MapKit these tiles ARE the map and it may stop
            // drawing its own. Earth Engine clips each tile to the parcel
            // geometry, so everything outside a field is transparent — and
            // with `true` that transparency becomes a black void where the
            // farm's surroundings should be. The imagery has to stay under
            // it for the overlay to read as data about a place.
            overlay.canReplaceMapContent = false
            view.addOverlay(overlay, level: .aboveRoads)
        }

        func mapView(_ view: MKMapView, rendererFor overlay: MKOverlay) -> MKOverlayRenderer {
            // The photo opaque: it is the map, not data laid over one.
            if let photo = overlay as? OrthophotoTileOverlay {
                return MKTileOverlayRenderer(tileOverlay: photo)
            }
            // A block: a thin light line and no fill, so the photo and the
            // parcel over it both stay readable.
            if let block = overlay as? OrthoBlockPolygon {
                let renderer = MKPolygonRenderer(polygon: block)
                styleBlock(renderer, selected: selected.contains(block.blockID))
                return renderer
            }
            if let tiles = overlay as? MKTileOverlay {
                let renderer = MKTileOverlayRenderer(tileOverlay: tiles)
                // 0.7, because that is what the web draws.
                //
                // This was 1.0, argued from "the same colour must mean the
                // same number on both clients" — which is the right
                // principle and I applied it backwards. MapCanvas.tsx sets
                // `raster-opacity: 0.7`, so the blended colour IS the one
                // the owner sees on a laptop; rendering opaque here would
                // make the phone the odd instrument out, for the exact
                // reason I gave for not doing it.
                //
                // Both clients therefore show a ramp slightly muted against
                // a full-opacity legend. That is a shared imprecision rather
                // than a divergence, and a farmer comparing two screens over
                // one field gets the same answer from both.
                renderer.alpha = 0.7
                return renderer
            }
            // A result before the parcels' branch, which would paint it green.
            if let found = overlay as? FoundPolygon {
                let renderer = MKPolygonRenderer(polygon: found)
                styleFound(renderer, for: found)
                return renderer
            }
            if SatelliteParcelMap.isParcel(overlay), let polygon = overlay as? MKPolygon {
                let renderer = MKPolygonRenderer(polygon: polygon)
                style(renderer, for: polygon)
                return renderer
            }
            return MKOverlayRenderer(overlay: overlay)
        }
    }
}

/// One parcel a search found (#711): one of the farm's, from any block, or
/// one from the national cadastre, as `SatelliteParcelMap` draws it.
///
/// ITS OWN OVERLAY CLASS (`FoundPolygon`), because three places in the map
/// take every polygon that is not a physical block for the block's parcel —
/// the remount, the restyle and the renderer. A result drawn as a plain
/// `MKPolygon` would be removed with the parcels, painted green, and from
/// another block it would look like this block's. See `isParcel`.
struct FoundOutline: Equatable, Sendable {
    let id: String
    /// On the map: the cadastral number where there is one.
    let label: String
    /// What VoiceOver says for the label.
    let spoken: String
    let geometry: ParcelGeometry
    /// The farm's own parcel, drawn solid; the cadastre's, dashed, so the two
    /// differ in a monochrome screenshot too.
    let isFarms: Bool
}

/// A search result's outline (#711): its own class, so the parcels' code
/// never takes one for the block's parcel — see `SatelliteParcelMap.isParcel`.
final class FoundPolygon: MKPolygon {
    /// The farm's own parcel (solid), or the national cadastre's (dashed).
    var isFarms = true
}
