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
        case .deflating(_, _, _, _, let at): now.timeIntervalSince(at) > SeedBurstMotion.shrinkFor
        case .burst(_, _, let at): now.timeIntervalSince(at) > (reduceMotion ? 1.7 : SeedBurstMotion.burstEnd)
        }
    }

    private func draw(_ scene: SeedBurst.Scene, at now: Date, in context: inout GraphicsContext) {
        switch scene {
        case .bubble(_, let charge, let crop, let swell, let blownAt, let pulseAt):
            let live = SeedBurstMotion.liveliness(sinceBlown: now.timeIntervalSince(blownAt),
                                                 sincePulse: now.timeIntervalSince(pulseAt), still: reduceMotion)
            drawCharge(charge, crop: crop, swell: swell, scale: live, opacity: 1,
                       time: reduceMotion ? 0 : now.timeIntervalSince(blownAt), in: &context)
        case .deflating(_, let charge, let crop, let swell, let at):
            if let k = SeedBurstMotion.shrinkScale(since: now.timeIntervalSince(at)) {
                drawCharge(charge, crop: crop, swell: swell, scale: k, opacity: Double(k),
                           time: now.timeIntervalSince(at), in: &context)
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

    /// What the presses swell, over the button, scaled from its foot.
    private func drawCharge(_ charge: SeedBurst.Charge, crop: SeedBurst.Crop, swell: Double, scale: CGFloat,
                            opacity: Double, time t: TimeInterval, in context: inout GraphicsContext) {
        var c = context
        c.opacity = opacity
        c.scaleBy(x: scale, y: scale)
        switch charge {
        case .bubble:
            // A soap film sitting on the button: a pale fill, a rim, a shine.
            let r = 16 + 30 * CGFloat(swell)
            let rect = CGRect(x: -r, y: -2 * r, width: r * 2, height: r * 2)
            let o = 0.55 + 0.35 * swell
            c.fill(Path(ellipseIn: rect), with: .color(SeedPalette.foam.opacity(o * 0.25)))
            c.stroke(Path(ellipseIn: rect), with: .color(SeedPalette.foam.opacity(o)), lineWidth: 2)
            c.fill(Path(ellipseIn: CGRect(x: -r * 0.55, y: -r * 1.6, width: r * 0.45, height: r * 0.3)),
                   with: .color(.white.opacity(o * 0.8)))
            if !reduceMotion {
                for f in SeedBurstMotion.foam(swell: swell, at: t, bubbleRadius: r) {
                    let rect = CGRect(x: f.center.x - f.radius, y: f.center.y - r - f.radius, width: f.radius * 2, height: f.radius * 2)
                    c.stroke(Path(ellipseIn: rect), with: .color(SeedPalette.foam.opacity(f.opacity)), lineWidth: 1.2)
                }
            }
        case .rain:
            // A cloud that darkens as it fills, and rain down to the bar.
            let r = SeedBurstMotion.cloudRadius(swell: swell)
            let top = -2 * r
            if !reduceMotion {
                for d in SeedBurstMotion.drops(swell: swell, at: t) {
                    var drop = Path()
                    drop.move(to: d.top); drop.addLine(to: CGPoint(x: d.top.x - 1.5, y: d.top.y + d.length))
                    c.stroke(drop, with: .color(SeedPalette.rain.opacity(d.opacity)), style: StrokeStyle(lineWidth: 2, lineCap: .round))
                }
            }
            let cloud = SeedPalette.blend(0xE6EAEE, 0x6B7682, swell)
            for (dx, dy, k) in [(-0.55, 0.15, 0.55), (0.0, -0.1, 0.75), (0.55, 0.15, 0.55), (0.0, 0.25, 0.6)] as [(CGFloat, CGFloat, CGFloat)] {
                let rr = r * k
                c.fill(Path(ellipseIn: CGRect(x: dx * r - rr, y: top + dy * r - rr, width: rr * 2, height: rr * 2)), with: .color(cloud))
            }
        case .sun:
            // A sun whose rays lengthen and turn faster with each press.
            let sun = SeedBurstMotion.sun(swell: swell, at: t)
            let centre = CGPoint(x: 0, y: -sun.radius - sun.ray - 4)
            for k in 0..<10 {
                let a = sun.turn + CGFloat(k) / 10 * .pi * 2
                var ray = Path()
                ray.move(to: CGPoint(x: centre.x + cos(a) * (sun.radius + 3), y: centre.y + sin(a) * (sun.radius + 3)))
                ray.addLine(to: CGPoint(x: centre.x + cos(a) * (sun.radius + 3 + sun.ray), y: centre.y + sin(a) * (sun.radius + 3 + sun.ray)))
                c.stroke(ray, with: .color(SeedPalette.sunRay), style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
            }
            let disc = CGRect(x: centre.x - sun.radius, y: centre.y - sun.radius, width: sun.radius * 2, height: sun.radius * 2)
            c.fill(Path(ellipseIn: disc), with: .color(SeedPalette.blend(0xF5B82E, 0xFFF1C4, swell)))
        case .sprout:
            // The crop's own seed in a mound, a stem taller with each press,
            // leaves unfolding in pairs.
            let sprout = SeedBurstMotion.sprout(swell: swell)
            c.fill(Path(ellipseIn: CGRect(x: -22, y: -7, width: 44, height: 14)), with: .color(SeedPalette.soil))
            var stem = Path()
            stem.move(to: CGPoint(x: 0, y: -4))
            stem.addQuadCurve(to: CGPoint(x: 0, y: -4 - sprout.stem), control: CGPoint(x: 4, y: -4 - sprout.stem / 2))
            c.stroke(stem, with: .color(SeedPalette.leaf), style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
            for pair in 0..<sprout.leafPairs {
                let y = -4 - sprout.stem * (0.35 + 0.25 * CGFloat(pair))
                for side in [-1, 1] as [CGFloat] {
                    var leaf = Path()
                    leaf.move(to: CGPoint(x: 1, y: y))
                    leaf.addQuadCurve(to: CGPoint(x: side * 13, y: y - 5), control: CGPoint(x: side * 7, y: y - 10))
                    leaf.addQuadCurve(to: CGPoint(x: 1, y: y), control: CGPoint(x: side * 7, y: y + 1))
                    c.fill(leaf, with: .color(SeedPalette.leaf))
                }
            }
            // The seed it grows from, at the foot of the stem.
            draw(crop, SeedBurstMotion.Seed(position: CGPoint(x: 0, y: -4), angle: .pi / 2, opacity: 1, scale: 1), in: &c)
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
    static let rain = Color(hex: 0x8EC3F0)
    static let sunRay = Color(hex: 0xF7CD5B)
    static let soil = Color(hex: 0x6B4A2E)
    static let leaf = Color(hex: 0x6DBB4A)

    /// From `a` to `b` by `t` (0…1): the cloud darkening, the sun whitening.
    /// By hand, as `Color.mix` is iOS 18 and the app runs on 17.
    static func blend(_ a: UInt32, _ b: UInt32, _ t: Double) -> Color {
        let k = min(max(t, 0), 1)
        func ch(_ v: UInt32, _ shift: UInt32) -> Double { Double((v >> shift) & 0xFF) / 255 }
        func mix(_ shift: UInt32) -> Double { ch(a, shift) + (ch(b, shift) - ch(a, shift)) * k }
        return Color(red: mix(16), green: mix(8), blue: mix(0))
    }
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
