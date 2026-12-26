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
        let parts = rules?.state.value.map(LandRuleLines.init)
        let zoneRules = parts?.nitrate ?? []
        let saysHeadline = zoneRules.isEmpty || !card.impliedByRules
        return VStack(alignment: .leading, spacing: 6) {
            FoldingTitle(NitrateZoneCard.title, font: ParcelHistoryCopy.sectionTitleFont, open: $open,
                         explains: (saysHeadline ? [] : [card.headline]) + card.explains + [parts?.asOf].compactMap { $0 })
            if open { details(card, saysHeadline: saysHeadline, rules: zoneRules) }
        }
        .padding(.vertical, 4)
    }

    @ViewBuilder
    private func details(_ card: NitrateZoneCard, saysHeadline: Bool, rules: [LandRuleLines.Line]) -> some View {
        if saysHeadline || !card.notes.isEmpty || card.statement != nil {
            answer(card, saysHeadline: saysHeadline)
        }

        // The zone's own rules (ceiling, winter ban) under its headline.
        if !rules.isEmpty { LandRuleLinesView(lines: rules) }

        if card.offersStatement {
            NitrateZoneStatementControls(store: store, declared: card.declared)
        }
    }

    private func answer(_ card: NitrateZoneCard, saysHeadline: Bool) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            // Warning ink in a zone; default ink otherwise — never the
            // success colour, because `outside` is not a compliance pass.
            if saysHeadline {
                Text(card.headline)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(card.inZone ? AnyShapeStyle(Palette.warning) : AnyShapeStyle(.primary))
            }
            ForEach(card.notes, id: \.self) { note in
                Text(note)
                    .font(.footnote)
                    .foregroundStyle(Palette.secondaryText)
            }
            if let statement = card.statement {
                Text(statement).font(.footnote)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(card.spoken(headline: saysHeadline))
    }
}
