import SwiftUI

/// The status, as a document's status field: upright bordered capitals.
///
/// The journal's values stood in a hand-written face from #770 until
/// 2026-12-26, when the owner asked for the regular one back. The sections,
/// their boxes, the dates set apart and this field stayed.
struct Stamp: View {
    let text: String
    var color: Color = Palette.success

    var body: some View {
        Text(text.uppercased())
            .font(.caption.weight(.bold))
            .tracking(1.2)
            .foregroundStyle(color)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(color, lineWidth: 1))
            .accessibilityLabel(text)
    }
}
