import SwiftUI

/// «ⓘ» beside a title, for what explains the page rather than says something
/// about this farm: a source, a legal reference, how a figure is worked out
/// (owner, 2026-12-26: «find a way to fold these texts in every page under a
/// button or remove them entirely»).
///
/// Never for what the person must act on, an error, a warning, a price, or
/// what they are agreeing to: those stay in sight.
struct InfoToggle: View {
    /// What it explains, for VoiceOver.
    let about: String
    @Binding var open: Bool
    @Environment(\.accessibilityReduceMotion) private var still

    var body: some View {
        Button {
            withAnimation(still ? nil : .easeInOut(duration: 0.2)) { open.toggle() }
        } label: {
            Image(systemName: open ? "info.circle.fill" : "info.circle")
                .font(.body)
                .foregroundStyle(Palette.secondaryText)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        // Its own tap area in a List row, as `FoldingTitle`'s.
        .buttonStyle(.borderless)
        .accessibilityLabel("Пояснение: \(about)")
        .accessibilityValue(open ? "Разгънато" : "Свито")
        .accessibilityInputLabels(A11y.spokenNames("Пояснение", "Info"))
    }
}

/// The lines an `InfoToggle` opens.
struct Explanation: View {
    let lines: [String]

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(lines, id: \.self) { Text($0) }
        }
        .font(.footnote)
        .foregroundStyle(Palette.secondaryText)
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
    }
}
