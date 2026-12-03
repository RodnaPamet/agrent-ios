import SwiftUI

/// The rules of «Начало»'s news strip (#715), apart from the view so they
/// are tests rather than screens.
enum NewsStripRules {
    /// How long a headline stays before the next: long enough to read a
    /// dozen words at a glance, short enough that the strip is seen to turn.
    static let interval: Duration = .seconds(6)

    /// The newest ten of the feed. A strip is news, not an archive: at six
    /// seconds a headline, ten is a minute before the first comes round again.
    static let count = 10

    /// THE OWNER'S RULE (2026-12-03): the strip turns by itself only while
    /// neither Reduce Motion nor VoiceOver is on.
    ///
    /// Reduce Motion asks for no movement the person did not start. And
    /// under VoiceOver a headline that changes while it is being read is
    /// one that cannot be read: the focus stays on the strip and the words
    /// under it go. Either way the newest headline stays, with «Следваща
    /// новина» beside it, which moves on only when tapped.
    static func rotates(reduceMotion: Bool, voiceOver: Bool) -> Bool {
        !reduceMotion && !voiceOver
    }

    /// The headlines the strip turns through: newest first, then the feed's
    /// own order among equal times.
    static func headlines(_ items: [NewsItem]) -> [NewsItem] {
        let newestFirst = items.enumerated().sorted { a, b in
            a.element.publishedAt != b.element.publishedAt
                ? a.element.publishedAt > b.element.publishedAt
                : a.offset < b.offset
        }
        return Array(newestFirst.prefix(count).map(\.element))
    }

    /// The one after `index`, and the first again after the last.
    static func next(after index: Int, of count: Int) -> Int {
        count > 0 ? (index + 1) % count : 0
    }
}

/// One headline of the person's «Новини» feed at a time, in one line at the
/// top of «Начало» (#715). A tap opens the article as «Новини» opens it.
///
/// The strip is two controls side by side: the headline, which opens, and
/// «Следваща новина», which moves on. Not one control with a gesture for
/// the second: a swipe on a row is what scrolls «Начало», and Switch Control
/// and Voice Control reach a button where they could not reach a swipe.
struct NewsStrip: View {
    let headlines: [NewsItem]

    @State private var index = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.openURL) private var openURL

    private var rotates: Bool { NewsStripRules.rotates(reduceMotion: reduceMotion, voiceOver: voiceOver) }

    /// `index` against the list as it is NOW: a refresh can bring fewer.
    private var current: NewsItem? {
        headlines.isEmpty ? nil : headlines[index % headlines.count]
    }

    var body: some View {
        if let item = current {
            HStack(spacing: 4) {
                headline(item)
                if headlines.count > 1 { nextButton }
            }
            .padding(.leading, 12)
            .padding(.vertical, 2)
            .background(Palette.Surface.card, in: RoundedRectangle(cornerRadius: 12))
            // The outgoing headline slides out of the strip, not over the
            // block above it: the List draws a removal outside the label's
            // own clip (seen on A11yShots' first capture).
            .clipShape(RoundedRectangle(cornerRadius: 12))
            // The turn: a new countdown whenever the headline changes, by the
            // clock or by a tap, and none while the strip must stand still.
            // Keyed on what decides it, so turning VoiceOver on mid-count
            // cancels the count rather than letting one last turn through.
            .task(id: Turn(index: index, rotates: rotates, count: headlines.count)) {
                await turnAfterAWhile()
            }
            // Standing still means the NEWEST headline (owner, 2026-12-03),
            // not wherever the clock stopped: back to the first when Reduce
            // Motion or VoiceOver comes on mid-session, and when a refresh
            // brings a newer one while the strip stands still.
            .onChange(of: rotates) { _, now in
                if !now { index = 0 }
            }
            .onChange(of: headlines.first?.id) {
                if !rotates { index = 0 }
            }
        }
    }

    private struct Turn: Equatable {
        let index: Int
        let rotates: Bool
        let count: Int
    }

    /// The clock: one interval, then the next headline — unless the strip
    /// must stand still, or a change of its key cancelled the wait.
    private func turnAfterAWhile() async {
        guard rotates, headlines.count > 1 else { return }
        try? await Task.sleep(for: NewsStripRules.interval)
        guard !Task.isCancelled else { return }
        withAnimation(.easeInOut(duration: 0.35)) {
            index = NewsStripRules.next(after: index, of: headlines.count)
        }
    }

    /// The article, as «Новини» opens it.
    private func open(_ item: NewsItem) {
        if let link = item.link { openURL(link) }
    }

    /// By hand, and without animation: the clock is the only thing that
    /// slides a headline in. The new one is said, as VoiceOver's focus stays
    /// on the button and the words beside it changed.
    private func showNext() {
        index = NewsStripRules.next(after: index, of: headlines.count)
        if voiceOver, let item = current {
            AccessibilityNotification.Announcement(item.title).post()
        }
    }

    private func headline(_ item: NewsItem) -> some View {
        Button {
            open(item)
        } label: {
            HStack(spacing: 10) {
                Image(systemName: DashboardBlock.news.icon)
                    .font(.subheadline)
                    .foregroundStyle(Palette.accent)
                    .accessibilityHidden(true)
                Text(item.title)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(Color.primary)
                    // One line, as the owner asked; a few at the
                    // accessibility sizes, where one line of large text is a
                    // word or two and the headline would be lost to its «…».
                    .lineLimit(typeSize.isAccessibilitySize ? 4 : 1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    // A new identity per headline, so the clock's turn slides
                    // the next one in. Only the clock animates it, and the
                    // clock runs only without Reduce Motion.
                    .id(item.id)
                    .transition(.push(from: .bottom))
            }
            .frame(minHeight: 44)
            .clipped()
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(A11y.sentence([DashboardBlock.news.label, item.title, item.source,
                                           BgDate.dayMonth(item.publishedAt)]))
        .accessibilityAddTraits(.isLink)
        .accessibilityHint("Отваря статията в браузър")
        // A stable name to say: the headline changes, «Новини» does not.
        .accessibilityInputLabels(A11y.spokenNames(DashboardBlock.news.label, item.title, "News"))
    }

    /// A glyph to the eye and «Следваща новина» to VoiceOver, its words
    /// kept in the label rather than added beside it. 44pt, inside the label,
    /// where a plain button takes its taps.
    private var nextButton: some View {
        Button(action: showNext) {
            Label(NewsStripWords.next, systemImage: "chevron.forward")
                .labelStyle(.iconOnly)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Palette.accent)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityInputLabels(A11y.Spoken.nextNews)
    }
}

enum NewsStripWords {
    static let next = "Следваща новина"
}
