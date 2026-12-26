import SwiftUI

/// A heading that folds what is under it (owner, 2026-12-26, on a parcel's
/// «История»: «folded by default and unfolded by pressing the section title»).
///
/// Not a `DisclosureGroup`: in a List that makes a row of every line it holds,
/// and these sections are one row each of a drawn box.
///
/// The height changes AT ONCE, and only the arrow turns. A List resizes its row
/// on its own clock and keeps the row's content in the middle meanwhile, so an
/// animated change slid the title down through the text (owner, 2026-12-26).
struct FoldingTitle: View {
    let title: String
    let font: Font
    @Binding var open: Bool
    @Environment(\.accessibilityReduceMotion) private var still

    init(_ title: String, font: Font, open: Binding<Bool>) {
        self.title = title
        self.font = font
        _open = open
    }

    var body: some View {
        Button {
            open.toggle()
        } label: {
            HStack(spacing: 12) {
                SectionTitle(title, font: font)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                Image(systemName: "chevron.down")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Palette.secondaryText)
                    // Scoped to the turn: the arrow's place moves with the title.
                    .animation(still ? nil : .easeInOut(duration: 0.2)) {
                        $0.rotationEffect(.degrees(open ? 180 : 0))
                    }
                    .accessibilityHidden(true)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        // Borderless: a plain button in a List row answers a tap anywhere in
        // the row, and the buttons under the title would fold the section.
        .buttonStyle(.borderless)
        // The release of a press is animated, and took the title's new place with
        // it: the row had jumped and the title came sliding after. Grouped, its
        // place is the row's to set.
        .geometryGroup()
        // The 44 points are for the finger; the first line stands by its title.
        .padding(.bottom, open ? -10 : 0)
        .accessibilityValue(open ? "Разгънато" : "Свито")
        .accessibilityHint(open ? "Свива раздела" : "Показва раздела")
    }
}
