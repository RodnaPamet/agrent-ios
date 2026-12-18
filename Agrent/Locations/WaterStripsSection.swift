import SwiftUI

/// «Водни обекти» on a parcel's screen (agri-saas #3521). Quiet while it
/// loads, like «Задачи» and «Коментари»; a failed read says so.
struct WaterStripsSection: View {
    let store: WaterStripsStore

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
            WaterStripsCardView(card: WaterStripsCard(strips))
        }
    }
}
