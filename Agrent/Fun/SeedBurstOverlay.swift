import SwiftUI

/// Draws `SeedBurst.shared`'s burst over the whole app, from the pressed
/// button up. Touches pass through; VoiceOver never meets it.
struct SeedBurstOverlay: View {
    @State private var bursts = SeedBurst.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { geo in
            if let burst = bursts.burst {
                let origin = CGPoint(x: geo.size.width * burst.originX,
                                     y: geo.size.height + geo.safeAreaInsets.bottom - 70)
                TimelineView(.animation) { timeline in
                    let t = timeline.date.timeIntervalSince(burst.started)
                    Canvas { context, _ in
                        context.translateBy(x: origin.x, y: origin.y)
                        if reduceMotion {
                            for i in 0..<12 {
                                if let s = SeedBurstMotion.stillSeed(i, at: t) { draw(burst.crop, s, in: &context) }
                            }
                        } else {
                            drawBubbles(at: t, in: &context)
                            for i in 0..<SeedBurstMotion.seedCount {
                                if let s = SeedBurstMotion.seed(i, at: t) { draw(burst.crop, s, in: &context) }
                            }
                        }
                    }
                    .onChange(of: t > (reduceMotion ? 1.7 : SeedBurstMotion.end)) { _, over in
                        if over { bursts.finish(burst) }
                    }
                }
                .ignoresSafeArea()
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func drawBubbles(at t: TimeInterval, in context: inout GraphicsContext) {
        if let core = SeedBurstMotion.core(at: t) {
            let r = core.radius
            context.fill(Path(ellipseIn: CGRect(x: -r, y: -r - 10, width: r * 2, height: r * 2)),
                         with: .color(SeedPalette.foam.opacity(core.opacity)))
        }
        for b in SeedBurstMotion.bubbles(at: t) {
            let rect = CGRect(x: b.center.x - b.radius, y: b.center.y - b.radius - 10,
                              width: b.radius * 2, height: b.radius * 2)
            context.stroke(Path(ellipseIn: rect), with: .color(SeedPalette.foam.opacity(b.opacity)), lineWidth: 1.5)
            context.fill(Path(ellipseIn: rect.insetBy(dx: b.radius * 0.55, dy: b.radius * 0.55)
                .offsetBy(dx: -b.radius * 0.3, dy: -b.radius * 0.3)),
                         with: .color(.white.opacity(b.opacity * 0.8)))
        }
    }

    private func draw(_ crop: SeedBurst.Crop, _ s: SeedBurstMotion.Seed, in context: inout GraphicsContext) {
        var c = context
        c.opacity = s.opacity
        c.translateBy(x: s.position.x, y: s.position.y)
        c.rotate(by: .radians(s.angle))
        c.scaleBy(x: s.scale, y: s.scale)
        switch crop {
        case .barley:
            // A pale gold grain, pointed at both ends, its crease down the middle.
            let grain = SeedShapes.spindle(width: 6, length: 14)
            c.fill(grain, with: .color(SeedPalette.barley))
            var crease = Path()
            crease.move(to: CGPoint(x: 0, y: -5)); crease.addLine(to: CGPoint(x: 0, y: 5))
            c.stroke(crease, with: .color(SeedPalette.barleyCrease), lineWidth: 0.8)
        case .corn:
            // A yellow kernel: a rounded wedge, paler at its crown.
            c.fill(SeedShapes.kernel(width: 10, height: 11), with: .color(SeedPalette.corn))
            c.fill(Path(ellipseIn: CGRect(x: -3.5, y: -5, width: 7, height: 4)), with: .color(SeedPalette.cornCrown))
        case .sunflower:
            // A dark teardrop with pale stripes along it.
            let seed = SeedShapes.teardrop(width: 6, length: 13)
            c.fill(seed, with: .color(SeedPalette.sunflower))
            for dx in [-1.4, 1.4] as [CGFloat] {
                var stripe = Path()
                stripe.move(to: CGPoint(x: dx, y: -4)); stripe.addLine(to: CGPoint(x: dx * 0.6, y: 5))
                c.stroke(stripe, with: .color(SeedPalette.sunflowerStripe), lineWidth: 0.9)
            }
        }
    }
}

/// The seeds' colours: the crops' own, the same on a dark and a light page.
enum SeedPalette {
    static let barley = Color(hex: 0xD9B65C)
    static let barleyCrease = Color(hex: 0x9C7A2E)
    static let corn = Color(hex: 0xF2B705)
    static let cornCrown = Color(hex: 0xF9E08B)
    static let sunflower = Color(hex: 0x2A2A2A)
    static let sunflowerStripe = Color(hex: 0xD8D8D2)
    static let foam = Color(hex: 0xE8D9A8)
}

/// The seeds' outlines, centred on the origin, long axis vertical.
enum SeedShapes {
    static func spindle(width w: CGFloat, length l: CGFloat) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: 0, y: -l / 2))
        p.addQuadCurve(to: CGPoint(x: 0, y: l / 2), control: CGPoint(x: w, y: 0))
        p.addQuadCurve(to: CGPoint(x: 0, y: -l / 2), control: CGPoint(x: -w, y: 0))
        return p
    }

    static func kernel(width w: CGFloat, height h: CGFloat) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: -w / 2, y: -h / 2 + 2))
        p.addQuadCurve(to: CGPoint(x: w / 2, y: -h / 2 + 2), control: CGPoint(x: 0, y: -h / 2 - 2))
        p.addLine(to: CGPoint(x: w / 5, y: h / 2))
        p.addQuadCurve(to: CGPoint(x: -w / 5, y: h / 2), control: CGPoint(x: 0, y: h / 2 + 1.5))
        p.closeSubpath()
        return p
    }

    static func teardrop(width w: CGFloat, length l: CGFloat) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: 0, y: l / 2))
        p.addQuadCurve(to: CGPoint(x: 0, y: -l / 2), control: CGPoint(x: w * 1.1, y: -l / 6))
        p.addQuadCurve(to: CGPoint(x: 0, y: l / 2), control: CGPoint(x: -w * 1.1, y: -l / 6))
        return p
    }
}
