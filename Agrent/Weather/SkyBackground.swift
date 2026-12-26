import SwiftUI

/// The sky behind the weather page: a gradient for the weather now, a sun's
/// glow, stars or soft clouds on it, and falling rain or snow.
///
/// Decoration only. The page says the weather in words, so VoiceOver never
/// meets this, and the words' contrast is measured against the gradient WITH
/// the clouds over it (`WeatherPageTests`). Reduce Motion holds the rain still.
struct SkyBackground: View {
    let sky: Sky

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Still with Reduce Motion, and under the UI-test seam: XCUITest waits
    /// for an app that has stopped moving.
    private var isStill: Bool {
        #if DEBUG
        if UITestSeam.isActive { return true }
        #endif
        return reduceMotion
    }

    var body: some View {
        ZStack {
            LinearGradient(colors: Palette.SkyTones.stops(sky), startPoint: .top, endPoint: .bottom)
            if sky.kind == .clear || sky.kind == .partlyCloudy {
                if sky.isNight { stars } else { sun }
            }
            if sky.kind != .clear { clouds }
            if sky.kind == .rain || sky.kind == .storm { falling(snow: false) }
            if sky.kind == .snow { falling(snow: true) }
        }
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }

    private var sun: some View {
        RadialGradient(colors: [Palette.SkyTones.sun.opacity(0.35), Palette.SkyTones.sun.opacity(0)],
                       center: UnitPoint(x: 0.95, y: 0.02), startRadius: 10, endRadius: 260)
    }

    private var stars: some View {
        Canvas { context, size in
            for index in 0..<60 {
                let x = Self.spread(index, 0.618) * size.width
                let y = Self.spread(index, 0.381) * size.height * 0.6
                let side = 1 + Self.spread(index, 0.271) * 1.5
                context.fill(Path(ellipseIn: CGRect(x: x, y: y, width: side, height: side)),
                             with: .color(Palette.SkyTones.cloud.opacity(0.5)))
            }
        }
    }

    /// Drawn whole and faded once as a group: faded one by one, two that
    /// overlap would be brighter than the contrast was measured with.
    private var clouds: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            ZStack(alignment: .topLeading) {
                cloud(width * 0.9).offset(x: width * 0.35, y: 20)
                cloud(width * 0.7).offset(x: -width * 0.2, y: 150)
                if sky.kind != .partlyCloudy {
                    cloud(width).offset(x: width * 0.2, y: 330)
                }
            }
            .compositingGroup()
            .blur(radius: 14)
            .opacity(Palette.SkyTones.cloudOpacity)
        }
        .clipped()
    }

    private func cloud(_ width: CGFloat) -> some View {
        Image(systemName: "cloud.fill")
            .resizable()
            .scaledToFit()
            .frame(width: width)
            .foregroundStyle(Palette.SkyTones.cloud)
    }

    private func falling(snow: Bool) -> some View {
        TimelineView(.animation(minimumInterval: 1.0 / 20, paused: isStill)) { timeline in
            let time = timeline.date.timeIntervalSinceReferenceDate
            Canvas { context, size in
                for index in 0..<70 {
                    let speed = (snow ? 0.05 : 0.7) * (0.7 + 0.6 * Self.spread(index, 0.271))
                    let down = (Self.spread(index, 0.381) + time * speed).truncatingRemainder(dividingBy: 1)
                    let x = Self.spread(index, 0.618) * size.width
                    let y = down * (size.height + 40) - 20
                    if snow {
                        context.fill(Path(ellipseIn: CGRect(x: x, y: y, width: 4, height: 4)),
                                     with: .color(Palette.SkyTones.cloud.opacity(0.3)))
                    } else {
                        var streak = Path()
                        streak.move(to: CGPoint(x: x, y: y))
                        streak.addLine(to: CGPoint(x: x - 3, y: y + 16))
                        context.stroke(streak, with: .color(Palette.SkyTones.cloud.opacity(0.18)), lineWidth: 1)
                    }
                }
            }
        }
    }

    /// An even, fixed scatter over 0..<1, so nothing jumps between two draws.
    nonisolated static func spread(_ index: Int, _ step: Double) -> Double {
        (Double(index) * step + step).truncatingRemainder(dividingBy: 1)
    }
}
