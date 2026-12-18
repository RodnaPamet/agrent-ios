import SwiftUI

/// «Какво важи за парцела» on a parcel's screen (agri-saas #3521). Quiet while
/// it loads, like the cards around it; a failed read says so.
struct LandRulesSection: View {
    let store: LandRulesStore

    var body: some View {
        switch store.state {
        case .loading:
            EmptyView()
        case .failed(let message):
            VStack(alignment: .leading, spacing: 6) {
                SectionTitle(LandRulesCard.title, font: ParcelHistoryCopy.sectionTitleFont)
                Text(message)
                    .font(.footnote)
                    .foregroundStyle(Palette.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.vertical, 4)
        case .loaded(let rules, _):
            LandRulesCardView(card: LandRulesCard(rules))
        }
    }
}
