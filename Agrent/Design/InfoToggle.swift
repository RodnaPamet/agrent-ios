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
            // Hyphenated where the largest sizes have to break a word; spoken
            // as written.
            ForEach(lines, id: \.self) { Text(SoftHyphens.display($0)) }
        }
        .font(.footnote)
        .foregroundStyle(Palette.secondaryText)
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(lines.joined(separator: " "))
    }
}

/// A section's gold title with «ⓘ» at its end, for what used to be the
/// section's footer.
struct InfoHeader: View {
    let title: String
    let explains: [String]
    @State private var open = false

    init(_ title: String, explains: String...) {
        self.title = title
        self.explains = explains
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 0) {
                Text(title)
                    .foregroundStyle(Palette.Gold.text)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 8)
                InfoToggle(about: title, open: $open)
            }
            // The 44 points are for the finger, not for a taller header.
            .padding(.vertical, -10)
            if open { Explanation(lines: explains).textCase(nil) }
        }
    }
}

/// The same where there is no title to stand beside: «ⓘ Пояснение» on its
/// own line, in a section's footer or at the foot of a box.
struct FoldedNote: View {
    let lines: [String]
    @State private var open = false
    @Environment(\.accessibilityReduceMotion) private var still

    init(_ lines: String...) { self.lines = lines }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Button {
                withAnimation(still ? nil : .easeInOut(duration: 0.2)) { open.toggle() }
            } label: {
                Label("Пояснение", systemImage: open ? "info.circle.fill" : "info.circle")
                    .font(.footnote)
                    .foregroundStyle(Palette.secondaryText)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .padding(.vertical, -10)
            .accessibilityValue(open ? "Разгънато" : "Свито")
            .accessibilityInputLabels(A11y.spokenNames("Пояснение", "Info"))
            if open { Explanation(lines: lines).textCase(nil) }
        }
    }
}
