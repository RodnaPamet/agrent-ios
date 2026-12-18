import SwiftUI

/// The rules, one line each, read as one element by VoiceOver.
struct LandRulesCardView: View {
    let card: LandRulesCard

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            SectionTitle(LandRulesCard.title, font: ParcelHistoryCopy.sectionTitleFont)
            VStack(alignment: .leading, spacing: 4) {
                ForEach(card.lines, id: \.text) { line in
                    switch line.weight {
                    case .strong: Text(line.text).font(.subheadline.weight(.semibold))
                    case .plain: Text(line.text).font(.footnote)
                    case .muted: Text(line.text).font(.footnote).foregroundStyle(Palette.secondaryText)
                    }
                }
                ForEach(card.footnotes, id: \.self) { note in
                    Text(note)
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
