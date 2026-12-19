import SwiftUI

/// «Водни обекти» on a parcel's screen (agri-saas #3521). Quiet while it
/// loads, like «Задачи» and «Коментари»; a failed read says so.
struct WaterStripsSection: View {
    let store: WaterStripsStore
    /// The strip without fertiliser by the water, once the rules are read.
    var rules: LandRulesStore? = nil

    var body: some View {
        switch store.state {
        case .loading:
            EmptyView()
        case .failed(let message):
            VStack(alignment: .leading, spacing: 6) {
                SectionTitle(WaterStripsCard.title, font: ParcelHistoryCopy.sectionTitleFont)
                Text(message)
                    .font(.footnote)
                    .foregroundStyle(Palette.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.vertical, 4)
        case .loaded(let strips, _):
            VStack(alignment: .leading, spacing: 6) {
                WaterStripsCardView(card: WaterStripsCard(strips))
                if let rules = rules?.state.value, case let lines = LandRuleLines(rules).water, !lines.isEmpty {
                    LandRuleLinesView(lines: lines)
                }
            }
        }
    }
}
