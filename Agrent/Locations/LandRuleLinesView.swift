import SwiftUI

/// The rules that belong to a section, under its own lines (owner,
/// 2026-12-19: «keep only what's important as part of other sections»).
/// One element for VoiceOver, as the card around it is.
struct LandRuleLinesView: View {
    let lines: [LandRuleLines.Line]
    var footnote: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(lines, id: \.text) { line in
                switch line.weight {
                case .strong: Text(line.text).font(.subheadline.weight(.semibold))
                case .plain: Text(line.text).font(.footnote)
                case .muted: Text(line.text).font(.footnote).foregroundStyle(Palette.secondaryText)
                }
            }
            if let footnote {
                Text(footnote).font(.caption).foregroundStyle(Palette.secondaryText)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(A11y.sentence(lines.map(\.text) + [footnote].compactMap { $0 }))
    }
}
