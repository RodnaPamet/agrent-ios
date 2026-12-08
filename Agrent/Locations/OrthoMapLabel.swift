import MapKit
import UIKit

/// A name on the map: a parcel's or a physical block's number on the
/// orthophoto (#458), or a search result's number in every mode (#711).
/// Text only, as a ДФЗ map prints them, never a pin.
final class OrthoMapLabel: NSObject, MKAnnotation {
    enum Kind { case parcel, block, found }

    let kind: Kind
    let text: String
    let coordinate: CLLocationCoordinate2D
    /// What VoiceOver says, where the text alone would not say enough.
    private let spoken: String?

    init(kind: Kind, text: String, coordinate: CLLocationCoordinate2D, spoken: String? = nil) {
        self.kind = kind
        self.text = text
        self.coordinate = coordinate
        self.spoken = spoken
    }

    // The parcel's name is what VoiceOver reads; a block number is the
    // Ministry's reference, read as such; a result says that it is one.
    var title: String? {
        switch kind {
        case .parcel: text
        case .block: "Физически блок \(text)"
        case .found: spoken ?? text
        }
    }
}

/// The label itself: white text on a dark halo, which reads over any photo.
///
/// COLLISIONS ARE MAPKIT'S. Every label declares a rectangle collision and a
/// priority: a search result's number outranks a parcel's name, which
/// outranks a block's number, so where two would overlap MapKit hides the
/// lower first, and a block's numbers come back as the map is zoomed in and
/// they have room. A result's number is never hidden: it is what was asked
/// for.
final class OrthoMapLabelView: MKAnnotationView {
    private let label = UILabel()
    /// What activating the label does, where it does something: a block's
    /// number opens its имоти (#747) — the way in for VoiceOver, Voice
    /// Control and Switch Control, which cannot tap the outline itself.
    var activate: (() -> Void)?

    override init(annotation: (any MKAnnotation)?, reuseIdentifier: String?) {
        super.init(annotation: annotation, reuseIdentifier: reuseIdentifier)
        collisionMode = .rectangle
        canShowCallout = false
        label.textColor = UIColor(Palette.Map.label)
        label.backgroundColor = UIColor(Palette.Map.labelHalo).withAlphaComponent(0.7)
        label.textAlignment = .center
        label.adjustsFontForContentSizeCategory = true
        label.layer.cornerRadius = 4
        label.layer.masksToBounds = true
        addSubview(label)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    func show(_ annotation: OrthoMapLabel) {
        let named = annotation.kind != .block
        // Scales with Dynamic Type, capped where a label would cover the
        // field it names; the list under the map is the unbounded channel.
        let style: UIFont.TextStyle = named ? .footnote : .caption2
        let base = UIFont.preferredFont(forTextStyle: style)
        let font = named ? UIFont.systemFont(ofSize: base.pointSize, weight: .semibold) : base
        label.font = UIFontMetrics(forTextStyle: style).scaledFont(for: font, maximumPointSize: named ? 26 : 20)
        label.text = annotation.text
        displayPriority = switch annotation.kind {
        case .found: .required
        case .parcel: .defaultHigh
        case .block: .defaultLow
        }
        // A result's number is ringed in the outline's amber: the label and
        // the shape it names read as one, and the ring is not colour alone.
        label.layer.borderWidth = annotation.kind == .found ? 1.5 : 0
        label.layer.borderColor = UIColor(Palette.Map.found).cgColor
        let fitted = label.sizeThatFits(CGSize(width: 220, height: 200))
        let size = CGSize(width: min(fitted.width + 8, 228), height: fitted.height + 4)
        frame = CGRect(origin: .zero, size: size)
        label.frame = bounds
        centerOffset = .zero
        isAccessibilityElement = true
        accessibilityLabel = annotation.title
        accessibilityTraits = activate == nil ? .staticText : .button
        accessibilityHint = activate == nil ? nil : FieldCadastreWords.blockHint
    }

    override func accessibilityActivate() -> Bool {
        guard let activate else { return false }
        activate()
        return true
    }
}
