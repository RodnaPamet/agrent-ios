import SwiftUI

/// Where the weather is for: «Около вас» and the farm's землища (owner,
/// 2026-12-26). The same dropdown on «Дом» and on the weather page, over one
/// choice, so the page opens on what «Дом» says.
struct WeatherPlacePicker: View {
    struct Choices {
        /// «Около вас», or «В стопанството» without the phone's position.
        let here: String
        let places: [WeatherPlace.Named]
        /// nil is `here`.
        let chosen: String?
        let choose: @MainActor (String?) -> Void

        var title: String { places.first { $0.id == chosen }?.title ?? here }
    }

    let choices: Choices
    /// White on the weather page's sky; gold on «Дом», as its other controls.
    var onSky = false

    var body: some View {
        Menu {
            Picker(Self.name, selection: Binding { choices.chosen } set: { choices.choose($0) }) {
                Text(choices.here).tag(String?.none)
                ForEach(choices.places) { place in
                    Text(place.title).tag(String?.some(place.id))
                }
            }
            // The places straight in the menu, with a tick on the chosen one.
            .pickerStyle(.inline)
        } label: {
            HStack(spacing: 6) {
                Text(choices.title)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                Image(systemName: "chevron.down")
                    .font(.footnote.weight(.semibold))
                    .accessibilityHidden(true)
            }
            .foregroundStyle(onSky ? AnyShapeStyle(.primary) : Palette.Gold.text)
            .frame(minHeight: 44, alignment: onSky ? .center : .bottomTrailing)
            .contentShape(Rectangle())
        }
        // Its own control in a List row that has another one, the title.
        .menuStyle(.button)
        .buttonStyle(.plain)
        .accessibilityLabel("\(Self.name): \(choices.title)")
        .accessibilityHint("Избира за кое място се показва времето")
        .accessibilityInputLabels(A11y.spokenNames(Self.name, "Weather place"))
    }

    static let name = "Място за времето"
}

extension WeatherPlacePicker.Choices {
    /// «Дом»'s one choice, which its card and the weather page both show.
    @MainActor
    init(_ store: DashboardStore) {
        self.init(here: store.hereTitle, places: store.places, chosen: store.chosenPlace) { id in
            Task { await store.choosePlace(id) }
        }
    }
}

/// The weather page as «Дом» opens it: on «Дом»'s place, following it. A view
/// of its own, so a choice made on the page is seen by the page: what a
/// sheet's closure reads from an observed store is not promised to redraw it.
struct HomeWeatherPage: View {
    let store: DashboardStore

    var body: some View {
        if let place = store.place {
            let choices = WeatherPlacePicker.Choices(store)
            WeatherSheet(place: choices.title, latitude: place.latitude, longitude: place.longitude, choices: choices)
        }
    }
}
