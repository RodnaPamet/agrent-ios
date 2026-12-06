import SwiftUI
import UIKit

/// The news tape's SwiftUI face: the UIKit scroll view that rolls it.
struct TapeScroller: UIViewRepresentable {
    let headlines: [NewsItem]
    let open: (NewsItem) -> Void

    func makeUIView(context: Context) -> TapeScrollView {
        TapeScrollView()
    }

    func updateUIView(_ view: TapeScrollView, context: Context) {
        view.onOpen = open
        view.setHeadlines(headlines)
    }

    /// ONE LINE HIGH, whatever is offered (2026-12-06). A scroll view has no
    /// height of its own: in a List row the row sized it, but pinned over
    /// «Начало» in a `safeAreaInset` it was offered the whole screen and
    /// took it — the tape covered «Начало» on the owner's phone. The width
    /// is the offer's; the height is a line of the tape's text, 44 points
    /// at least, so a finger can always hold it.
    func sizeThatFits(_ proposal: ProposedViewSize, uiView: TapeScrollView, context: Context) -> CGSize? {
        CGSize(width: proposal.width ?? uiView.bounds.width, height: Self.height(for: uiView.traitCollection))
    }

    /// A line of the tape's text with room around it, never under 44.
    static func height(for traits: UITraitCollection) -> CGFloat {
        let line = TapeScrollView.font(compatibleWith: traits).lineHeight
        return max(44, (line + 12).rounded(.up))
    }
}

/// The news tape (owner, 2026-12-04): rolls right to left by itself; a
/// finger held on it stops it; dragging scrolls it by hand, either way; a tap
/// on a headline opens that headline; once the finger lifts (and any fling
/// has settled) it rolls on from where it was left.
///
/// A horizontal `UIScrollView`, so the dragging, the fling and the bounce are
/// the system's own, and a VERTICAL swipe that starts on the tape still
/// scrolls «Начало». The roll is a display link nudging the content offset
/// while no finger is down; the headlines are laid out `copies` times in a
/// row so the offset can wrap by one turn (`NewsStripRules.wrapped`) without
/// the picture jumping.
///
/// ONE LAYOUT PER CHANGE. The SwiftUI tape this replaces measured its window
/// on something it widened and re-rendered for ever (#729). Here the window is
/// `bounds.width`, which the tape cannot change, and the turns are laid out
/// only when the headlines, the width or the text size change.
final class TapeScrollView: UIScrollView, UIScrollViewDelegate, UIGestureRecognizerDelegate {
    var onOpen: ((NewsItem) -> Void)?

    private var headlines: [NewsItem] = []
    /// Each headline's span on ONE turn, in content coordinates.
    private(set) var spans: [(item: NewsItem, range: ClosedRange<CGFloat>)] = []
    /// One turn: every headline and the separator after each.
    private(set) var turn: CGFloat = 0
    private var laidOutWidth: CGFloat = -1
    private var link: CADisplayLink?
    private var lastTick: CFTimeInterval = 0
    /// A finger is on the tape — held still, dragging or about to tap. Set by
    /// the press recognizer; internal for its test.
    var fingerDown = false

    init() {
        super.init(frame: .zero)
        showsHorizontalScrollIndicator = false
        showsVerticalScrollIndicator = false
        alwaysBounceVertical = false
        alwaysBounceHorizontal = true
        scrollsToTop = false
        delegate = self
        let tap = UITapGestureRecognizer(target: self, action: #selector(tapped(_:)))
        addGestureRecognizer(tap)
        // Knows when a finger is down, held still included, without taking
        // the touch from the scrolling or the tap.
        let press = UILongPressGestureRecognizer(target: self, action: #selector(pressed(_:)))
        press.minimumPressDuration = 0
        press.cancelsTouchesInView = false
        press.delegate = self
        addGestureRecognizer(press)
        // A new text size is a new turn width: lay out again.
        registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) { (view: TapeScrollView, _: UITraitCollection) in
            view.laidOutWidth = -1
            view.setNeedsLayout()
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    // MARK: - Headlines and layout

    func setHeadlines(_ items: [NewsItem]) {
        guard items.map(\.id) != headlines.map(\.id) else { return }
        headlines = items
        laidOutWidth = -1
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        if bounds.width != laidOutWidth { layOut() }
    }


    /// The body size, a step up from the strip's subheadline (#732): the
    /// tape is the band at the top of «Начало», which has the room.
    static func font(compatibleWith traits: UITraitCollection? = nil) -> UIFont {
        UIFontMetrics(forTextStyle: .body)
            .scaledFont(for: .systemFont(ofSize: 17, weight: .medium), compatibleWith: traits)
    }

    private func label(_ text: String, color: UIColor) -> UILabel {
        let label = UILabel()
        label.text = text
        label.font = Self.font()
        label.textColor = color
        label.numberOfLines = 1
        label.isAccessibilityElement = false
        label.sizeToFit()
        return label
    }

    /// One turn of headlines, repeated across the width with one to spare.
    private func layOut() {
        laidOutWidth = bounds.width
        subviews.filter { $0 is UILabel }.forEach { $0.removeFromSuperview() }
        spans = []
        turn = 0
        guard !headlines.isEmpty, bounds.width > 0 else {
            contentSize = .zero
            return
        }
        let text = UIColor(Palette.Field.text)
        let separator = UIColor(Palette.secondaryText)
        var turnLabels: [UILabel] = []
        for item in headlines {
            let title = label(item.title, color: text)
            spans.append((item, turn...(turn + title.bounds.width)))
            turn += title.bounds.width
            let star = label(NewsStripRules.separator, color: separator)
            turn += star.bounds.width
            turnLabels += [title, star]
        }
        let copies = NewsStripRules.copies(turn: turn, strip: bounds.width)
        for copy in 0..<copies {
            var x = CGFloat(copy) * turn
            for template in turnLabels {
                let placed = label(template.text ?? "", color: template.textColor)
                placed.frame = CGRect(x: x, y: (bounds.height - placed.bounds.height) / 2,
                                      width: placed.bounds.width, height: placed.bounds.height)
                addSubview(placed)
                x += placed.bounds.width
            }
        }
        contentSize = CGSize(width: turn * CGFloat(copies), height: bounds.height)
        contentOffset.x = NewsStripRules.wrapped(contentOffset.x, turn: turn)
    }

    // MARK: - The roll

    override func didMoveToWindow() {
        super.didMoveToWindow()
        link?.invalidate()
        link = nil
        guard window != nil else { return }
        let link = CADisplayLink(target: self, selector: #selector(tick(_:)))
        // A tape needs no more than this, and it is half the battery of 60.
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 15, maximum: 30, preferred: 30)
        link.add(to: .main, forMode: .common)
        self.link = link
        lastTick = 0
    }

    @objc private func tick(_ link: CADisplayLink) {
        let elapsed = lastTick == 0 ? 0 : min(link.timestamp - lastTick, 0.1)
        lastTick = link.timestamp
        advance(by: elapsed)
    }

    /// Roll on by `seconds` — unless a finger is down or a fling is settling.
    /// Internal for its test.
    func advance(by seconds: TimeInterval) {
        guard turn > 0, !fingerDown, !isDragging, !isDecelerating else { return }
        contentOffset.x = NewsStripRules.wrapped(contentOffset.x + CGFloat(seconds * NewsStripRules.speed), turn: turn)
    }

    /// A drag past either end of the turns comes back by one turn, so the
    /// tape scrolls by hand for ever in both directions.
    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        guard turn > 0 else { return }
        let x = contentOffset.x
        if x < 0 || x >= turn { contentOffset.x = NewsStripRules.wrapped(x, turn: turn) }
    }

    // MARK: - Touch

    @objc private func pressed(_ recognizer: UILongPressGestureRecognizer) {
        switch recognizer.state {
        case .began, .changed: fingerDown = true
        default: fingerDown = false
        }
    }

    @objc private func tapped(_ recognizer: UITapGestureRecognizer) {
        guard recognizer.state == .ended else { return }
        if let item = item(atContentX: recognizer.location(in: self).x) { onOpen?(item) }
    }

    /// The headline drawn at `x` in content coordinates; nil on a « * ».
    /// Internal for its test.
    func item(atContentX x: CGFloat) -> NewsItem? {
        let onTurn = NewsStripRules.wrapped(x, turn: turn)
        return spans.first { $0.range.contains(onTurn) }?.item
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                           shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
        true
    }
}
