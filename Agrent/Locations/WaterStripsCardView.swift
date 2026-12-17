import SwiftUI

/// The card's words, read as one element by VoiceOver.
struct WaterStripsCardView: View {
    let card: WaterStripsCard

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            SectionTitle(WaterStripsCard.title, font: ParcelHistoryCopy.sectionTitleFont)
            VStack(alignment: .leading, spacing: 4) {
                Text(card.headline).font(.subheadline.weight(.semibold))
                ForEach(card.lines, id: \.self) { line in
                    Text(line).font(.footnote)
                }
                ForEach(card.caveats, id: \.self) { caveat in
                    Text(caveat)
                        .font(.footnote)
                        .foregroundStyle(Palette.secondaryText)
                }
                if let attribution = card.attribution {
                    Text(attribution)
                        .font(.caption2)
                        .foregroundStyle(Palette.secondaryText)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityElement(children: .combine)
            .accessibilityLabel(card.spoken)
        }
        .padding(.vertical, 4)
    }
}
