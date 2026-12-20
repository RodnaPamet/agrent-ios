import Observation
import SwiftUI
import UIKit

/// The gold «Дом» button in the middle of the bar (owner, 2026-12-20, #802):
/// a polished gold ring round the farm's logo — the Agrent mark until the farm
/// uploads one — over the system tab bar's middle item.
///
/// ── Over the system bar, not instead of it ──
///
/// The bar stays the system's: its item under the ring takes the tap, so the
/// selection, a re-tap popping to the root, the press that iOS 27 drops and
/// `TabBarPressObserver` finishes, the seed burst, VoiceOver's «Дом» and
/// every A11yShots step that drives `tabBars` all keep working. The item's
/// own icon is a clear placeholder of an icon's size and its title is drawn
/// clear, so the item keeps every other item's layout; the ring is drawn over
/// that icon-and-word block, centred on it, and touches pass through it.
///
/// ── Its size and place (owner, 2026-12-20, then 2026-12-21) ──
///
/// First the ring sat above a readable «Дом», rising at most a third of itself
/// out of the bar. Then: «remove the 'дом' from beneath the golden ring … and
/// align the ring with the rest of the buttons» — so no word shows, and the
/// ring is centred on the row with the other buttons (`HomeRingGeometry`).
enum HomeRing {
    /// The tab item's icon: clear, an icon's size, so the label below it sits
    /// on the same line as the others'.
    static let placeholder: UIImage = UIGraphicsImageRenderer(size: CGSize(width: 28, height: 28))
        .image { _ in }
        .withRenderingMode(.alwaysOriginal)
}

/// The ring's size and place from the item's own icon-and-word block.
///
/// ── Without «Дом» under it (owner, 2026-12-21) ──
///
/// «remove the 'дом' from beneath the golden ring … and align the ring with
/// the rest of the buttons». The word stays the item's name — VoiceOver,
/// Voice Control and every test that presses «Дом» still find it — but is
/// drawn in a clear colour, so the item keeps the other items' layout. The
/// ring is centred where the other items' icon-and-word blocks are centred,
/// and is about that block's height: it lines up with the row instead of
/// rising out of it.
enum HomeRingGeometry {
    /// Large enough to read a logo, small enough to stay a bar button.
    static let maxDiameter: CGFloat = 56
    /// How much larger than the icon-and-word block the ring is drawn.
    static let margin: CGFloat = 8

    /// The ring's diameter and its centre's height above the word's bottom,
    /// from the top of the item's icon and the bottom of its word. Nil when
    /// the two are not in that order, which is no layout to draw on.
    static func placement(iconTop: CGFloat, labelBottom: CGFloat) -> (diameter: CGFloat, aboveLabelBottom: CGFloat)? {
        let block = labelBottom - iconTop
        guard block > 0 else { return nil }
        return (min(maxDiameter, (block + margin).rounded(.down)), block / 2)
    }
}

/// Whether the button is held down, from `TabBarPressObserver`, which sees
/// the touch the bar takes: the ring sinks while it is.
@Observable
@MainActor
final class HomeRingPress {
    static let shared = HomeRingPress()
    var down = false
    private init() {}
}

/// The ring and what is in it.
struct HomeRingFace: View {
    var logos = FarmLogoStore.shared
    var press = HomeRingPress.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { geo in
            let d = min(geo.size.width, geo.size.height)
            let band = d * 0.11
            ZStack {
                Circle().fill(AngularGradient(colors: Palette.HomeRing.gold, center: .center))
                Circle().strokeBorder(Palette.HomeRing.highlight, lineWidth: 1)
                Circle()
                    .inset(by: band)
                    .fill(Palette.HomeRing.face)
                logo
                    .resizable()
                    .scaledToFill()
                    .frame(width: d - band * 2 - 2, height: d - band * 2 - 2)
                    .clipShape(Circle())
                Circle()
                    .inset(by: band)
                    .strokeBorder(Palette.HomeRing.faceEdge, lineWidth: 1)
            }
            .frame(width: d, height: d)
            .overlay(Circle().strokeBorder(Palette.HomeRing.rim, lineWidth: 1))
            .shadow(color: Palette.HomeRing.shadow, radius: press.down ? 1.5 : 4, y: press.down ? 1 : 3)
            .scaleEffect(press.down && !reduceMotion ? 0.95 : 1)
            .offset(y: press.down && !reduceMotion ? 1.5 : 0)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.09), value: press.down)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private var logo: Image {
        logos.image.map { Image(uiImage: $0) } ?? Image("AgrentMark")
    }
}

/// Puts the ring over «Дом»'s item on the tab bar the tabs are in, and keeps
/// it there as the bar changes — `MainTabView` passes the bar, so a new
/// arrangement re-pins it.
///
/// ── Above the bar, not in it (owner, 2026-12-20) ──
///
/// The ring was a subview of the bar, and on a press the bar's Liquid Glass
/// lens — which swells over the pressed item and past the bar's top — drew
/// over it, so the gold went dark under the finger («the home button gets
/// darkened by the Liquid Glass on click»). It is now the bar's SIBLING, just
/// above it, so nothing the bar draws can cover it. It still follows the bar:
/// pinned to «Дом»'s label, and hidden whenever the bar is (the full-screen
/// map), read from the bar itself.
struct HomeRingInstaller: UIViewRepresentable {
    let bar: [AppSurface]

    func makeUIView(context: Context) -> Anchor {
        let anchor = Anchor()
        anchor.isUserInteractionEnabled = false
        anchor.isAccessibilityElement = false
        return anchor
    }

    func updateUIView(_ anchor: Anchor, context: Context) {
        anchor.bar = bar
        anchor.attachSoon()
    }

    final class Anchor: UIView {
        var bar: [AppSurface] = []
        private var host: HomeRingHost?
        private var attempt: Task<Void, Never>?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            attachSoon()
        }

        /// On the next turns of the run loop, until the bar has laid out its
        /// items — they are not there when SwiftUI first builds the tabs.
        func attachSoon() {
            attempt?.cancel()
            attempt = Task { @MainActor [weak self] in
                for _ in 0..<40 {
                    guard let self, !Task.isCancelled else { return }
                    if self.attach() { return }
                    try? await Task.sleep(for: .milliseconds(150))
                }
            }
        }

        /// True once the ring is on «Дом»'s item, or there is no «Дом» to put
        /// it on (a mechanisator has no bar).
        private func attach() -> Bool {
            guard bar.contains(AppSurface.start) else {
                host?.removeFromSuperview()
                host = nil
                return true
            }
            guard let window, let tabBar = Self.tabBar(in: window),
                  let label = Self.label(AppSurface.start.label, in: tabBar),
                  let item = Self.item(holding: label, among: bar.count) else { return false }
            let labelFrame = label.convert(label.bounds, to: tabBar)
            let iconTop = Self.iconTop(in: item, above: labelFrame, of: tabBar) ?? labelFrame.minY - 30
            guard let place = HomeRingGeometry.placement(iconTop: iconTop, labelBottom: labelFrame.maxY) else { return false }
            Self.hideTitle(of: AppSurface.start.label, in: tabBar)
            let ring = host ?? HomeRingHost()
            ring.pin(over: label, diameter: place.diameter, centreAboveLabelBottom: place.aboveLabelBottom, in: tabBar)
            host = ring
            return true
        }

        /// The top of the item's icon: the highest image in the item above
        /// its word.
        private static func iconTop(in item: UIView, above label: CGRect, of tabBar: UITabBar) -> CGFloat? {
            var top: CGFloat?
            var queue = [item]
            while let view = queue.popLast() {
                if view is UIImageView, !view.isHidden {
                    let frame = view.convert(view.bounds, to: tabBar)
                    if frame.height > 0, frame.maxY <= label.minY + 2 { top = min(top ?? frame.minY, frame.minY) }
                }
                queue.append(contentsOf: view.subviews)
            }
            return top
        }

        /// «Дом» stays the item's title — its accessible name — drawn in a
        /// clear colour on every state, so the item keeps its place and its
        /// name while the ring stands alone (owner, 2026-12-21).
        private static func hideTitle(of title: String, in tabBar: UITabBar) {
            guard let item = tabBar.items?.first(where: { $0.title == title }) else { return }
            let appearance = UITabBarAppearance(barAppearance: tabBar.standardAppearance)
            for layout in [appearance.stackedLayoutAppearance, appearance.inlineLayoutAppearance,
                           appearance.compactInlineLayoutAppearance] {
                for state in [layout.normal, layout.selected, layout.focused, layout.disabled] {
                    state.titleTextAttributes[.foregroundColor] = UIColor.clear
                }
            }
            item.standardAppearance = appearance
            item.scrollEdgeAppearance = appearance
        }

        private static func tabBar(in view: UIView) -> UITabBar? {
            if let bar = view as? UITabBar, !bar.isHidden { return bar }
            for sub in view.subviews {
                if let found = tabBar(in: sub) { return found }
            }
            return nil
        }

        /// The visible label that says `text`. The bar may draw a label twice
        /// (the selected copy in its lens); both are in the same place.
        private static func label(_ text: String, in view: UIView) -> UILabel? {
            if let label = view as? UILabel, label.text == text, !label.isHidden, label.alpha > 0.01,
               label.bounds.height > 0 {
                return label
            }
            for sub in view.subviews where !sub.isHidden {
                if let found = label(text, in: sub) { return found }
            }
            return nil
        }

        /// The bar item `label` is in: its first ancestor that is one of
        /// exactly as many of its kind, side by side, as the bar has tabs —
        /// the rule `TabBarPressObserver.iconIndex` reads the bar by.
        private static func item(holding label: UIView, among count: Int) -> UIView? {
            var candidate: UIView? = label.superview
            while let current = candidate, !(current is UITabBar) {
                let row = current.superview?.subviews.filter { type(of: $0) == type(of: current) && !$0.isHidden } ?? []
                if row.count == count, count > 1 { return current }
                candidate = current.superview
            }
            return nil
        }
    }
}

/// The ring's view on the tab bar: a hosted `HomeRingFace`, centred over the
/// label and ending just above it.
final class HomeRingHost: UIView {
    private let hosting = UIHostingController(rootView: HomeRingFace())
    private var pins: [NSLayoutConstraint] = []
    private weak var label: UIView?
    private var diameter: CGFloat = 0

    init() {
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        accessibilityElementsHidden = true
        translatesAutoresizingMaskIntoConstraints = false
        hosting.view.backgroundColor = .clear
        hosting.view.isUserInteractionEnabled = false
        hosting.view.translatesAutoresizingMaskIntoConstraints = false
        addSubview(hosting.view)
        NSLayoutConstraint.activate([
            hosting.view.leadingAnchor.constraint(equalTo: leadingAnchor),
            hosting.view.trailingAnchor.constraint(equalTo: trailingAnchor),
            hosting.view.topAnchor.constraint(equalTo: topAnchor),
            hosting.view.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not from a storyboard") }

    /// What the ring's visibility follows: the bar's own.
    private var watching: [NSKeyValueObservation] = []
    private weak var tabBar: UITabBar?

    private var centre: CGFloat = 0

    /// Over the item whose (clear) title is `label`, `diameter` across, its
    /// centre `centreAboveLabelBottom` above the title's bottom — the middle
    /// of the item's icon-and-word block — in the bar's superview just above
    /// the bar, out of reach of the bar's glass. Re-pinned only when
    /// something changed.
    func pin(over label: UIView, diameter: CGFloat, centreAboveLabelBottom: CGFloat, in tabBar: UITabBar) {
        let parent = tabBar.superview ?? tabBar
        let placed = superview === parent && self.tabBar === tabBar
            && (parent === tabBar || parent.subviews.firstIndex(of: self).map { $0 > (parent.subviews.firstIndex(of: tabBar) ?? 0) } == true)
        guard label !== self.label || diameter != self.diameter || centre != centreAboveLabelBottom || !placed else { return }
        NSLayoutConstraint.deactivate(pins)
        if superview !== parent {
            removeFromSuperview()
        }
        if parent === tabBar {
            tabBar.addSubview(self)
        } else {
            parent.insertSubview(self, aboveSubview: tabBar)
        }
        if self.tabBar !== tabBar {
            self.tabBar = tabBar
            watching = [
                tabBar.observe(\.isHidden, options: [.initial, .new]) { [weak self] bar, _ in
                    MainActor.assumeIsolated { self?.follow(bar) }
                },
                tabBar.observe(\.alpha, options: [.new]) { [weak self] bar, _ in
                    MainActor.assumeIsolated { self?.follow(bar) }
                },
            ]
        }
        follow(tabBar)
        pins = [
            centerXAnchor.constraint(equalTo: label.centerXAnchor),
            centerYAnchor.constraint(equalTo: label.bottomAnchor, constant: -centreAboveLabelBottom),
            widthAnchor.constraint(equalToConstant: diameter),
            heightAnchor.constraint(equalToConstant: diameter),
        ]
        NSLayoutConstraint.activate(pins)
        self.label = label
        self.diameter = diameter
        self.centre = centreAboveLabelBottom
    }

    /// Shown exactly when the bar is: a ring over a hidden bar would float on
    /// the full-screen map.
    private func follow(_ bar: UITabBar) {
        isHidden = bar.isHidden
        alpha = bar.alpha
    }
}
