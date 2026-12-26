import SwiftUI

/// «Елементи на ландшафта (ДЗЕС 8)» on a parcel's screen (agri-saas #3576):
/// what was detected on and within 5 m of the parcel, each confirmable or
/// deletable here, with the rules that come with them. Redrawing is the
/// web's (owner, 2026-12-18), and the section says so.
struct LandscapeFeaturesSection: View {
    let store: LandscapeFeaturesStore
    /// The parcel, for the editor's map; nil hides «Добави елемент» and
    /// «Очертай» (#778).
    var parcel: Parcel? = nil
    @State private var drawing: DrawTarget?
    /// Folded until its title is pressed (owner, 2026-12-26).
    @State private var open = false

    /// What the editor is open for: a new feature, or one to redraw.
    private enum DrawTarget: Identifiable {
        case new
        case redraw(LandscapeFeature)
        var id: String { if case .redraw(let f) = self { f.id } else { "new" } }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            FoldingTitle(LandscapeWords.title, font: ParcelHistoryCopy.sectionTitleFont, open: $open)
            if open { details }
            // Of a button the person pressed, so said folded or not.
            if let failure = store.failure { muted(failure) }
        }
        .padding(.vertical, 4)
        .fullScreenCover(item: $drawing) { target in
            if let parcel {
                switch target {
                case .new:
                    LandscapeDrawSheet(parcel: parcel, others: store.features) { kind, ring in
                        try await store.create(kind: kind, ring: ring)
                    }
                case .redraw(let feature):
                    LandscapeDrawSheet(parcel: parcel, others: store.features, existing: feature) { _, ring in
                        try await store.reshape(feature, ring: ring)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var details: some View {
        if let answer = store.answer {
            if answer.scannedAt == nil {
                muted(answer.scanPending ? LandscapeWords.scanning : LandscapeWords.notScanned)
            } else if store.features.isEmpty {
                Text(LandscapeWords.none).font(.footnote)
            } else {
                muted(LandscapeWords.checkOnSite)
                ForEach(store.features) { feature in
                    LandscapeFeatureRow(
                        feature: feature,
                        confirming: store.confirming == feature.id,
                        confirm: { Task { await store.confirm(feature) } },
                        delete: { store.delete(feature) },
                        redraw: parcel != nil && feature.geometry?.firstRing != nil
                            ? { drawing = .redraw(feature) } : nil,
                        setKind: { kind in Task { await store.setKind(feature, to: kind) } }
                    )
                }
            }
            if answer.woodlandM2 > 0 { muted(LandscapeWords.woodland(answer.woodlandM2)) }
            Text(LandscapeWords.keep).font(.footnote)
            Text(LandscapeWords.noCutting(answer.noCutting)).font(.footnote)
            if parcel != nil {
                Button(LandscapeWords.add, systemImage: "plus") { drawing = .new }
                    .buttonStyle(.bordered)
                    .font(.subheadline)
            }
            Text(LandscapeWords.credit)
                .font(.caption2)
                .foregroundStyle(Palette.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
        } else if store.loadFailed {
            muted(LandscapeWords.loadFailed)
        }
    }

    private func muted(_ text: String) -> some View {
        Text(text)
            .font(.footnote)
            .foregroundStyle(Palette.secondaryText)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// One detected feature: what it is, its size and imagery year, and its two
/// actions as buttons — never a swipe alone, which VoiceOver cannot see.
private struct LandscapeFeatureRow: View {
    let feature: LandscapeFeature
    let confirming: Bool
    let confirm: () -> Void
    let delete: () -> Void
    /// Nil when the outline cannot be redrawn here (no parcel, or many parts).
    let redraw: (() -> Void)?
    let setKind: (LandscapeFeature.Kind) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(LandscapeWords.kind(feature.kind)).font(.subheadline.weight(.semibold))
                Spacer(minLength: 8)
                Text(feature.isConfirmed ? LandscapeWords.confirmed : LandscapeWords.suggested)
                    .font(.footnote)
                    .foregroundStyle(feature.isConfirmed ? Palette.Gold.text : AnyShapeStyle(Palette.secondaryText))
            }
            MetaRow {
                Text(LandscapeWords.measures(feature))
                if let imagery = LandscapeWords.imagery(feature) {
                    MetaSeparator()
                    Text(imagery)
                }
            }
            .font(.footnote)
            .foregroundStyle(Palette.secondaryText)
            if let note = LandscapeWords.note(feature) {
                Text(note)
                    .font(.footnote)
                    .foregroundStyle(Palette.secondaryText)
            }
            if let satellite = LandscapeWords.satellite(feature) {
                Text(satellite)
                    .font(.footnote)
                    .foregroundStyle(feature.satelliteCheck == .clearedSuspect ? Palette.warning : Palette.secondaryText)
            }
            // Up to four actions: stacked when a line cannot hold them.
            AdaptiveRow(spacing: 12) {
                if !feature.isConfirmed {
                    Button(LandscapeWords.confirm, action: confirm)
                        .buttonStyle(.bordered)
                        .disabled(confirming)
                }
                if let redraw {
                    Button(LandscapeWords.redraw, action: redraw)
                        .buttonStyle(.bordered)
                }
                // The kind, for a ДЗЕС 8 feature only — never the sweep's scrub.
                if LandscapeFeature.farmerKinds.contains(feature.kind) {
                    Menu(LandscapeWords.kindLabel) {
                        ForEach(LandscapeFeature.farmerKinds, id: \.self) { kind in
                            Button {
                                setKind(kind)
                            } label: {
                                if kind == feature.kind {
                                    Label(LandscapeWords.kind(kind), systemImage: "checkmark")
                                } else {
                                    Text(LandscapeWords.kind(kind))
                                }
                            }
                        }
                    }
                    .buttonStyle(.bordered)
                }
                Button(LandscapeWords.delete, role: .destructive, action: delete)
                    .buttonStyle(.bordered)
            }
            .font(.subheadline)
        }
        .padding(.vertical, 6)
        .accessibilityElement(children: .contain)
    }
}

/// What went, with «Отмени», for the five seconds before it is sent.
struct LandscapeUndoBar: View {
    let store: LandscapeFeaturesStore
    let feature: LandscapeFeature

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(LandscapeWords.deleted(feature))
                .font(.subheadline)
                .foregroundStyle(.primary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
            Button(TreatmentRemoval.undoTitle) { store.list.undo() }
                .fontWeight(.semibold)
                .accessibilityInputLabels(A11y.Spoken.undo)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .solidBar(hairline: .top)
    }
}
