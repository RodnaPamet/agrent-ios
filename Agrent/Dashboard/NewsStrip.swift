import SwiftUI

/// The rules of «Начало»'s news strip (#715), apart from the view so they
/// are tests rather than screens.
enum NewsStripRules {
    /// The newest ten of the feed. A strip is news, not an archive.
    static let count = 10

    /// How fast the tape runs, in points a second: slow enough to read a
    /// headline as it passes and to tap it on the way.
    static let speed: Double = 38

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

    /// How far the tape has run after `elapsed` seconds, within one turn of
    /// all the headlines (`turn` points wide): the tape is drawn more than
    /// once in a row, so starting again at 0 shows the same picture.
    static func offset(elapsed: TimeInterval, turn: CGFloat) -> CGFloat {
        guard turn > 0, elapsed > 0 else { return 0 }
        return CGFloat((elapsed * speed).truncatingRemainder(dividingBy: Double(turn)))
    }

    /// How many turns side by side cover the strip with one to spare, so
    /// the tape never shows a gap however short its headlines are.
    static func copies(turn: CGFloat, strip: CGFloat) -> Int {
        guard turn > 0, strip.isFinite else { return 1 }
        return min(maxCopies, max(2, Int((strip / turn).rounded(.up)) + 1))
    }

    /// Never more turns than this, whatever was measured: a phone's width is
    /// a few headlines, and a measure gone wrong must not draw without end.
    static let maxCopies = 8
}

/// The person's «Новини» feed in one line at the top of «Начало» (#715): a
/// tape running right to left, one headline after another with « * »
/// between them, each one opening its article as «Новини» opens it (owner,
/// 2026-12-03, instead of one headline at a time).
///
/// Standing still (Reduce Motion, VoiceOver) it is two controls side by
/// side: the newest headline, which opens, and «Следваща новина», which
/// moves on. Not one control with a gesture for the second: a swipe on a
/// row is what scrolls «Начало», and Switch Control and Voice Control reach
/// a button where they could not reach a swipe.
struct NewsStrip: View {
    let headlines: [NewsItem]

    @State private var index = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Environment(\.accessibilitySwitchControlEnabled) private var switchControl
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.openURL) private var openURL

    private var rotates: Bool {
        #if DEBUG
        // XCUITest waits for the app to go idle before every step, and a
        // tape never does: every A11yShots capture timed out on «Начало»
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
                NewsTape(headlines: headlines, open: open)
            } else if let item = current {
                HStack(spacing: 4) {
                    headline(item)
                    if headlines.count > 1 { nextButton }
                }
            }
        }
        .padding(.leading, 12)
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
                NewsGlyph()
                Text(item.title)
                    .font(.subheadline.weight(.medium))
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
                .foregroundStyle(Palette.accent)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityInputLabels(A11y.Spoken.nextNews)
    }
}

/// The tape: every headline in a row with « * » between them, run right to
/// left at `NewsStripRules.speed`.
///
/// ONE LONG ANIMATION, NOT A FRAME CLOCK. The first version redrew the tape
/// from a frame-by-frame timeline sixty times a second: SwiftUI rebuilt the row each
/// frame on the home screen for as long as it was open. A linear animation
/// repeated for ever is drawn by Core Animation and costs SwiftUI one body
/// per turn.
///
/// HENCE ONE TAP FOR THE WHOLE TAPE. SwiftUI hit-tests a view where its
/// animation ENDS, not where it is drawn, so a button per headline would
/// take the taps meant for another. The tape's position is a function of the
/// clock (`NewsStripRules.offset`, the same arithmetic the animation runs),
/// so a tap works out which headline is under the finger now.
private struct NewsTape: View {
    let headlines: [NewsItem]
    let open: (NewsItem) -> Void

    /// One turn of the tape: every headline and the separator after each.
    @State private var turn: CGFloat = 0
    /// The width the tape runs across.
    @State private var strip: CGFloat = 0
    /// How far the tape has run — its animation's target.
    @State private var shift: CGFloat = 0
    /// When the current turn started, to find what a tap lands on.
    @State private var start = Date()
    /// Where each headline sits on one turn, by id.
    @State private var spans: [String: ClosedRange<CGFloat>] = [:]
    @Environment(\.scenePhase) private var scenePhase

    private struct Roll: Equatable {
        let turn: CGFloat
        let ids: [String]
        let active: Bool
    }

    var body: some View {
        #if DEBUG
        let _ = NewsTapeRenders.count += 1
        #endif
        HStack(spacing: 10) {
            NewsGlyph()
            // THE WINDOW IS MEASURED ON NOTHING THE TAPE CAN WIDEN (2026-12-04).
            // It used to be measured on a `.frame(maxWidth: .infinity)` around
            // the row of turns — and a frame like that takes its CHILD's width
            // when the child is wider. One more turn widened the "window",
            // which asked for another turn: an endless layout loop, about 25
            // renders a second with `strip` growing by one turn each time, that
            // froze the owner's iPhone (iOS 27, watchdog 0x8BADF00D). The
            // simulator never ran it — the tape stands still under the UI-test
            // seam. A clear rectangle takes its width from the row alone, and
            // the turns ride in an overlay, which cannot size it.
            Color.clear
                .frame(maxWidth: .infinity, minHeight: 44)
                .overlay(alignment: .leading) {
                    HStack(spacing: 0) {
                        ForEach(0..<NewsStripRules.copies(turn: turn, strip: strip), id: \.self) { copy in
                            run(measured: copy == 0)
                        }
                    }
                    .fixedSize()
                    .offset(x: -shift)
                }
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width in
                    if abs(width - strip) >= 1 { strip = width }
                }
                .clipped()
                .contentShape(Rectangle())
                .onTapGesture { location in tapped(at: location.x) }
        }
        .frame(minHeight: 44)
        // A new feed, a new measure, or a return to the app starts the tape
        // again from its first, newest headline.
        .task(id: Roll(turn: turn, ids: headlines.map(\.id), active: scenePhase == .active)) {
            await roll()
        }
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

    /// One turn: the headlines, each measured on the first copy so a tap can
    /// be placed, and « * » after each.
    private func run(measured: Bool) -> some View {
        HStack(spacing: 0) {
            ForEach(headlines) { item in
                Text(item.title)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(Color.primary)
                    .lineLimit(1)
                    .fixedSize()
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(newsTapeTurn)) } action: { frame in
                        if measured { spans[item.id] = frame.minX...frame.maxX }
                    }
                Text(NewsStripRules.separator)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(Palette.secondaryText)
                    .fixedSize()
            }
        }
        .frame(minHeight: 44)
        .coordinateSpace(.named(newsTapeTurn))
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width in
            if measured { turn = width }
        }
        .accessibilityHidden(true)
    }

    /// Start the turn again from 0, then run it for ever. The pause lets the
    /// tape be drawn at 0 first: set in one go, SwiftUI would animate from
    /// wherever the last turn's target left it — to the same place.
    private func roll() async {
        var still = Transaction()
        still.disablesAnimations = true
        withTransaction(still) { shift = 0 }
        guard turn > 0, scenePhase == .active else { return }
        try? await Task.sleep(for: .milliseconds(50))
        guard !Task.isCancelled else { return }
        start = .now
        withAnimation(.linear(duration: Double(turn) / NewsStripRules.speed).repeatForever(autoreverses: false)) {
            shift = turn
        }
    }

    /// The headline under the finger: where the tape is now, plus where the
    /// finger is along the strip, on one turn. A tap on « * » opens nothing.
    private func tapped(at x: CGFloat) {
        let along = NewsStripRules.offset(elapsed: Date.now.timeIntervalSince(start), turn: turn) + x
        let onTurn = turn > 0 ? along.truncatingRemainder(dividingBy: turn) : along
        if let item = headlines.first(where: { spans[$0.id]?.contains(onTurn) == true }) {
            open(item)
        }
    }
}

/// The coordinate space of one turn of the tape, where headlines are
/// measured: a constant outside the view, as a geometry reader's transform
/// runs off the main actor.
private let newsTapeTurn = "news-tape-turn"

/// «Новини»'s glyph at the strip's start, which names the strip.
private struct NewsGlyph: View {
    var body: some View {
        Image(systemName: DashboardBlock.news.icon)
            .font(.subheadline)
            .foregroundStyle(Palette.accent)
            .accessibilityHidden(true)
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
}

#if DEBUG
/// How many times the tape's body ran: the layout-loop test's measure
/// (`NewsTapeLayoutTests`). Debug builds only.
@MainActor
enum NewsTapeRenders {
    static var count = 0
}
#endif
