import SwiftUI

/// What the assistant's question may be answered with, to tap instead of
/// typing: the farm's crops, or the growth stages of one (agri-saas #4123).
struct AssistantReplies: View {
    let replies: [String]
    let onPick: (String) -> Void

    var body: some View {
        WrappingRow(spacing: 8) {
            ForEach(replies, id: \.self) { words in
                Button { onPick(words) } label: {
                    Text(words)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(Palette.Gold.text)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .frame(minHeight: 44)
                        .background(Palette.Surface.card, in: .rect(cornerRadius: 22))
                        .overlay { RoundedRectangle(cornerRadius: 22).strokeBorder(Palette.Surface.edge, lineWidth: 1) }
                        .contentShape(.rect(cornerRadius: 22))
                }
                .buttonStyle(.plain)
                .accessibilityHint("Изпраща този отговор")
            }
        }
    }
}

/// Views side by side, on as many lines as they need. One wider than the
/// line, at the largest text sizes, has a line of its own and wraps in it.
struct WrappingRow: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let frames = frames(of: subviews, width: proposal.width ?? .infinity)
        return CGSize(width: proposal.width ?? frames.map(\.maxX).max() ?? 0, height: frames.map(\.maxY).max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (view, frame) in zip(subviews, frames(of: subviews, width: bounds.width)) {
            view.place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY), proposal: ProposedViewSize(frame.size))
        }
    }

    private func frames(of subviews: Subviews, width: CGFloat) -> [CGRect] {
        Self.frames(of: subviews.map { view in
            let own = view.sizeThatFits(.unspecified)
            return own.width > width ? view.sizeThatFits(ProposedViewSize(width: width, height: nil)) : own
        }, width: width, spacing: spacing)
    }

    static func frames(of sizes: [CGSize], width: CGFloat, spacing: CGFloat) -> [CGRect] {
        var origin = CGPoint.zero, line: CGFloat = 0
        return sizes.map { size in
            if origin.x > 0, origin.x + size.width > width {
                origin = CGPoint(x: 0, y: origin.y + line + spacing)
                line = 0
            }
            defer { origin.x += size.width + spacing; line = max(line, size.height) }
            return CGRect(origin: origin, size: size)
        }
    }
}
