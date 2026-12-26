import SwiftUI

/// «Нитратно уязвима зона» on a parcel's screen (agri-saas #3525): the
/// server's answer in words, and — only where the map cannot answer — the
/// farmer's own statement. Quiet while it loads, like «Задачи» and
/// «Коментари»; a failed read says so rather than guessing.
struct NitrateZoneSection: View {
    let store: NitrateZoneStore
    /// The nitrogen ceiling and the winter ban, once the rules are read.
    var rules: LandRulesStore? = nil
    /// Folded until its title is pressed (owner, 2026-12-26).
    @State private var open = false

    var body: some View {
        switch store.state {
        case .loading:
            EmptyView()
        case .failed(let message):
            VStack(alignment: .leading, spacing: 6) {
                FoldingTitle(NitrateZoneCard.title, font: ParcelHistoryCopy.sectionTitleFont, open: $open)
                if open {
                    Text(message)
                        .font(.footnote)
                        .foregroundStyle(Palette.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.vertical, 4)
        case .loaded(let coverage, _):
            card(NitrateZoneCard(coverage))
        }
    }

    private func card(_ card: NitrateZoneCard) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            FoldingTitle(NitrateZoneCard.title, font: ParcelHistoryCopy.sectionTitleFont, open: $open)
            if open { details(card) }
        }
        .padding(.vertical, 4)
    }

    @ViewBuilder
    private func details(_ card: NitrateZoneCard) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            // Warning ink in a zone; default ink otherwise — never the
            // success colour, because `outside` is not a compliance pass.
            if card.inZone {
                Text(card.headline)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Palette.warning)
            } else {
                Text(card.headline)
                    .font(.subheadline.weight(.semibold))
            }
            ForEach(card.notes, id: \.self) { note in
                Text(note)
                    .font(.footnote)
                    .foregroundStyle(Palette.secondaryText)
            }
            if let statement = card.statement {
                Text(statement).font(.footnote)
            }
            ForEach(card.source, id: \.self) { line in
                Text(line)
                    .font(.caption)
                    .foregroundStyle(Palette.secondaryText)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(card.spoken)

        // The zone's own rules (ceiling, winter ban) under its headline.
        if let rules = rules?.state.value, case let parts = LandRuleLines(rules), !parts.nitrate.isEmpty {
            LandRuleLinesView(lines: parts.nitrate, footnote: parts.asOf)
        }

        if card.offersStatement {
            NitrateZoneStatementControls(store: store, declared: card.declared)
        }
    }
}
