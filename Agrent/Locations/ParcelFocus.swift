import Foundation

/// Which field the target button jumps to next — or, while a search is on
/// (#711), which result.
///
/// Split out of the view because it is the only part of that button a test
/// can reach: the rest is a camera move inside `MKMapView`.
enum ParcelFocus {
    /// The next item after `id`, wrapping at the end.
    ///
    /// KEYED ON ID, NOT ON AN INDEX. The obvious implementation stores "we
    /// are on parcel 2" — and the list this walks is rebuilt on every load,
    /// which `ParcelsStore.load()` re-runs after every recorded operation.
    /// A stored index survives that and silently points at a different
    /// field, so pressing target after recording a spray would jump
    /// somewhere the farmer did not leave off. An id either still names a
    /// parcel or does not.
    ///
    /// An unknown id — the parcel it named is gone from the farm — restarts
    /// at the first rather than returning nil, because the button must keep
    /// working through a data change rather than go dead until the screen is
    /// reopened.
    ///
    /// With one parcel it returns that parcel, on every press. That is
    /// deliberate: the press recentres, which is a real thing to want after
    /// panning away, and a button that refuses is a promise this screen
    /// cannot keep.
    ///
    /// AN ITEM LISTED TWICE COUNTS ONCE, at its first place. Found by id, a
    /// repeat would send the walk back to the first copy: [A, B, A, C] went
    /// A, B, A, B and never reached C. A search's results are made unique
    /// before they get here (`CadastreOutcome`); this keeps the button from
    /// being trapped if a list ever is not.
    static func next<Item: Identifiable>(after id: Item.ID?, in items: [Item]) -> Item? {
        let items = unique(items)
        guard !items.isEmpty else { return nil }
        guard let id, let current = items.firstIndex(where: { $0.id == id }) else {
            return items.first
        }
        return items[(current + 1) % items.count]
    }

    /// "парцел 2 от 5" — said aloud, because the camera move is the entire
    /// effect of the press and `SatelliteParcelMap` builds no accessibility
    /// tree at all. Counted over the items being cycled, which are the
    /// DRAWABLE ones: a farm with ten parcels and three outlines cycles
    /// through three, and claiming "2 от 10" would describe a list the
    /// button does not walk. «резултат 2 от 3» while a search is on.
    static func position<Item: Identifiable>(of item: Item, in items: [Item],
                                             noun: String = "парцел") -> String? {
        let items = unique(items)
        guard let index = items.firstIndex(where: { $0.id == item.id }) else { return nil }
        return "\(noun) \(index + 1) от \(items.count)"
    }

    /// Each item once, at its first place.
    static func unique<Item: Identifiable>(_ items: [Item]) -> [Item] {
        var seen = Set<Item.ID>()
        return items.filter { seen.insert($0.id).inserted }
    }
}
