import CoreLocation

/// Where «Времето» is asked about (#642): a point and the words for it.
struct WeatherPoint: Identifiable, Equatable {
    let place: String
    let latitude: Double
    let longitude: Double
    var id: String { "\(latitude),\(longitude)" }

    /// The parcel under the point, «Парцел 00000-19, Северен блок»; otherwise
    /// «Северен блок, центъра на картата».
    static func place(at point: CLLocationCoordinate2D, parcels: [Parcel], block: String) -> String {
        if let parcel = parcels.first(where: { $0.geometry?.contains(point) == true }) {
            return "\(parcel.name), \(block)"
        }
        return "\(block), центъра на картата"
    }

    /// The middle of the map, ROUNDED as the phone's position is: right after
    /// «Моето местоположение» the two are the same point, and that one leaves
    /// the phone only rounded. Named by the exact point, here on the phone.
    static func mapCentre(_ centre: CLLocationCoordinate2D, parcels: [Parcel], block: String) -> WeatherPoint {
        WeatherPoint(place: place(at: centre, parcels: parcels, block: block),
                     latitude: WeatherPlace.rounded(centre.latitude), longitude: WeatherPlace.rounded(centre.longitude))
    }
}
