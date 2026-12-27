import SwiftUI

/// «Почвен анализ» in «Грижа» (owner, 2026-12-27): a folding title as «Риск»
/// and the zone have. Open, the newest report in full and the earlier ones by
/// their day, each folded the same way.
struct SoilAnalysisSection: View {
    let analyses: [SoilAnalysis]
    /// The server had more than one page of them.
    let isPartial: Bool
    let mayWrite: Bool
    let onAdd: () -> Void
    let onEdit: (SoilAnalysis) -> Void

    @State private var open = false
    @State private var opened: Set<String> = []

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            FoldingTitle(ParcelHistoryCopy.soil, font: ParcelHistoryCopy.sectionTitleFont, open: $open,
                         explains: ["Стойностите са от протоколите на лабораторията. Агрент не ги преизчислява и не дава норми за торене по тях."])
            if open {
                if let newest = analyses.first {
                    report(newest)
                    ForEach(analyses.dropFirst()) { earlier in
                        FoldingTitle(earlier.title, font: .subheadline.weight(.semibold), open: isOpen(earlier.id))
                        if opened.contains(earlier.id) { report(earlier, dated: false) }
                    }
                    if isPartial {
                        Text("Показани са последните \(analyses.count) анализа.").font(.footnote)
                            .foregroundStyle(Palette.secondaryText)
                    }
                } else {
                    Text(ParcelHistoryCopy.emptySection).font(.footnote).foregroundStyle(Palette.secondaryText)
                }
                if mayWrite {
                    Button(action: onAdd) {
                        HStack(spacing: 4) {
                            Image(systemName: "plus").accessibilityHidden(true)
                            Text(ParcelHistoryCopy.soilAdd)
                        }
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(Palette.Gold.text)
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.borderless)
                }
            }
        }
        .padding(.vertical, 6)
        // The line under the row begins at its edge, as under the others.
        .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
    }

    private func isOpen(_ id: String) -> Binding<Bool> {
        Binding(get: { opened.contains(id) },
                set: { if $0 { opened.insert(id) } else { opened.remove(id) } })
    }

    private func report(_ analysis: SoilAnalysis, dated: Bool = true) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                if dated { Text(analysis.title).font(.subheadline.weight(.semibold)) }
                if !analysis.report.origin.isEmpty {
                    Text(analysis.report.origin.joined(separator: " · ")).font(.footnote).foregroundStyle(Palette.secondaryText)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(A11y.sentence([dated ? analysis.title : nil] + analysis.report.origin))
            ForEach(analysis.report.figures) { figure in
                AdaptiveRow(spacing: 8) {
                    Text(figure.label).foregroundStyle(Palette.secondaryText)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Text(figure.text).fontWeight(.medium).monospacedDigit()
                }
                .font(.subheadline)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(figure.spoken)
            }
            if let notes = analysis.notes?.recorded {
                Text(notes).font(.footnote).foregroundStyle(Palette.secondaryText).fixedSize(horizontal: false, vertical: true)
            }
            if mayWrite {
                Button("Коригирай") { onEdit(analysis) }
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(Palette.Gold.text)
                    .buttonStyle(.borderless)
                    .frame(minHeight: 44)
                    .accessibilityLabel("Коригирай анализа от \(analysis.title)")
                    .accessibilityInputLabels(["Коригирай"])
            }
        }
    }
}
