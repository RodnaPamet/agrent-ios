import MapKit
import SwiftUI

/// Marking a landscape feature on the parcel (agrent-ios #778; owner
/// 2026-12-19: «These also need to be somehow able to be marked on the parcel
/// itself by the user»): the parcel over the imagery, full screen; each tap on
/// the map is a corner. «Назад» takes the last one back, «Изчисти» starts
/// again; then the kind, and «Запази».
///
/// Tapping the map is not something VoiceOver or Switch Control can aim, so
/// «Добави точка в центъра» adds the point under the crosshair: move the map,
/// then add — every corner reachable without a tap on the imagery.
///
/// A redraw (`existing`) opens with the feature's outline and keeps its kind.
struct LandscapeDrawSheet: View {
    let parcel: Parcel
    let others: [LandscapeFeature]
    /// The feature being redrawn, or nil for a new one.
    var existing: LandscapeFeature? = nil
    let save: (_ kind: LandscapeFeature.Kind, _ ring: [LandscapeFeaturesAPI.LonLat]) async throws -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var draft = LandscapeDraft()
    @State private var kind: LandscapeFeature.Kind = .treeGroup
    @State private var center: CLLocationCoordinate2D?
    @State private var saving = false
    @State private var failure: String?
    /// The controls' height, to lift the floating ✕ onto the map above them —
    /// it sat on «Запази» (owner's screenshot, 2026-12-19).
    @State private var controlsHeight: CGFloat = 0

    /// Built once: the map's content is rebuilt on every tap, and these do
    /// not change while the sheet is open.
    private let parcelPolygons: [MKPolygon]
    private let otherPolygons: [MKPolygon]

    init(parcel: Parcel, others: [LandscapeFeature], existing: LandscapeFeature? = nil,
         save: @escaping (_ kind: LandscapeFeature.Kind, _ ring: [LandscapeFeaturesAPI.LonLat]) async throws -> Void) {
        self.parcel = parcel
        self.others = others
        self.existing = existing
        self.save = save
        parcelPolygons = parcel.geometry?.mapPolygons ?? []
        otherPolygons = others.filter { $0.id != existing?.id }.flatMap { $0.geometry?.mapPolygons ?? [] }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                MapReader { proxy in
                    Map(initialPosition: .region(MKCoordinateRegion(fitting: [parcel]) ?? .bulgaria)) {
                        ForEach(Array(parcelPolygons.enumerated()), id: \.offset) { _, polygon in
                            MapPolygon(polygon)
                                .foregroundStyle(Palette.Map.TaskParcels.marked.opacity(0.12))
                                .stroke(Palette.Map.TaskParcels.marked, lineWidth: 2)
                        }
                        ForEach(Array(otherPolygons.enumerated()), id: \.offset) { _, polygon in
                            MapPolygon(polygon)
                                .foregroundStyle(Palette.Map.Landscape.fill.opacity(0.2))
                                .stroke(Palette.Map.Landscape.line.opacity(0.6), lineWidth: 1)
                        }
                        if draft.corners.count >= LandscapeDraft.minimumCorners {
                            MapPolygon(coordinates: draft.corners)
                                .foregroundStyle(Palette.Map.Landscape.fill.opacity(0.45))
                                .stroke(Palette.Map.Landscape.line, lineWidth: 2.5)
                        } else if draft.corners.count == 2 {
                            MapPolyline(coordinates: draft.corners).stroke(Palette.Map.Landscape.line, lineWidth: 2.5)
                        }
                        ForEach(Array(draft.corners.enumerated()), id: \.offset) { index, corner in
                            Annotation(LandscapeWords.corner(index + 1), coordinate: corner, anchor: .center) {
                                Circle()
                                    .fill(Palette.Map.Landscape.line)
                                    .stroke(.white, lineWidth: 2)
                                    .frame(width: 14, height: 14)
                            }
                            .annotationTitles(.hidden)
                        }
                    }
                    .mapStyle(.hybrid(elevation: .flat, pointsOfInterest: .excludingAll))
                    .onTapGesture { point in
                        if let coordinate = proxy.convert(point, from: .local) { draft.add(coordinate) }
                    }
                    // When the map comes to rest, not on every frame of a pan:
                    // each change of `center` rebuilt the whole map — the
                    // owner's «very big lag» (2026-12-19). «Точка в центъра»
                    // only needs where the map stopped.
                    .onMapCameraChange(frequency: .onEnd) { context in center = context.region.center }
                    .overlay {
                        // The crosshair «Добави точка в центъра» adds at.
                        Image(systemName: "plus")
                            .font(.title3.weight(.bold))
                            .foregroundStyle(.white)
                            .shadow(radius: 2)
                            .accessibilityHidden(true)
                            .allowsHitTesting(false)
                    }
                }
                controls
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { controlsHeight = $0 }
            }
            .inlineTitle(existing == nil ? LandscapeWords.addTitle : LandscapeWords.redrawTitle)
            .floatingClose(lift: controlsHeight + FloatingCorner.mapAttributionLift) { dismiss() }
        }
        .closesForRoutes()
        .onAppear {
            // Until the map first comes to rest, the centre it opened on.
            center = MKCoordinateRegion(fitting: [parcel])?.center
            if let existing {
                kind = existing.kind
                draft = LandscapeDraft(seed: existing.geometry?.firstRing ?? [])
            }
        }
    }

    private var controls: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(LandscapeWords.drawHint)
                .font(.footnote)
                .foregroundStyle(Palette.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
            AdaptiveRow(spacing: 10) {
                Button(LandscapeWords.addCenter, systemImage: "plus.viewfinder") {
                    if let center { draft.add(center) }
                }
                .buttonStyle(.bordered)
                .disabled(center == nil)
                Button(LandscapeWords.undo, systemImage: "arrow.uturn.backward") { draft.undo() }
                    .buttonStyle(.bordered)
                    .disabled(!draft.canUndo)
                Button(LandscapeWords.clear) { draft.clear() }
                    .buttonStyle(.bordered)
                    .disabled(!draft.canUndo)
            }
            .font(.subheadline)
            if existing == nil {
                Picker(LandscapeWords.kindLabel, selection: $kind) {
                    ForEach(LandscapeFeature.farmerKinds, id: \.self) { Text(LandscapeWords.kind($0)).tag($0) }
                }
                .pickerStyle(.menu)
            }
            if let failure {
                Text(failure)
                    .font(.footnote)
                    .foregroundStyle(Palette.error)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Button {
                Task { await commit() }
            } label: {
                Text(LandscapeWords.save).frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .disabled(!draft.canSave || saving)
        }
        .padding(16)
        .background(Palette.Surface.page)
    }

    private func commit() async {
        saving = true
        failure = nil
        defer { saving = false }
        do {
            try await save(kind, draft.ring)
            dismiss()
        } catch {
            failure = UserMessage.text(for: error)
        }
    }
}
