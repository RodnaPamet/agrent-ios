import SwiftUI

/// «Елементи на ландшафта (ДЗЕС 8)» on a parcel's screen (agri-saas #3576):
/// what was detected on and within 5 m of the parcel, each confirmable or
/// deletable here, with the rules that come with them. Redrawing is the
/// web's (owner, 2026-12-18), and the section says so.
struct LandscapeFeaturesSection: View {
    let store: LandscapeFeaturesStore

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionTitle(LandscapeWords.title, font: ParcelHistoryCopy.sectionTitleFont)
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
                            delete: { store.delete(feature) }
                        )
                    }
                }
                if answer.woodlandM2 > 0 { muted(LandscapeWords.woodland(answer.woodlandM2)) }
                Text(LandscapeWords.keep).font(.footnote)
                Text(LandscapeWords.noCutting(answer.noCutting)).font(.footnote)
                if !store.features.isEmpty { muted(LandscapeWords.redrawOnWeb) }
                Text(LandscapeWords.credit)
                    .font(.caption2)
                    .foregroundStyle(Palette.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            } else if store.loadFailed {
                muted(LandscapeWords.loadFailed)
            }
            if let failure = store.failure { muted(failure) }
        }
        .padding(.vertical, 4)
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

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(LandscapeWords.kind(feature.kind)).font(.subheadline.weight(.semibold))
                Spacer(minLength: 8)
                Text(feature.isConfirmed ? LandscapeWords.confirmed : LandscapeWords.suggested)
                    .font(.footnote)
                    .foregroundStyle(feature.isConfirmed ? Palette.accent : Palette.secondaryText)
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
            HStack(spacing: 12) {
                if !feature.isConfirmed {
                    Button(LandscapeWords.confirm, action: confirm)
                        .buttonStyle(.bordered)
                        .disabled(confirming)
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
