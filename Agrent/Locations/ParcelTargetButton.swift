import SwiftUI

/// Jumps the map to the next parcel, one press at a time: the web's «Намери
/// моето поле». It's ONE control on every map that has it: Карта, both
/// parcel steps (#398), and a recorded treatment's map (#399). So it looks
/// and speaks the same everywhere, and each map supplies only what a press
/// does to its own camera.
///
/// Bottom-trailing on each map, because bottom-leading is Apple's
/// attribution, which must not be covered, and because that is where a thumb
/// is.
struct ParcelTargetButton: View {
    /// What a press steps through: the map's parcels, or a search's results
    /// while one is on (#711), which it says in its name.
    enum Walk { case parcels, results }

    /// How many parcels a press cycles through: one says «Центрирай
    /// парцела» rather than promising a next field that doesn't exist.
    let parcelCount: Int
    var walk: Walk = .parcels
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            // THE FRAME IS INSIDE THE LABEL, and it is a MINIMUM.
            //
            // Outside the label it sized the button while `.font(.title3)`
            // sized the glyph — a scaled font against a fixed box. At an
            // accessibility text size the material circle drew well outside
            // the 44pt frame the hit test used, so a press on the visible
            // ring missed the button and fell through to the map beneath,
            // which has its own tap recogniser.
            //
            // A minimum rather than a fixed size: 44 is the floor Apple asks
            // for, and the control is allowed to grow with the type it
            // contains so the circle and the target stay the same shape.
            //
            // SOLID, not `.thinMaterial`: over a satellite tile a material is
            // whatever colour the field beneath it is, so the glyph's
            // contrast changed with every pan. The ring is what separates the
            // disc from a pale field in «Слънце», where `Surface.bar` is
            // white. `mapDisc()`, shared with `MapLocationButton`.
            Image(systemName: "dot.viewfinder")
                .mapDisc()
        }
        .buttonStyle(.plain)
        .padding(16)
        .accessibilityLabel(words.label)
        .accessibilityHint(words.hint)
        .accessibilityInputLabels(words.spoken)
    }

    private var words: (label: String, hint: String, spoken: [String]) {
        let one = parcelCount == 1
        switch walk {
        case .parcels:
            return one
                ? ("Центрирай парцела", "Центрира картата върху парцела",
                   A11y.spokenNames("Центрирай парцела", "Center parcel"))
                : ("Следващ парцел", "Центрира картата върху следващия парцел",
                   A11y.spokenNames("Следващ парцел", "Next parcel"))
        case .results:
            return one
                ? ("Центрирай резултата", "Центрира картата върху намерения парцел",
                   A11y.spokenNames("Центрирай резултата", "Center result"))
                : ("Следващ резултат", "Центрира картата върху следващия намерен парцел",
                   A11y.spokenNames("Следващ резултат", "Next result"))
        }
    }
}
