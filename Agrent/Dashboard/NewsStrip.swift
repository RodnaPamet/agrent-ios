import SwiftUI

/// The rules of «Дом»'s news strip (#715), apart from the view so they
/// are tests rather than screens.
enum NewsStripRules {
    /// The newest ten of the feed. A strip is news, not an archive.
    static let count = 10

    /// How fast the tape runs, in points a second: slow enough to read a
    /// headline as it passes and to tap it on the way (owner, 2026-12-04:
    /// 38 was "a bit too quick").
    static let speed: Double = 26

    /// Between two headlines on the tape (owner, 2026-12-03): a space, a
    /// star, a space.
    static let separator = " * "

    /// THE OWNER'S RULE (2026-12-03): the strip moves by itself only while
    /// neither Reduce Motion nor VoiceOver is on.
    ///
    /// Reduce Motion asks for no movement the person did not start. And
    /// under VoiceOver a headline that moves while it is being read is one
    /// that cannot be read. Switch Control too (2026-12-03, with the tape):
    /// it steps through buttons one at a time, and a button that has moved
    /// on by the time the scan reaches it cannot be chosen. Any of the three,
    /// and the newest headline stands still, with «Следваща новина» beside
    /// it, which moves on only when pressed.
    static func rotates(reduceMotion: Bool, voiceOver: Bool, switchControl: Bool = false) -> Bool {
        !reduceMotion && !voiceOver && !switchControl
    }

    /// The headlines the strip shows: newest first, then the feed's own
    /// order among equal times.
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

    /// How many turns side by side cover the strip with one to spare, so
    /// the tape never shows a gap however short its headlines are.
    static func copies(turn: CGFloat, strip: CGFloat) -> Int {
        guard turn > 0, strip.isFinite else { return 1 }
        return min(maxCopies, max(2, Int((strip / turn).rounded(.up)) + 1))
    }

    /// A position on the tape brought back inside one turn, either way: the
    /// tape is drawn more than once in a row, so `x` and `x ± turn` show the
    /// same picture, and the position never runs off either end.
    static func wrapped(_ x: CGFloat, turn: CGFloat) -> CGFloat {
        guard turn > 0, x.isFinite else { return 0 }
        let r = x.truncatingRemainder(dividingBy: turn)
        return r < 0 ? r + turn : r
    }

    /// Never more turns than this, whatever was measured: a phone's width is
    /// a few headlines, and a measure gone wrong must not draw without end.
    static let maxCopies = 8
}

/// The person's «Новини» feed in one line at the top of «Дом» (#715): a
/// tape running right to left, one headline after another with « * »
/// between them, each one opening its article as «Новини» opens it (owner,
/// 2026-12-03, instead of one headline at a time).
///
/// Standing still (Reduce Motion, VoiceOver) it is two controls side by
/// side: the newest headline, which opens, and «Следваща новина», which
/// moves on. Not one control with a gesture for the second: a swipe on a
/// row is what scrolls «Дом», and Switch Control and Voice Control reach
/// a button where they could not reach a swipe.
struct NewsStrip: View {
    let headlines: [NewsItem]
    /// What the glyph at the strip's start opens: the person's news topics
    /// (owner, 2026-12-06, #732). nil leaves the glyph a picture.
    var openTopics: (() -> Void)? = nil

    @State private var index = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Environment(\.accessibilitySwitchControlEnabled) private var switchControl
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.openURL) private var openURL

    private var rotates: Bool {
        #if DEBUG
        // XCUITest waits for the app to go idle before every step, and a
        // tape never does: every A11yShots capture timed out on «Дом»
        // with it running. Under the seam the strip stands still.
        if UITestSeam.isActive { return false }
        #endif
        return NewsStripRules.rotates(reduceMotion: reduceMotion, voiceOver: voiceOver, switchControl: switchControl)
    }

    /// `index` against the list as it is NOW: a refresh can bring fewer.
    private var current: NewsItem? {
        headlines.isEmpty ? nil : headlines[index % headlines.count]
    }

    var body: some View {
        Group {
            if rotates {
                HStack(spacing: 6) {
                    NewsGlyph(openTopics: openTopics)
                    NewsTape(headlines: headlines, open: open)
                }
            } else {
                // A final `else`, so the Group is never empty and the
                // `onChange`s below always have a view (#428). The caller
                // shows the strip only with headlines, so `current` is there.
                HStack(spacing: 4) {
                    NewsGlyph(openTopics: openTopics)
                    if let item = current { headline(item) }
                    if headlines.count > 1 { nextButton }
                }
            }
        }
        .padding(.leading, openTopics == nil ? 12 : 2)
        .padding(.vertical, 2)
        .background(Palette.Surface.card, in: RoundedRectangle(cornerRadius: 12))
        // The tape runs under the strip's edge, never over the blocks around
        // it: the List draws outside a row's own bounds.
        .clipShape(RoundedRectangle(cornerRadius: 12))
        // Standing still means the NEWEST headline (owner, 2026-12-03): back
        // to the first when Reduce Motion or VoiceOver comes on mid-session,
        // and when a refresh brings a newer one while the strip stands still.
        .onChange(of: rotates) { _, now in
            if !now { index = 0 }
        }
        .onChange(of: headlines.first?.id) {
            if !rotates { index = 0 }
        }
    }

    /// The article, as «Новини» opens it.
    private func open(_ item: NewsItem) {
        if let link = item.link { openURL(link) }
    }

    /// The new one is said, as VoiceOver's focus stays on the button and the
    /// words beside it changed.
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
                Text(item.title)
                    // A step up from the strip it was (#732): the band at the
                    // top of «Дом» has the room.
                    .font(.body.weight(.medium))
                    .foregroundStyle(Color.primary)
                    // One line, as the owner asked; a few at the
                    // accessibility sizes, where one line of large text is a
                    // word or two and the headline would be lost to its «…».
                    .lineLimit(typeSize.isAccessibilitySize ? 4 : 1)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .newsLink(item)
    }

    /// A glyph to the eye and «Следваща новина» to VoiceOver, its words
    /// kept in the label rather than added beside it. 44pt, inside the label,
    /// where a plain button takes its taps.
    private var nextButton: some View {
        Button(action: showNext) {
            Label(NewsStripWords.next, systemImage: "chevron.forward")
                .labelStyle(.iconOnly)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Palette.Gold.text)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityInputLabels(A11y.Spoken.nextNews)
    }
}

/// The tape (owner, 2026-12-03/04): every headline in a row with « * »
/// between them, rolling right to left. A tap on a headline opens it; a finger
/// held on the tape stops it; dragging scrolls it either way by hand; and once
/// the finger lifts it rolls on from there. The rolling and the touch are
/// UIKit's (`TapeScrollView`): a SwiftUI animation is hit-tested where it ENDS,
/// not where it is drawn, and cannot be held or dragged.
private struct NewsTape: View {
    let headlines: [NewsItem]
    let open: (NewsItem) -> Void

    var body: some View {
        #if DEBUG
        let _ = NewsTapeRenders.count += 1
        #endif
        TapeScroller(headlines: headlines, open: open)
            .frame(maxWidth: .infinity, minHeight: 44)
        // The glyph is beside the tape, outside this element, so its button
        // stays a button of its own (#732).
        // Reached by assistive technology only when none of the three that
        // stop the tape is on (Voice Control, Full Keyboard Access): each
        // headline is an action of the strip.
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(DashboardBlock.news.label)
        .accessibilityActions {
            ForEach(headlines) { item in
                Button(item.title) { open(item) }
            }
        }
    }
}

/// «Новини»'s glyph at the strip's start, which names the strip — and,
/// given `openTopics`, opens the person's topics (owner, 2026-12-06, #732):
/// which news the tape shows is chosen where the tape is.
private struct NewsGlyph: View {
    var openTopics: (() -> Void)? = nil

    var body: some View {
        if let openTopics {
            Button(action: openTopics) {
                glyph
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(NewsStripWords.topics)
            .accessibilityHint(NewsStripWords.topicsHint)
            .accessibilityInputLabels(A11y.spokenNames(NewsStripWords.topics, "Предпочитания", "News topics"))
        } else {
            glyph.accessibilityHidden(true)
        }
    }

    private var glyph: some View {
        Image(systemName: DashboardBlock.news.icon)
            .font(.body)
            .foregroundStyle(Palette.Gold.text)
    }
}

private extension View {
    /// A headline that opens its article: what VoiceOver says, the link
    /// trait, and the names Voice Control answers to.
    func newsLink(_ item: NewsItem) -> some View {
        accessibilityLabel(A11y.sentence([DashboardBlock.news.label, item.title, item.source,
                                          BgDate.dayMonth(item.publishedAt)]))
            .accessibilityAddTraits(.isLink)
            .accessibilityHint("Отваря статията в браузър")
            // A stable name to say: the headline changes, «Новини» does not.
            .accessibilityInputLabels(A11y.spokenNames(DashboardBlock.news.label, item.title, "News"))
    }
}

enum NewsStripWords {
    static let next = "Следваща новина"
    static let topics = "Теми на новините"
    static let topicsHint = "Избор кои новини да се показват"
}

#if DEBUG
/// How many times the tape's body ran: the layout-loop test's measure
/// (`NewsTapeLayoutTests`). Debug builds only.
@MainActor
enum NewsTapeRenders {
    static var count = 0
}
#endif
