import SwiftUI
import UIKit

/// Whether a finger is reading the chart (`ChartScrub`): it must not be slid
/// away from under it.
@MainActor
final class ChartHold {
    var isHeld = false
}

/// Keeps a slid chart's place: it opens at now, and slid either way it goes
/// back there by itself (owner, 2026-12-31: «the curve needs to go back to the
/// current state after 5 seconds»).
///
/// The scroll view's own UIKit view is asked, because the seconds count from
/// when the finger LETS GO. SwiftUI says where a scroll view is on iOS 17, not
/// whether somebody still holds it, and a curve held still to be looked at
/// would have slid away.
struct SlideHome: UIViewRepresentable {
    /// Where now is, from the left. nil: at the far end.
    let home: CGFloat?
    let hold: ChartHold

    static let rest: TimeInterval = 5

    /// The place, kept inside what can be slid.
    static func offset(home: CGFloat?, content: CGFloat, viewport: CGFloat) -> CGFloat {
        let furthest = max(content - viewport, 0)
        return min(max(home ?? furthest, 0), furthest)
    }

    func makeUIView(context: Context) -> Watcher { Watcher(hold: hold) }

    func updateUIView(_ view: Watcher, context: Context) {
        view.home = home
        view.settle()
    }

    static func dismantleUIView(_ view: Watcher, coordinator: ()) { view.stop() }

    @MainActor
    final class Watcher: UIView {
        var home: CGFloat?
        private let hold: ChartHold
        private weak var scroll: UIScrollView?
        private var watching: [NSKeyValueObservation] = []
        /// Runs while the chart is away from now.
        private var wayBack: Task<Void, Never>?
        private var touched = Date.distantPast

        init(hold: ChartHold) {
            self.hold = hold
            super.init(frame: .zero)
            isUserInteractionEnabled = false
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            stop()
            guard window != nil else { return }
            var parent = superview
            while let view = parent, !(view is UIScrollView) { parent = view.superview }
            guard let scroll = parent as? UIScrollView else { return }
            self.scroll = scroll
            watching = [
                scroll.observe(\.contentOffset) { [weak self] _, _ in MainActor.assumeIsolated { self?.moved() } },
                scroll.observe(\.contentSize) { [weak self] _, _ in MainActor.assumeIsolated { self?.settle() } },
            ]
            settle()
        }

        func stop() {
            wayBack?.cancel()
            wayBack = nil
            watching = []
            scroll = nil
        }

        private var isBusy: Bool {
            guard let scroll else { return false }
            return scroll.isTracking || scroll.isDragging || scroll.isDecelerating || hold.isHeld
        }

        /// At now, unless the person has slid it somewhere.
        func settle() {
            guard wayBack == nil, let scroll, scroll.contentSize.width > 0, scroll.bounds.width > 0 else { return }
            let x = place(in: scroll)
            if abs(scroll.contentOffset.x - x) > 0.5 { scroll.contentOffset.x = x }
        }

        private func place(in scroll: UIScrollView) -> CGFloat {
            SlideHome.offset(home: home, content: scroll.contentSize.width, viewport: scroll.bounds.width)
        }

        private func moved() {
            guard isBusy else { return }
            touched = Date()
            guard wayBack == nil else { return }
            wayBack = Task { [weak self] in
                while !Task.isCancelled {
                    try? await Task.sleep(for: .milliseconds(200))
                    guard let self, !Task.isCancelled else { return }
                    if self.isBusy { self.touched = Date() }
                    if Date().timeIntervalSince(self.touched) >= SlideHome.rest { return self.goBack() }
                }
            }
        }

        private func goBack() {
            wayBack = nil
            guard let scroll else { return }
            scroll.setContentOffset(CGPoint(x: place(in: scroll), y: scroll.contentOffset.y),
                                    animated: !UIAccessibility.isReduceMotionEnabled)
        }
    }
}
