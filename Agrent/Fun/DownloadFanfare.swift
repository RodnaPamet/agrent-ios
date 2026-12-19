import SwiftUI
import UIKit

/// The download fanfare (owner, 2026-12-19: «We need the inflect-used fanfare
/// burst when all evidence is fresh as well. Use it here when a pdf or zip is
/// downloaded»): the web's — inflect's «all evidence is current» rain, three
/// soft bursts of confetti from the top — on the first PDF or zip of the day,
/// on this phone. Nothing after that until tomorrow; nothing with Reduce
/// Motion, as canvas-confetti's `disableForReducedMotion` does on the web.
///
/// Played from the two places every file lands (`FarmRecordAPI.keep`,
/// `ExportsAPI.keep`), in a window of its own above everything — the export
/// sheet and the PDF preview are sheets — that touches pass through.
@MainActor
enum DownloadFanfare {
    static let dayKey = "downloadFanfareDay"

    /// A file has landed: play it, if it is the first today.
    nonisolated static func downloaded() {
        Task { @MainActor in
            guard !UIAccessibility.isReduceMotionEnabled, claim() else { return }
            show()
        }
    }

    /// True the first time it is asked on a given day (and remembers that).
    static func claim(now: Date = Date(), defaults: UserDefaults = .standard, calendar: Calendar = .current) -> Bool {
        let today = day(now, calendar: calendar)
        guard defaults.string(forKey: dayKey) != today else { return false }
        defaults.set(today, forKey: dayKey)
        return true
    }

    /// `YYYY-MM-DD` on this phone's own calendar and time zone.
    nonisolated static func day(_ date: Date, calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    private static var window: UIWindow?

    private static func show() {
        guard window == nil,
              let scene = UIApplication.shared.connectedScenes
                .compactMap({ $0 as? UIWindowScene })
                .first(where: { $0.activationState == .foregroundActive }) else { return }
        let host = UIHostingController(rootView: ConfettiRain { hide() })
        host.view.backgroundColor = .clear
        let overlay = UIWindow(windowScene: scene)
        overlay.windowLevel = .alert + 1
        overlay.isUserInteractionEnabled = false
        overlay.backgroundColor = .clear
        overlay.rootViewController = host
        overlay.isHidden = false
        window = overlay
    }

    private static func hide() {
        window?.isHidden = true
        window = nil
    }
}

/// inflect's «rain», drawn natively: bursts at 20 %, 50 % and 80 % across the
/// top, half a second apart, forty pieces each, thrown up a little and falling
/// slowly, fluttering as paper does, gone in about five seconds.
struct ConfettiRain: View {
    let done: () -> Void
    @State private var start = Date()

    var body: some View {
        TimelineView(.animation) { timeline in
            let t = timeline.date.timeIntervalSince(start)
            Canvas { context, size in
                for piece in ConfettiMotion.pieces(at: t, width: size.width) {
                    var c = context
                    c.opacity = piece.opacity
                    c.translateBy(x: piece.position.x, y: piece.position.y)
                    c.rotate(by: .radians(piece.angle))
                    c.scaleBy(x: piece.flutter, y: 1)
                    c.fill(Path(CGRect(x: -4, y: -2.5, width: 8, height: 5)), with: .color(piece.color))
                }
            }
            .onChange(of: t > ConfettiMotion.end) { _, over in if over { done() } }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// The rain's pieces as plain functions of time, so a frame is drawn from the
/// clock alone and the motion is tested without a screen.
enum ConfettiMotion {
    /// canvas-confetti's default colours, which the web shows.
    static let colors: [Color] = [0x26CCFF, 0xA25AFD, 0xFF5E7E, 0x88FF5A, 0xFCFF42, 0xFFA62D, 0xFF36FF].map { Color(hex: $0) }
    static let bursts: [(x: CGFloat, at: TimeInterval)] = [(0.2, 0), (0.5, 0.5), (0.8, 1.0)]
    static let perBurst = 40
    static let life: TimeInterval = 4.2
    static let end: TimeInterval = 1.0 + life
    static let gravity: CGFloat = 260

    struct Piece { let position: CGPoint; let angle: CGFloat; let flutter: CGFloat; let opacity: CGFloat; let color: Color }

    static func noise(_ i: Int, _ salt: Int) -> CGFloat {
        let x = sin(Double(i) * 12.9898 + Double(salt) * 78.233) * 43758.5453
        return CGFloat(x - x.rounded(.down))
    }

    static func pieces(at t: TimeInterval, width: CGFloat) -> [Piece] {
        var out: [Piece] = []
        for (b, burst) in bursts.enumerated() {
            let age = CGFloat(t - burst.at)
            guard age >= 0, age <= CGFloat(life) else { continue }
            for k in 0..<perBurst {
                let i = b * perBurst + k
                // Thrown up within a 60° spread, then falling slowly with drag.
                let heading = (-90 + (noise(i, 1) - 0.5) * 60) * .pi / 180
                let speed = 140 + 160 * noise(i, 2)
                let drag = 1 - min(age, 2) * 0.3
                let x = width * burst.x + cos(heading) * speed * age * drag + sin(age * 3 + CGFloat(i)) * 12
                let y = sin(heading) * speed * age * drag + 0.5 * gravity * age * age
                let fade = age > CGFloat(life) - 1 ? CGFloat(life) - age : 1
                out.append(Piece(position: CGPoint(x: x, y: y), angle: noise(i, 3) * .pi * 2 + age * (noise(i, 4) * 6 - 3),
                                 flutter: cos(age * (6 + 6 * noise(i, 5))), opacity: max(0, fade),
                                 color: colors[i % colors.count]))
            }
        }
        return out
    }
}
