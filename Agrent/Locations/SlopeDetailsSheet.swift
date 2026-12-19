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
            List {
                Section {
                    ForEach(words.summary, id: \.self) { Text($0).pageRow() }
                }
                if !words.dzes.isEmpty {
                    Section(titled: SlopeWords.dzesTitle) {
                        if let line = rules?.tillage { LandRuleLinesView(lines: [line]).pageRow() }
                        ForEach(words.dzes, id: \.self) { Text($0).pageRow() }
                    }
                }
                if !words.programme.isEmpty {
                    Section(titled: SlopeWords.programmeTitle) {
                        if let line = rules?.nitrateSlope { LandRuleLinesView(lines: [line]).pageRow() }
                        ForEach(words.programme, id: \.self) { Text($0).pageRow() }
                    }
                }
                Section {
                    ForEach(words.notes, id: \.self) {
                        Text($0).font(.footnote).foregroundStyle(Palette.secondaryText).pageRow()
                    }
                } footer: {
                    SectionFooter { Text(words.credit) }
                }
            }
            .pageBackground()
            .inlineTitle(SlopeWords.title)
            .floatingClose { dismiss() }
        }
        // A link or a notification closes it to show where it leads (#714).
        .closesForRoutes()
    }
}
