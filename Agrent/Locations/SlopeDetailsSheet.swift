import SwiftUI

/// Everything the slope read measured, behind the map label's «i» (owner,
/// 2026-12-18): the median the label shows, the mean, the steep tenth, the
/// area in each band of both orders, and what it rests on — and, since
/// 2026-12-19 (owner: «fold this menu into the slope subpage»), «Какво важи
/// за парцела», which left the parcel's page for here.
struct SlopeDetailsSheet: View {
    let words: SlopeWords
    /// «Какво важи за парцела»; nil hides it (a preview, a test).
    var landRules: LandRulesStore? = nil
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(words.summary, id: \.self) { Text($0).pageRow() }
                }
                if let landRules {
                    Section {
                        LandRulesSection(store: landRules).pageRow()
                    }
                }
                if !words.dzes.isEmpty {
                    Section(titled: SlopeWords.dzesTitle) {
                        ForEach(words.dzes, id: \.self) { Text($0).pageRow() }
                    }
                }
                if !words.programme.isEmpty {
                    Section(titled: SlopeWords.programmeTitle) {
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
