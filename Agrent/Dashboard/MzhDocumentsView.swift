import SwiftUI

/// «МЗХ»: the ministry's last hundred publications, from «Ново от МЗХ»'s
/// title on «Начало» (owner, 2026-12-06, #734).
///
/// Newest first, as «Начало» lists them, each row the block's own row (the
/// series, the day, the AI summary, the document a tap away). A search over
/// the heading, the series and the summary, and a topic to narrow by.
///
/// The search and the topic are done HERE, over the hundred the server sent:
/// a hundred rows are nothing to filter on a phone, and an answer that does
/// not go back to the server works in a field with no signal once the page
/// has loaded.
///
/// The topics are the server's (agri-saas #3390): our tags, not МЗХ's. Until
/// it sends them the chips are not drawn — a row of «Всички» alone would be
/// a control that does nothing.
struct MzhDocumentsView: View {
    @State private var state: LoadState<MzhDocumentsResponse> = .loading
    @State private var query = ""
    /// The topic chosen, by key; nil is every topic.
    @State private var topic: String?

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Group {
                if let response = state.value {
                    page(response)
                } else if let failure = state.failureText {
                    ErrorState(message: MzhWords.failed(failure)) { await load(showCachedFirst: false) }
                } else {
                    ProgressView("Зареждане…")
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .background(Palette.Surface.page)
            .inlineTitle(MzhWords.pageTitle)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Готово") { dismiss() }
                        .accessibilityInputLabels(A11y.Spoken.done)
                }
            }
        }
        .task { await load(showCachedFirst: true) }
    }

    private func load(showCachedFirst: Bool) async {
        if state.value == nil { state = .loading }
        await CachedResource.loadShowingCacheFirst(
            MzhDocumentsAPI.pagePath, showCachedFirst: showCachedFirst
        ) { data in
            try await MzhDocumentsAPI.decode(data)
        } publish: { state = $0 }
    }

    private func page(_ response: MzhDocumentsResponse) -> some View {
        let shown = MzhPageRules.shown(response.documents, query: query, topic: topic)
        return List {
            Section {
                SearchField(text: $query, prompt: MzhWords.searchPrompt, title: MzhWords.searchField) {}
                    .listRowSeparator(.hidden)
                    .pageRow()
                if !response.topics.isEmpty {
                    topicChips(response.topics)
                        .listRowSeparator(.hidden)
                        .pageRow()
                }
            }
            Section {
                if response.documents.isEmpty {
                    Text(MzhWords.empty)
                        .font(.footnote)
                        .foregroundStyle(Palette.secondaryText)
                        .pageRow()
                } else if shown.isEmpty {
                    Text(MzhWords.nothingFound)
                        .font(.footnote)
                        .foregroundStyle(Palette.secondaryText)
                        .pageRow()
                } else {
                    ForEach(shown) { document in
                        MzhDocumentRow(document: document).pageRow()
                    }
                }
            }
        }
        .listStyle(.plain)
        .pageBackground()
        .refreshable { await PullToRefresh.bounded { await load(showCachedFirst: false) } }
    }

    /// «Всички» and one chip per topic, scrolled sideways. One chosen at a
    /// time: a document carries few topics, and two chosen would read as
    /// "either" to one farmer and "both" to the next.
    private func topicChips(_ topics: [MzhDocumentsResponse.Topic]) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                chip(MzhWords.allTopics, isOn: topic == nil) { topic = nil }
                ForEach(topics) { item in
                    chip(item.label, isOn: topic == item.key) {
                        topic = topic == item.key ? nil : item.key
                    }
                }
            }
            .padding(.vertical, 2)
        }
        .clearsNoCorner()
    }

    private func chip(_ label: String, isOn: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(label)
                .font(.subheadline.weight(isOn ? .semibold : .regular))
                .foregroundStyle(isOn ? Palette.Chip.activityText : Color.primary)
                .padding(.horizontal, 12)
                .frame(minHeight: 44)
                .background(isOn ? Palette.Chip.activityFill : Palette.Surface.card, in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        // The chosen state is said, not only drawn: the fill is the only
        // other difference.
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// What the page shows, from values, so the rule is a test rather than a
/// screenshot (#734).
enum MzhPageRules {
    /// The documents in the server's order (newest first), narrowed to the
    /// chosen topic and to the search's words.
    static func shown(_ documents: [MzhDocument], query: String, topic: String?) -> [MzhDocument] {
        documents.filter { document in
            (topic.map { document.topics.contains($0) } ?? true) && document.matches(query)
        }
    }
}
