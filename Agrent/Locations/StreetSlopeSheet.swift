import MapKit
import SwiftUI

/// «Наклон на улица» (agri-saas #3597; owner 2026-12-18), opened from
/// «Карта»: search a street anywhere in the world, pick it, and read how
/// steep it is along its length, with the steepest stretch on the map.
///
/// The search runs on «Търси» or the keyboard's return, never as the user
/// types — OpenStreetMap's rule for its search.
struct StreetSlopeSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var store = StreetSlopeStore()
    @State private var query = ""
    @State private var camera: MapCameraPosition = .automatic

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text(StreetSlopeWords.intro)
                        .font(.footnote)
                        .foregroundStyle(Palette.secondaryText)
                    HStack {
                        TextField(StreetSlopeWords.placeholder, text: $query,
                                  prompt: .fieldPrompt(StreetSlopeWords.placeholder))
                            .textInputAutocapitalization(.words)
                            .submitLabel(.search)
                            .onSubmit(find)
                        Button(StreetSlopeWords.search, action: find)
                            .buttonStyle(.borderedProminent)
                            .disabled(!StreetSlopeStore.canSearch(query) || store.search == .searching)
                    }
                }
                .pageRow()

                switch store.slope {
                case .none:
                    streets
                case .reading:
                    Section { ProgressView(StreetSlopeWords.reading) }.pageRow()
                case .failed(let message):
                    Section { Text(message).foregroundStyle(Palette.warning) }.pageRow()
                case .read(let slope):
                    result(slope)
                }
            }
            .pageBackground()
            .inlineTitle(StreetSlopeWords.title)
            .floatingClose { dismiss() }
        }
        // A link or a notification closes it to show where it leads.
        .closesForRoutes()
    }

    /// A figure under its label, the label printed small and the value large:
    /// the grade is what the screen is for, so it is not drawn in the muted
    /// colour a `ValueRow` gives a value.
    private func figure(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.footnote).foregroundStyle(Palette.secondaryText)
            Text(value).font(.title3.weight(.semibold))
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(A11y.sentence([label, value]))
    }

    private func find() {
        Task { await store.find(query) }
    }

    @ViewBuilder
    private var streets: some View {
        switch store.search {
        case .idle:
            EmptyView()
        case .searching:
            Section { ProgressView() }.pageRow()
        case .failed(let message):
            Section { Text(message).foregroundStyle(Palette.warning) }.pageRow()
        case .found(let list) where list.isEmpty:
            Section { Text(StreetSlopeWords.nothingFound).foregroundStyle(Palette.secondaryText) }.pageRow()
        case .found(let list):
            Section(titled: StreetSlopeWords.pick) {
                ForEach(list) { street in
                    Button {
                        Task { await store.choose(street) }
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(street.name).font(.headline)
                            Text(street.place).font(.footnote).foregroundStyle(Palette.secondaryText)
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
            .pageRow()
        }
    }

    @ViewBuilder
    private func result(_ s: StreetSlope) -> some View {
        Section {
            VStack(alignment: .leading, spacing: 2) {
                Text(s.name).font(.headline)
                Text(s.place).font(.footnote).foregroundStyle(Palette.secondaryText)
            }
            map(s)
                .frame(height: 240)
                .listRowInsets(EdgeInsets())
            if s.available, let overall = s.overall, let steepest = s.steepest {
                figure(StreetSlopeWords.overallLabel,
                       StreetSlopeWords.grade(percent: overall.percent, degrees: overall.degrees))
                if let start = s.startElevationM, let end = s.endElevationM {
                    Text(StreetSlopeWords.fromTo(start, end)).font(.footnote).foregroundStyle(Palette.secondaryText)
                }
                figure(StreetSlopeWords.steepestLabel(s.stretchM),
                       StreetSlopeWords.grade(percent: steepest.percent, degrees: steepest.degrees))
                if let length = s.lengthM, let climb = s.climbM, let descent = s.descentM {
                    let parts = StreetSlopeWords.lengthParts(length: length, climb: climb, descent: descent)
                    MetaRow {
                        Text(parts[0])
                        MetaSeparator()
                        Text(parts[1])
                        MetaSeparator()
                        Text(parts[2])
                    }
                    .font(.footnote)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(A11y.sentence(parts))
                }
            } else {
                Text(StreetSlopeWords.elevationMissing).foregroundStyle(Palette.secondaryText)
            }
            Text(StreetSlopeWords.approximate).font(.footnote).foregroundStyle(Palette.secondaryText)
            MetaRow {
                Text(StreetSlopeWords.streetCredit)
                MetaSeparator()
                Text(StreetSlopeWords.elevationCredit)
            }
            .font(.caption)
            .foregroundStyle(Palette.secondaryText)
            if let url = s.osmURL {
                Link(StreetSlopeWords.openOSM, destination: url).font(.footnote)
            }
            Button(StreetSlopeWords.another) { store.clearChoice() }
                .font(.footnote)
        }
        .pageRow()
    }

    private func coordinates(_ pairs: [[Double]]) -> [CLLocationCoordinate2D] {
        pairs.compactMap { $0.count == 2 ? CLLocationCoordinate2D(latitude: $0[1], longitude: $0[0]) : nil }
    }

    private func map(_ s: StreetSlope) -> some View {
        Map(position: $camera, interactionModes: [.pan, .zoom]) {
            ForEach(Array(s.lines.enumerated()), id: \.offset) { _, line in
                MapPolyline(coordinates: coordinates(line))
                    .stroke(Palette.accent, lineWidth: 5)
            }
            if let steepest = s.steepest, steepest.line.count > 1 {
                MapPolyline(coordinates: coordinates(steepest.line))
                    .stroke(Palette.warning, lineWidth: 7)
            }
        }
        .mapStyle(.standard(elevation: .realistic, pointsOfInterest: .excludingAll))
        .accessibilityHidden(true)
        .onAppear { camera = .automatic }
    }
}
