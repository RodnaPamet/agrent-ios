import CoreLocation
import Foundation

/// What the slope label and its «i» sheet say (owner, 2026-12-18), the same
/// words as the web's. Values only, so the wording is tested without a screen.
/// Terrain facts; the rules the slope sets are `LandRuleLines`.
struct SlopeWords: Equatable {
    static let title = "Наклон"
    static let info = "За наклона"

    /// The label inside the field, and where it goes; nil draws nothing rather
    /// than a guess — an unknown slope is never shown as flat.
    struct MapLabel: Equatable {
        let text: String
        let coordinate: CLLocationCoordinate2D

        static func == (a: MapLabel, b: MapLabel) -> Bool {
            a.text == b.text && a.coordinate.latitude == b.coordinate.latitude
                && a.coordinate.longitude == b.coordinate.longitude
        }
    }

    static func mapLabel(_ s: ParcelSlope?) -> MapLabel? {
        guard let s, s.isMeasured, let pct = s.medianPct, let at = s.labelPoint else { return nil }
        return MapLabel(text: "\(decimal(pct))%", coordinate: CLLocationCoordinate2D(latitude: at.lat, longitude: at.lon))
    }

    let summary: [String]
    let dzes: [String]
    let programme: [String]
    /// How it was reckoned, behind «ⓘ» on the sheet.
    let notes: [String]
    /// Too few points to trust: a warning, so never folded with the notes.
    let caution: String?
    let credit: String

    init(_ s: ParcelSlope) {
        var summary: [String] = []
        if let pct = s.medianPct, let deg = s.medianDeg {
            summary.append("Медиана: \(Self.decimal(pct))% (\(Self.decimal(deg))°) — колкото е по-голямата част от парцела.")
        }
        if let pct = s.meanPct, let deg = s.meanDeg {
            summary.append("Среден: \(Self.decimal(pct))% (\(Self.decimal(deg))°).")
        }
        if let p90 = s.p90Deg {
            summary.append("Една десета от парцела е по-стръмна от \(Self.decimal(p90))°.")
        }
        self.summary = summary

        if let b = s.bands {
            dzes = [
                "до 5%: \(Self.share(b.percent.upTo5))%",
                "5–10%: \(Self.share(b.percent.from5to10))%",
                "над 10%: \(Self.share(b.percent.over10))%",
            ]
            programme = [
                "под 3°: \(Self.share(b.degrees.under3))%",
                "3–6°: \(Self.share(b.degrees.from3to6))%",
                "6–12°: \(Self.share(b.degrees.from6to12))%",
                "над 12°: \(Self.share(b.degrees.over12))%",
            ]
        } else {
            dzes = []
            programme = []
        }

        var notes: [String] = []
        if let n = s.pixels, let m = s.pixelM {
            notes.append("Изчислено от \(n) точки през около \(Int(m.rounded())) м.")
        }
        notes.append("Моделът е на повърхността: дървета и сгради се броят за терен.")
        self.notes = notes
        caution = s.lowConfidence ? "Изчислено на малко точки — проверете на място." : nil
        credit = "Наклон по Copernicus GLO-30 (\(s.attribution))"
    }

    static let measuredTitle = "Измерено"
    static let dzesTitle = "Дял от площта по ДЗЕС"
    static let sourceTitle = "Източник"
    static let programmeTitle = "Дял от площта по нитратната програма"

    static func decimal(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(0...1)).locale(BgDate.locale))
    }

    /// An area share, 0–1, as a whole percent.
    static func share(_ value: Double) -> Int { Int((value * 100).rounded()) }
}
