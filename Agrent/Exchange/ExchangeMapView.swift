import SwiftUI

/// Where the offers are, on Bulgaria.
///
/// ── Canvas, not MapKit, and for a different reason than the parcel map ──
///
/// The schematic parcel map avoids MapKit because it must draw with no
/// network. This one avoids it because the geometry is ALREADY the answer:
/// 28 oblast polygons, pre-projected, bundled. A basemap underneath would
/// add tiles nobody needs for a country-level overview and put Apple's
/// rural Bulgarian imagery — the weakness already recorded in ROADMAP —
/// behind a screen that is about regions rather than places.
///
/// ── The markers are REGION CENTROIDS, not locations ──
///
/// The server derives `lat`/`lon` from `regionCode` against the ISO
/// catalogue, so every listing in an oblast sits on the same point. Two
/// offers from opposite ends of Пловдив are one marker, and that is the
/// data rather than a simplification — said on the screen, because a map
/// invites being read as "where", and this one means "which oblast".
struct ExchangeMapView<Corner: View>: View {
    let listings: [ExchangeListing]
    /// The oblasti the board is filtered to (#417). Drawn in green, as the
    /// web draws its selection in emerald.
    var selectedRegions: [String] = []
    /// A tap on an oblast: on if it was off, off if it was on (the web's toggle).
    var onToggleRegion: (String) -> Void = { _ in }
    var onClearRegions: () -> Void = {}
    /// The farms the board's search found (2026-10-24), under the map.
    var farms: [FarmDirectoryHit] = []
    /// The board's own controls — «Филтри» and «Списък» — on the map's top
    /// right corner (owner, 2026-12-21, #847), not in the bar.
    @ViewBuilder var corner: () -> Corner

    @Environment(\.colorSchemeContrast) private var contrast

    private var map: BulgariaMap? { BulgariaMap.bundled() }
    private var regions: [RegionAggregate] { RegionAggregate.group(listings) }
    private var unplaceable: [ExchangeListing] { RegionAggregate.unplaceable(listings) }

    var body: some View {
        List {
            if !selectedRegions.isEmpty {
                Section {
                    RegionFilterSummary(regions: selectedRegions, onClear: onClearRegions)
                }
                .pageRow()
            }
            Section {
                if let map {
                    canvas(map)
                        .frame(height: 260)
                        .overlay(alignment: .topTrailing) {
                            HStack(spacing: 8, content: corner).padding(8)
                        }
                        .listRowInsets(EdgeInsets())
                } else {
                    // The asset is bundled, so this cannot happen from a
                    // network failure — only from a build that shipped
                    // without it. Says which, rather than "no data".
                    Text("Картата не е налична в това копие на приложението.")
                        .font(.footnote)
                        .foregroundStyle(Palette.secondaryText)
                }
            } footer: {
                SectionFooter("Докоснете област, за да видите само обявите в нея. Маркерите показват област, не точно местоположение.")
            }
            // Every section on the page colour, as Борса's list view draws
            // its rows (`pageRow`). Without it the region sections under the
            // map were the system's grouped grey — black in dark mode, under
            // a green page (#156).
            .pageRow()

            if !farms.isEmpty {
                Section {
                    ForEach(farms) { hit in
                        FarmLink(hit: hit)
                    }
                } header: {
                    SectionHeader("Ферми")
                }
                .pageRow()
            }

            if regions.isEmpty {
                Section {
                    Text(selectedRegions.isEmpty
                         ? "Няма обяви с посочена област."
                         : "Няма обяви в избраните области.")
                        .font(.footnote)
                        .foregroundStyle(Palette.secondaryText)
                }
                .pageRow()
            } else {
                // ── ONE SECTION PER OBLAST, AND THE OFFERS ARE IN IT ──
                //
                // This used to be a single «По области» section of summary
                // rows — «Добрич · 1 обява · 210 EUR / т» — and nothing on
                // the map screen opened an offer. The owner found the test
                // listing here, could not tap it, and had to leave the map to
                // reach it (2026-10-01). The summary stays as the section's
                // first row; the offers follow it as the SAME `ListingRow`
                // and the SAME push to `ListingDetailView` the list view
                // uses, so both views lead to one detail screen and one
                // «Съобщение до …» button.
                ForEach(regions) { region in
                    Section {
                        RegionRow(region: region)
                        offerLinks(region.listings)
                    }
                    .pageRow()
                }
            }

            if !unplaceable.isEmpty {
                Section {
                    // Stated, not dropped. A map that silently omits rows
                    // claims a completeness it does not have — and on a
                    // trading board the omitted row might be the offer.
                    RefusalNote(
                        text: Plural.bg(unplaceable.count, "обява без област", "обяви без област")
                            + " не се показват на картата.",
                        icon: "mappin.slash"
                    )
                    // And reachable: not on the map is not the same as not
                    // openable.
                    offerLinks(unplaceable)
                }
                .pageRow()
            }
        }
        // Here rather than at the call in `ExchangeView`, beside the list it
        // paints — the arrangement `FormSurfaceTests` checks for every list
        // in the app (#164).
        .pageBackground()
    }

    @ViewBuilder
    private func offerLinks(_ offers: [ExchangeListing]) -> some View {
        ForEach(offers) { listing in
            // Pushed onto Борса's stack, whose root registers `AppRoute`:
            // the same detail the list opens.
            NavigationLink(value: AppRoute.listing(listing)) {
                ListingRow(listing: listing)
            }
        }
    }

    /// Fit the 1000×600 space into whatever the row is, preserving aspect.
    /// The geometry is pre-projected, so this is a scale rather than a
    /// projection — nothing here can distort the country.
    ///
    /// EXTRACTED rather than duplicated, for the same reason the schematic
    /// parcel map extracted its `layout`: the accessibility proxies have to
    /// land exactly where the drawing puts the markers, and two copies of
    /// this arithmetic drift the moment one of them is edited.
    /// `nonisolated`: pure geometry, called from `Canvas`'s renderer
    /// closure, which is not the main actor's (#195).
    private nonisolated static func place(_ p: CGPoint, in size: CGSize, map: BulgariaMap) -> CGPoint {
        let scale = min(size.width / map.width, size.height / map.height)
        let dx = (size.width - map.width * scale) / 2
        let dy = (size.height - map.height * scale) / 2
        return CGPoint(x: dx + p.x * scale, y: dy + p.y * scale)
    }

    /// Area proportional to count, so two markers of twice the count are
    /// twice the ink rather than twice the radius — radius would exaggerate
    /// by the square.
    private static func markerRadius(_ count: Int) -> CGFloat {
        5 + sqrt(Double(count)) * 3.5
    }

    /// The map's point under a tap, undoing `place` — the same arithmetic run
    /// backwards, so the hit-test and the drawing cannot disagree.
    nonisolated static func unplace(_ p: CGPoint, in size: CGSize, map: BulgariaMap) -> CGPoint {
        let scale = min(size.width / map.width, size.height / map.height)
        let dx = (size.width - map.width * scale) / 2
        let dy = (size.height - map.height * scale) / 2
        return CGPoint(x: (p.x - dx) / scale, y: (p.y - dy) / scale)
    }

    private func canvas(_ map: BulgariaMap) -> some View {
        let selected = Set(selectedRegions)
        return GeometryReader { geometry in
        Canvas { context, size in
            func place(_ p: CGPoint) -> CGPoint { Self.place(p, in: size, map: map) }

            let withOffers = Set(regions.map(\.regionCode))
            for oblast in map.oblasti {
                var path = Path()
                path.addLines(oblast.points.map(place))
                path.closeSubpath()
                let active = withOffers.contains(oblast.iso)
                let chosen = selected.contains(oblast.iso)
                context.fill(
                    path,
                    with: .color(chosen
                        ? Palette.success.opacity(contrast == .increased ? 0.6 : 0.42)
                        : active
                        ? Palette.accent.opacity(contrast == .increased ? 0.45 : 0.28)
                        : Palette.RegionMap.idleFill)
                )
                context.stroke(
                    path,
                    with: .color(chosen ? Palette.success : Palette.RegionMap.boundary),
                    lineWidth: chosen ? 1.6 : (contrast == .increased ? 1.2 : 0.7)
                )
            }

            // Markers last, so no polygon paints over one.
            for region in regions {
                guard let first = region.listings.first,
                      let lat = first.lat, let lon = first.lon else { continue }
                let centre = place(map.point(lat: lat, lon: lon))
                let radius = Self.markerRadius(region.count)
                let rect = CGRect(
                    x: centre.x - radius, y: centre.y - radius,
                    width: radius * 2, height: radius * 2)
                context.fill(Path(ellipseIn: rect), with: .color(Palette.accent))
                // The outline is what separates one marker from another and
                // from the oblast beneath, so it is a graphical object and
                // wants 3:1. White on the dark accent is 2.10:1 and fails even
                // that lower bar. See `Palette.onAccent`.
                context.stroke(
                    Path(ellipseIn: rect), with: .color(Palette.onAccent),
                    lineWidth: 1.5)
            }
        }
        .background(Palette.Surface.page)
        // The web map's filter (#417): a tap on an oblast toggles it. Not a
        // Button per polygon — 28 irregular shapes have no rectangle to be —
        // so the tap is hit-tested against the bundled geometry, and the
        // accessibility proxies below carry the same toggle as an action.
        .contentShape(Rectangle())
        .onTapGesture(coordinateSpace: .local) { location in
            let point = Self.unplace(location, in: geometry.size, map: map)
            if let oblast = map.oblast(at: point) { onToggleRegion(oblast.iso) }
        }
        }
        // A Canvas is one opaque rectangle to VoiceOver, and this one's
        // whole content is positional. Each region becomes its own element
        // so the map is navigable rather than merely announced.
        .accessibilityElement(children: .contain)
        .accessibilityLabel(
            "Карта на обявите: "
            + Plural.bg(regions.count, "област", "области"))
        .accessibilityChildren { proxies(map) }
    }

    /// THE PROXIES WERE NOT ANYWHERE. They were a bare `ForEach` of
    /// `Color.clear`, which SwiftUI lays out stacked at the full size of the
    /// canvas — so all 28 oblasti had the same accessibility frame, the whole
    /// map.
    ///
    /// Swiping through them still read the right names in the right order,
    /// which is why this looked correct and stayed. What did not work is
    /// everything that uses the FRAME: exploring the map by dragging a finger
    /// over it reads whichever element happens to be on top wherever you
    /// touch, Switch Control scans 28 identical rectangles, and the focus
    /// ring lands on the whole canvas every time. On a map, position is the
    /// entire content — «Пловдив, 3 обяви» announced while the finger is over
    /// Видин is not a partial answer, it is a wrong one.
    ///
    /// Placed at the marker, sized to the marker, with a 44pt floor so a
    /// one-listing oblast is not a 16pt target.
    ///
    /// Each carries the map's filter as its action (#417): a double tap, a
    /// switch press or «Плевен» said aloud toggles the oblast, and the
    /// selected trait says which are on. An oblast chosen with nothing left in
    /// it still has an element — at its centre — so it can be turned off.
    private func proxies(_ map: BulgariaMap) -> some View {
        let selected = Set(selectedRegions)
        let withOffers = Set(regions.map(\.regionCode))
        let emptyChosen = map.oblasti.filter { selected.contains($0.iso) && !withOffers.contains($0.iso) }
        return GeometryReader { geometry in
            ForEach(regions) { region in
                if let first = region.listings.first,
                   let lat = first.lat, let lon = first.lon {
                    let centre = Self.place(
                        map.point(lat: lat, lon: lon), in: geometry.size, map: map
                    )
                    let side = max(44, Self.markerRadius(region.count) * 2)
                    proxy(code: region.regionCode, label: region.accessibilityText,
                          name: region.name, chosen: selected.contains(region.regionCode))
                        .frame(width: side, height: side)
                        .position(centre)
                }
            }
            ForEach(emptyChosen) { oblast in
                let name = BulgarianRegion.name(code: oblast.iso) ?? oblast.iso
                proxy(code: oblast.iso, label: A11y.sentence([name, "няма обяви"]), name: name, chosen: true)
                    .frame(width: 44, height: 44)
                    .position(Self.place(oblast.centre, in: geometry.size, map: map))
            }
        }
    }

    private func proxy(code: String, label: String, name: String, chosen: Bool) -> some View {
        Color.clear
            .accessibilityElement()
            .accessibilityLabel(label)
            .accessibilityAddTraits(chosen ? [.isButton, .isSelected] : .isButton)
            .accessibilityHint(chosen ? "Премахва областта от филтъра" : "Показва само обявите в тази област")
            .accessibilityInputLabels([name])
            .accessibilityAction { onToggleRegion(code) }
    }
}

struct RegionRow: View {
    let region: RegionAggregate

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text(region.name).font(.headline)
                Spacer(minLength: 8)
                Text(Plural.bg(region.count, "обява", "обяви"))
                    .font(.footnote)
                    .foregroundStyle(Palette.secondaryText)
            }
            ForEach(region.prices, id: \.currency) { price in
                Text(priceText(price)).font(.footnote).foregroundStyle(Palette.secondaryText)
            }
            if region.isMixedCurrency {
                // NOT averaged across. Two currencies are two figures; one
                // blended number would be a price in no currency at all.
                Text("Обявите са в различни валути и не се сравняват.")
                    .font(.footnote)
                    .foregroundStyle(Palette.secondaryText)
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(region.accessibilityText)
    }

    private func priceText(_ price: RegionAggregate.CurrencyPrice) -> String {
        let money = { (d: Decimal) in
            d.formatted(.number.precision(.fractionLength(2)).locale(BgDate.locale))
        }
        if price.isSinglePrice {
            return "\(money(price.low)) \(price.currency) / т"
        }
        return "\(money(price.low)) – \(money(price.high)) \(price.currency) / т"
    }
}

extension RegionAggregate {
    /// Spoken as one stop. Prices are named per currency here too — the
    /// rule is about the figure, not about the channel it reaches — and the
    /// currency as a word, «евро», where the code was read out as letters
    /// (#220).
    var accessibilityText: String {
        var parts: [String?] = [name, Plural.bg(count, "обява", "обяви")]
        for price in prices {
            let money = { (d: Decimal) in
                d.formatted(.number.precision(.fractionLength(2)).locale(BgDate.locale))
            }
            let currency = CurrencyWords.name(price.currency, afterNumber: true)
            parts.append(price.isSinglePrice
                ? "\(money(price.low)) \(currency) на тон"
                : "от \(money(price.low)) до \(money(price.high)) \(currency) на тон")
        }
        if isMixedCurrency { parts.append("в различни валути") }
        return A11y.sentence(parts)
    }
}
