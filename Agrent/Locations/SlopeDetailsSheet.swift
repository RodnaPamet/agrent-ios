import SwiftUI

/// Everything the slope read measured, behind the map label's «i» (owner,
/// 2026-12-18): the median the label shows, the mean, the steep tenth, the
/// area in each band of both orders, and what it rests on — and the two
/// rules the slope sets, each in its band's section (owner, 2026-12-19:
/// «break it down and keep only what's important as part of other
/// sections»; `LandRuleLines`).
struct SlopeDetailsSheet: View {
    let words: SlopeWords
    /// ДЗЕС 5 and the zone's slope rule; nil leaves them out (a preview).
    var landRules: LandRulesStore? = nil
    @Environment(\.dismiss) private var dismiss

    private var rules: LandRuleLines? { landRules?.state.value.map(LandRuleLines.init) }

    var body: some View {
        NavigationStack {
            // In boxes, as the journal's record (#801): what was measured,
            // then each order's bands with the rule the slope sets there,
            // then what it rests on.
            ScrollView {
                FormSections {
                    FormSection(SlopeWords.measuredTitle) {
                        rows(words.summary)
                    }
                    if !words.dzes.isEmpty {
                        FormSection(SlopeWords.dzesTitle) {
                            if let line = rules?.tillage { LandRuleLinesView(lines: [line]); FormRule() }
                            rows(words.dzes)
                        }
                    }
                    if !words.programme.isEmpty {
                        FormSection(SlopeWords.programmeTitle) {
                            if let line = rules?.nitrateSlope { LandRuleLinesView(lines: [line]); FormRule() }
                            rows(words.programme)
                        }
                    }
                    FormSection(SlopeWords.sourceTitle) {
                        if let caution = words.caution {
                            Text(caution).font(.footnote).foregroundStyle(Palette.secondaryText)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Text(words.credit).font(.caption).foregroundStyle(Palette.secondaryText)
                            .fixedSize(horizontal: false, vertical: true)
                        FoldedNote(words.notes.joined(separator: " "))
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
            }
            .pageBackground()
            .inlineTitle(SlopeWords.title)
            .floatingClose { dismiss() }
        }
        // A link or a notification closes it to show where it leads (#714).
        .closesForRoutes()
    }

    /// Lines with a hairline between them, as a record's facts.
    @ViewBuilder
    private func rows(_ lines: [String]) -> some View {
        ForEach(Array(lines.enumerated()), id: \.offset) { index, line in
            if index > 0 { FormRule() }
            Text(line).fixedSize(horizontal: false, vertical: true)
        }
    }
}
