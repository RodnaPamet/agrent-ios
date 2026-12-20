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
/// own icon is a clear placeholder of an icon's size, so its label sits where
/// every other label does; the ring is drawn over the icon's place, raised
/// above the bar, and touches pass through it.
///
/// ── Its size (owner, 2026-12-20) ──
///
/// «make sure the word beneath the ring is readable and that the ring does
/// not go out of the row bounds by more than 1/3 of the circle»: the ring ends
/// just above «Дом», and is no larger than lets at most a third of it rise
/// above the bar (`HomeRingGeometry`).
enum HomeRing {
    /// The tab item's icon: clear, an icon's size, so the label below it sits
    /// on the same line as the others'.
    static let placeholder: UIImage = UIGraphicsImageRenderer(size: CGSize(width: 28, height: 28))
        .image { _ in }
        .withRenderingMode(.alwaysOriginal)
}

/// The ring's size from where the bar and the label are.
enum HomeRingGeometry {
    /// Large enough to read a logo, small enough to stay a bar button.
    static let maxDiameter: CGFloat = 56
    /// Between the ring and the top of «Дом».
    static let labelGap: CGFloat = 2

    /// The largest ring that ends `labelGap` above the label with at most a
    /// third of itself above the bar's top edge: with `inside` points between
    /// the bar's top and that line, a ring of 1.5 × `inside` has exactly half
    /// of `inside` — a third of itself — above the bar. Zero when the label is
    /// not below the bar's top, which is no layout to draw on.
    static func diameter(barTop: CGFloat, labelTop: CGFloat) -> CGFloat {
        let inside = labelTop - labelGap - barTop
        guard inside > 0 else { return 0 }
        return min(maxDiameter, (inside * 1.5).rounded(.down))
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
            let barTop = item.convert(item.bounds, to: tabBar).minY
            let labelTop = label.convert(label.bounds, to: tabBar).minY
            let diameter = HomeRingGeometry.diameter(barTop: barTop, labelTop: labelTop)
            guard diameter > 0 else { return false }
            let ring = host ?? HomeRingHost()
            ring.pin(over: label, diameter: diameter, in: tabBar)
            host = ring
            return true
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

    /// Over `label`, `diameter` across, its bottom `labelGap` above the
    /// label's top, in the bar's superview just above the bar — out of reach
    /// of the bar's glass. Re-pinned only when something changed.
    func pin(over label: UIView, diameter: CGFloat, in tabBar: UITabBar) {
        let parent = tabBar.superview ?? tabBar
        let placed = superview === parent && self.tabBar === tabBar
            && (parent === tabBar || parent.subviews.firstIndex(of: self).map { $0 > (parent.subviews.firstIndex(of: tabBar) ?? 0) } == true)
        guard label !== self.label || diameter != self.diameter || !placed else { return }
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
            bottomAnchor.constraint(equalTo: label.topAnchor, constant: -HomeRingGeometry.labelGap),
            widthAnchor.constraint(equalToConstant: diameter),
            heightAnchor.constraint(equalToConstant: diameter),
        ]
        NSLayoutConstraint.activate(pins)
        self.label = label
        self.diameter = diameter
    }

    /// Shown exactly when the bar is: a ring over a hidden bar would float on
    /// the full-screen map.
    private func follow(_ bar: UITabBar) {
        isHidden = bar.isHidden
        alpha = bar.alpha
    }
}
