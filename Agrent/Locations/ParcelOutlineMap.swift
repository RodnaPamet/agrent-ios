import MapKit
import SwiftUI

/// The parcel on the map, at the top of its history (owner, 2026-11-06:
/// "add box with the parcel on the map when the parcel's history page is
/// open"): its outline over the imagery, framed to fit, and the phone's
/// dot with «Намирате се в …» while it stands inside.
///
/// Still, like the task's map (`TaskParcelMap`): in a scrolling page a map
/// that took the drag would steal the scroll, and the camera already frames
/// the one parcel this page is about. Карта is where a farm is explored.
struct ParcelOutlineMap: View {
    let parcel: Parcel
    /// The part of the parcel inside a nitrate vulnerable zone (agri-saas
    /// #3529), drawn over the outline; nil draws nothing.
    var zoneInside: ParcelGeometry? = nil
    /// The slope, INSIDE the field (owner, 2026-12-18): «13,2% ⓘ» at the
    /// server's label point; tapping it opens the details. Nil draws nothing.
    var slopeLabel: SlopeWords.MapLabel? = nil
    var onSlopeInfo: (() -> Void)? = nil
    /// ДЗЕС 8 landscape features (agri-saas #3576): suggestions dashed,
    /// confirmed ones solid.
    var landscape: [LandscapeFeature] = []

    /// The zone part in words, for VoiceOver; seen, it is `ZoneLegend`.
    static let zoneLegend = "Оранжевото с прекъсната линия е частта в нитратно уязвима зона."

    @ScaledMetric(relativeTo: .body) private var scaledHeight: CGFloat = 180
    @State private var location = DeviceLocation.shared

    var body: some View {
        Map(initialPosition: .region(MKCoordinateRegion(fitting: [parcel]) ?? .bulgaria), interactionModes: []) {
            ForEach(Array((parcel.geometry?.mapPolygons ?? []).enumerated()), id: \.offset) { _, polygon in
                MapPolygon(polygon)
                    .foregroundStyle(Palette.Map.TaskParcels.marked.opacity(0.28))
                    .stroke(Palette.Map.TaskParcels.marked, lineWidth: 2)
            }
            ForEach(Array((zoneInside?.mapPolygons ?? []).enumerated()), id: \.offset) { _, polygon in
                MapPolygon(polygon)
                    .foregroundStyle(Palette.Map.NitrateZone.inside.opacity(Palette.Map.NitrateZone.insideFillOpacity))
                    .stroke(Palette.Map.NitrateZone.inside, style: StrokeStyle(lineWidth: 2, dash: [5, 3]))
            }
            ForEach(landscape) { feature in
                ForEach(Array((feature.geometry?.mapPolygons ?? []).enumerated()), id: \.offset) { _, polygon in
                    MapPolygon(polygon)
                        .foregroundStyle(Palette.Map.Landscape.fill.opacity(feature.isConfirmed ? 0.45 : 0.25))
                        .stroke(Palette.Map.Landscape.line,
                                style: StrokeStyle(lineWidth: feature.isConfirmed ? 2 : 1.5, dash: feature.isConfirmed ? [] : [4, 2]))
                }
            }
            if let slopeLabel, let onSlopeInfo {
                Annotation(SlopeWords.title, coordinate: slopeLabel.coordinate, anchor: .center) {
                    Button(action: onSlopeInfo) {
                        HStack(spacing: 4) {
                            Text(slopeLabel.text)
                            Image(systemName: "info.circle")
                        }
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(.regularMaterial, in: Capsule())
                        // A thumb-sized target around a small pill.
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                .annotationTitles(.hidden)
            }
            if location.access == .allowed { UserAnnotation() }
        }
        .mapStyle(.hybrid(elevation: .flat, pointsOfInterest: .excludingAll))
        .frame(height: min(scaledHeight, 300))
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spokenLabel)
        .accessibilityAddTraits(.isImage)
        // The pill sits inside an element whose children are ignored, so
        // VoiceOver reaches the details through an action of the map itself.
        .accessibilityActions {
            if slopeLabel != nil, let onSlopeInfo {
                Button(SlopeWords.info, action: onSlopeInfo)
            }
        }
        .overlay(alignment: .top) { StandingInLabel(parcels: [parcel]) }
        .overlay(alignment: .bottomLeading) {
            if zoneInside != nil { ZoneLegend() }
        }
        .showsDeviceLocation()
    }

    private var spokenLabel: String {
        var parts = ["\(parcel.name) на картата"]
        if let slopeLabel { parts.append("\(SlopeWords.title) \(slopeLabel.text)") }
        if zoneInside != nil { parts.append(Self.zoneLegend) }
        return parts.joined(separator: ". ")
    }
}

/// The zone's own line, short, in a corner of the map; pressing it says what
/// it is (owner, 2026-12-26: the sentence covered the lower part of the
/// parcel).
struct ZoneLegend: View {
    static let words = "В нитратно уязвима зона"
    @State private var open = false
    @Environment(\.accessibilityReduceMotion) private var still

    var body: some View {
        Button {
            withAnimation(still ? nil : .easeInOut(duration: 0.2)) { open.toggle() }
        } label: {
            HStack(spacing: 8) {
                Path { path in
                    path.move(to: CGPoint(x: 0, y: 2))
                    path.addLine(to: CGPoint(x: 29, y: 2))
                }
                .stroke(Palette.Map.NitrateZone.inside, style: StrokeStyle(lineWidth: 3, dash: [5, 3]))
                .frame(width: 29, height: 4)
                if open { Text(Self.words).font(.caption) }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8))
            .padding(8)
            // A thumb-sized target around a small line.
            .frame(minWidth: 44, minHeight: 44, alignment: .bottomLeading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Легенда")
        .accessibilityValue(open ? Self.words : "Свито")
        .accessibilityInputLabels(A11y.spokenNames("Легенда", "Legend"))
    }
}
