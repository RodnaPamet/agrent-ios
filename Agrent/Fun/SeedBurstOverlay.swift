import SwiftUI

/// Draws `SeedBurst.shared`'s burst over the whole app, from the pressed
/// button up. Touches pass through; VoiceOver never meets it.
struct SeedBurstOverlay: View {
    @State private var bursts = SeedBurst.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { geo in
            if let scene = bursts.scene {
                let origin = CGPoint(x: geo.size.width * scene.originX,
                                     y: geo.size.height + geo.safeAreaInsets.bottom - 76)
                TimelineView(.animation) { timeline in
                    let now = timeline.date
                    Canvas { context, _ in
                        context.translateBy(x: origin.x, y: origin.y)
                        draw(scene, at: now, in: &context)
                    }
                    .onChange(of: isOver(scene, at: now)) { _, over in
                        if over { bursts.finish(scene) }
                    }
                }
                .ignoresSafeArea()
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func isOver(_ scene: SeedBurst.Scene, at now: Date) -> Bool {
        switch scene {
        case .bubble: false
        case .deflating(_, _, let at): now.timeIntervalSince(at) > SeedBurstMotion.shrinkFor
        case .burst(_, _, let at): now.timeIntervalSince(at) > (reduceMotion ? 1.7 : SeedBurstMotion.burstEnd)
        }
    }

    private func draw(_ scene: SeedBurst.Scene, at now: Date, in context: inout GraphicsContext) {
        switch scene {
        case .bubble(_, let swell, let blownAt, let pulseAt):
            let r = SeedBurstMotion.bubbleRadius(swell: swell, sinceBlown: now.timeIntervalSince(blownAt),
                                                 sincePulse: now.timeIntervalSince(pulseAt), still: reduceMotion)
            drawBubble(radius: r, opacity: 0.55 + 0.35 * swell, in: &context)
            if !reduceMotion {
                for f in SeedBurstMotion.foam(swell: swell, at: now.timeIntervalSince(blownAt), bubbleRadius: r) {
                    let rect = CGRect(x: f.center.x - f.radius, y: f.center.y - f.radius, width: f.radius * 2, height: f.radius * 2)
                    context.stroke(Path(ellipseIn: rect), with: .color(SeedPalette.foam.opacity(f.opacity)), lineWidth: 1.2)
                }
            }
        case .deflating(_, let swell, let at):
            if let r = SeedBurstMotion.shrinkingRadius(swell: swell, since: now.timeIntervalSince(at)) {
                drawBubble(radius: r, opacity: 0.5 * Double(r) / (16 + 30 * swell), in: &context)
            }
        case .burst(_, let crop, let at):
            let since = now.timeIntervalSince(at)
            if reduceMotion {
                for i in 0..<12 { if let s = SeedBurstMotion.stillSeed(i, since: since) { draw(crop, s, in: &context) } }
            } else {
                if let pop = SeedBurstMotion.pop(since: since) {
                    let r = pop.radius
                    context.stroke(Path(ellipseIn: CGRect(x: -r, y: -r - 46, width: r * 2, height: r * 2)),
                                   with: .color(SeedPalette.foam.opacity(pop.opacity)), lineWidth: 3)
                }
                for i in 0..<SeedBurstMotion.seedCount {
                    if let s = SeedBurstMotion.seed(i, since: since) {
                        var c = context
                        c.translateBy(x: 0, y: -46)
                        draw(crop, s, in: &c)
                    }
                }
            }
        }
    }

    /// A soap-film bubble sitting on the button: a pale fill, a rim, a shine.
    private func drawBubble(radius r: CGFloat, opacity: Double, in context: inout GraphicsContext) {
        let rect = CGRect(x: -r, y: -2 * r, width: r * 2, height: r * 2)
        context.fill(Path(ellipseIn: rect), with: .color(SeedPalette.foam.opacity(opacity * 0.25)))
        context.stroke(Path(ellipseIn: rect), with: .color(SeedPalette.foam.opacity(opacity)), lineWidth: 2)
        let shine = CGRect(x: -r * 0.55, y: -r * 1.6, width: r * 0.45, height: r * 0.3)
        context.fill(Path(ellipseIn: shine), with: .color(.white.opacity(opacity * 0.8)))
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
