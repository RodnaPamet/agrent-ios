import MapKit
import SwiftUI

struct ParcelMapView: View {
    @ScaledMetric(relativeTo: .body) private var scaledParcelListHeight: CGFloat = 260

    let location: Location
    /// «Файлове за СЕУ и GPS» is open (agrent-ios #782).
    @State private var exporting = false

    @State private var importing = false
    /// «Времето» for this block is open (#551).
    /// «Времето» for the point the map is centred on (#642), set when the
    /// button is tapped.
    @State private var weatherAt: WeatherPoint?
    /// The wind drawn ON this map (owner, 2026-11-07: "a button on top of the
    /// location button renders the wind directly on the map"): Open-Meteo's
    /// field for the hour under way, as moving streaks over the parcels.
    @State private var windOnMap = false
    @State private var windField: WindField?
    @State private var windFailed = false
    @State private var windParticles = WindParticles()
    /// The hour shown, and ▶ playing through them (owner, 2026-11-07: the
    /// slider and the isobars on this map).
    @State private var windHour = 0
    @State private var windPlaying = false
    /// Written by the map as it pans, read by the streaks as they draw.
    @State private var windRegion = MapRegionBox(WindGrid.bulgaria)
    @State private var store: ParcelsStore

    /// Remembered per user, and PRECISE BY DEFAULT — the owner's call.
    ///
    /// Three modes, one cycling button — see `ParcelMapMode`. The third is
    /// «Ортофотокарта» since it replaced «Схема» (#458), and it still draws
    /// the outlines with no signal, on a plain ground.
    ///
    /// A NEW KEY, with `locations.useSchematicMap` left unread. That one
    /// recorded an answer to a two-way question, and a boolean cannot say
    /// which of three a person wanted. Everyone starts from the owner's
    /// default and picks again once.
    @AppStorage("locations.parcelMapMode") private var storedMode: ParcelMapMode = .precise

    /// The server's switches: «Ортофотокарта» is behind one (#458).
    @State private var flags = FeatureFlags.shared

    /// The modes this person has, and the one shown: the saved choice, or
    /// the default where the switch has taken it away. The saved choice is
    /// kept, so switching the mode back on brings it back.
    private var modes: [ParcelMapMode] { ParcelMapMode.available(orthophoto: flags.isOn(OrthophotoAPI.flag)) }
    private var mode: ParcelMapMode { modes.contains(storedMode) ? storedMode : .precise }

    @Environment(\.colorSchemeContrast) private var contrast

    /// Opens a parcel's history on this stack: a tap on the map and a row in
    /// the list both go there (owner, 2026-10-21, #387). «Ново мероприятие»
    /// moved onto that screen, carried by the route.
    @Environment(\.pushRoute) private var pushRoute

    /// The parcels under an ambiguous tap, offered for the farmer to
    /// choose between.
    @State private var choosing: ParcelChoice?
    /// A physical block tapped on the orthophoto (#747): its имоти.
    @State private var blockShown: OrthoBlock?

    /// «Преименувай» (#667): the parcel whose own name is being given, and
    /// who may give one — a writer, as for every other edit to a parcel.
    @State private var renaming: Parcel?
    @State private var people = CurrentUserStore.shared

    @State private var indices: SatelliteIndexStore

    /// «Ортофотокарта»'s flight date and physical blocks (#458).
    @State private var ortho = OrthophotoStore()
    /// ФБ picked for a СЕУ pack on the «Ортофотокарта» (#796): nil outside
    /// select mode, which holding a block starts.
    @State private var fbSelection: FbSelection?
    /// A parcel or cadastral number found in select mode: the ФБ under its
    /// middle is added once the map has the blocks there.
    @State private var fbPending: CLLocationCoordinate2D?
    @State private var fbExport: FbExport?
    /// The farm's map markers (#805), and what is open of them.
    @State private var markers = FarmMarkersStore()
    @State private var newMarkerAt: MarkerPoint?
    @State private var markerOpen: FarmMarkersAPI.Marker?
    /// «Добави маркер» / «Избери ФБ», answered once per visit to the map
    /// (owner, 2026-12-21): the screen's state, so leaving resets it.
    @State private var holdChoice: MarkerHoldChoice?
    @State private var holdAsked: HeldBlock?
    @State private var askingHold = false

    /// A spot held, for the new-marker sheet.
    struct MarkerPoint: Identifiable {
        let id = UUID()
        let coordinate: CLLocationCoordinate2D
    }

    /// A hold on a ФБ waiting for «Добави маркер» / «Избери ФБ».
    struct HeldBlock {
        let coordinate: CLLocationCoordinate2D
        let block: OrthoBlock
    }

    struct FbExport: Identifiable {
        let id = UUID()
        let blocks: [OrthoBlock]
    }
    /// The map over the whole screen, list and bars hidden; the same map view,
    /// so the camera stays where it was (owner, 2026-12-19).
    @State private var mapFullScreen = false
    /// The orthophoto's source, shown from the «i» (#731).
    @State private var orthoInfoOpen = false

    /// The index whose explainer is open.
    @State private var explaining: VegetationIndex?

    /// The parcel the target button last jumped to, and the camera move that
    /// took it there. The tick is what makes a second press on the same
    /// parcel move again — see `SatelliteParcelMap.CameraCommand`.
    @State private var focusedID: String?
    @State private var cameraTick = 0
    @State private var camera: SatelliteParcelMap.CameraCommand?
    /// Whether the phone's dot is drawn (#492).
    @State private var deviceLocation = DeviceLocation.shared

    /// The search by number (#711, owner 2026-12-03): whether its bar is
    /// open, what is typed, the search last asked for, and the result the
    /// target button last jumped to. The typed numbers live HERE, in the
    /// view's state, and go with it — never in `@AppStorage`, which a
    /// sign-out keeps.
    @State private var search = CadastreSearchStore()
    @State private var searchOpen = false
    @State private var searchText = ""
    @State private var searchAsked: SearchAsked?
    /// The press the results on screen answer, set once the farm's part is
    /// shown. `.task` runs again whenever the map comes back on screen —
    /// from a parcel's history, say — and must not search again and throw
    /// the farmer back to the first result. What it does instead is ask the
    /// cadastre again, if leaving cut that call short.
    @State private var searchAnswered: SearchAsked?
    @State private var focusedResultID: String?

    /// One press of Search: the text, and a count so the same text pressed
    /// again searches again — after the signal comes back, say.
    private struct SearchAsked: Equatable {
        let text: String
        let press: Int
        /// «Имоти тук» (#806): the piece of the map asked about, instead of
        /// the text — and whether the view was wider than one search.
        var area: CadastreArea?
        var cut = false
    }

    init(location: Location) {
        self.location = location
        _store = State(initialValue: ParcelsStore(locationID: location.id))
        _indices = State(initialValue: SatelliteIndexStore(locationID: location.id))
    }

    var body: some View {
        VStack(spacing: 0) {
            content
        }
        // The page's colour under the bars too, as every page has it: the
        // loading and failure states have no list to carry it, and round the
        // framed map the gaps by the bars showed black (#800).
        .background { Palette.Surface.page.ignoresSafeArea() }
        // …and on the UIKit view hosting this page, which is what showed: the
        // background above stops at the safe area on this page (measured
        // 0,0,0 in both strips, the page 1,45,35), and the host is the
        // system's black (#800).
        .background(HostingBackground(color: UIColor(Palette.Surface.page)).accessibilityHidden(true))
        .inlineTitle(location.name)
        // The bar is the house's again (`SolidChrome`). It was opaque here
        // alone while the map ran up under it, the orthophoto's olive ground
        // putting the title at 3.85:1; framed, the map stays below the bar,
        // and full screen the bar is hidden. Kept opaque, it left a black
        // strip between itself and the page on iOS 26 (#800).
        // Full screen: the bar and the tabs go with the list.
        .toolbar(mapFullScreen ? .hidden : .automatic, for: .navigationBar)
        .toolbar(mapFullScreen ? .hidden : .automatic, for: .tabBar)
        // The orthophoto's tiles held in memory are let go on leaving the
        // map (owner, 2026-12-19); coming back reads them from the disk copy.
        .onDisappear { Task { await OrthoTileCache.shared.releaseMemory() } }
        // IN THE ☰ MENU, top left, and kept there (owner, 2026-12-03, #712)
        // when the import also went onto «Карта»'s bar. This bar's trailing
        // side already holds «Времето» and the map mode, and each glyph there
        // takes width from the block's name. From here the import goes into
        // THIS block, with no question asked; «Карта»'s window asks which.
        //
        // Only for a person who may write, never a mechanisator
        // (`SpatialImportAccess`): it was offered to everyone, and a reader
        // who tried it met the server's 403 after choosing a file.
        .appMenu {
            if SpatialImportAccess.offered(to: people.user) {
                Button {
                    importing = true
                } label: {
                    Label("Импорт на граници", systemImage: "square.and.arrow.down")
                }
                .accessibilityInputLabels(A11y.Spoken.importBoundaries)
            }
        }
        .sheet(isPresented: $importing) {
            SpatialImportView(
                locationID: location.id,
                locationName: location.name,
                // The real number, so the warning names what is there rather
                // than "your parcels". Zero while the list is still loading,
                // which says only that the import adds — true either way.
                existingParcelCount: store.state.value?.parcels.count ?? 0
            ) {
                // Runs when the JOB reports finished, never on the 202 — the
                // parse does not run on the request thread and the parcels do
                // not exist until the worker says so.
                Task { await store.load() }
            }
        }
        .toolbar {
            // Behind one ⋯ (owner, 2026-12-21, #846): this block's
            // «Файлове за СЕУ и GPS» (#782), not to a role the server refuses
            // every export; «Времето» (#551), only once there is a centre to
            // ask about; and the next map mode.
            BarActions([
                offersExport
                    ? BarAction(ExportsWords.title, systemImage: "square.and.arrow.up.on.square") { exporting = true }
                    : nil,
                weatherCentre != nil
                    ? BarAction("Времето", systemImage: "cloud.sun",
                                spoken: A11y.spokenNames("Времето", "Вятър", "Weather")) { weatherAt = weatherPoint() }
                    : nil,
                BarAction(mode.next(in: modes).label, systemImage: mode.next(in: modes).icon,
                          hint: mode.next(in: modes).hint) { cycleMode() },
            ])
        }
        .sheet(isPresented: $exporting, onDismiss: ExportsAPI.removeKept) { ExportsSheet(locationID: location.id) }
        .sheet(item: $weatherAt) { point in
            WeatherSheet(place: point.place, latitude: point.latitude, longitude: point.longitude)
        }
        .sheet(item: $blockShown) { block in
            NavigationStack {
                FieldCadastreView(block: block)
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Готово") { blockShown = nil }
                                .accessibilityInputLabels(A11y.Spoken.done)
                        }
                    }
                    // The way into select mode without holding the map — for
                    // VoiceOver, Switch Control, or anyone who did not know.
                    .safeAreaInset(edge: .bottom) {
                        if offersExport {
                            Button {
                                blockShown = nil
                                startSelection(with: block)
                            } label: {
                                Label(FbSelectionWords.start, systemImage: "square.dashed").frame(maxWidth: .infinity)
                            }
                            .prominentButton()
                            .accessibilityHint(FbSelectionWords.startHint)
                            .padding()
                        }
                    }
            }
        }
        .sheet(item: $fbExport, onDismiss: ExportsAPI.removeKept) { SeuBlocksSheet(blocks: $0.blocks) }
        .sheet(item: $newMarkerAt) { point in
            NewFarmMarkerSheet(coordinate: point.coordinate, store: markers)
        }
        .sheet(item: $markerOpen) { marker in
            FarmMarkerSheet(marker: marker, store: markers, mayEdit: people.user?.mayWrite ?? true)
        }
        .confirmationDialog(
            FarmMarkerWords.askTitle,
            isPresented: $askingHold,
            titleVisibility: .visible,
            presenting: holdAsked
        ) { asked in
            Button(FarmMarkerWords.add) {
                holdChoice = .marker
                newMarkerAt = MarkerPoint(coordinate: asked.coordinate)
            }
            Button(FarmMarkerWords.pickBlock) {
                holdChoice = .block
                startSelection(with: asked.block)
            }
            Button("Отказ", role: .cancel) {}
        } message: { _ in
            Text(FarmMarkerWords.askNote)
        }
        .onChange(of: mode) { _, now in if now != .orthophoto { endSelection() } }
        .onChange(of: ortho.blocks) { _, _ in resolvePendingBlock() }
        .sheet(item: $choosing) { choice in
            ParcelChooser(parcels: choice.parcels) { picked in
                choosing = nil
                // Presenting one sheet from another's dismissal needs the
                // first to be gone before the second is asked for, or the
                // system drops it silently.
                DispatchQueue.main.async { openHistory(picked) }
            }
        }
        .sheet(item: $renaming) { parcel in
            ParcelRenameSheet(number: parcel.name, current: parcel.nickname) { name in
                try await LocationsAPI.setDisplayName(locationID: location.id, parcelID: parcel.id,
                                                      displayName: name)
                store.applyNickname(name, to: parcel.id)
            }
        }
        .task {
            if store.state.value == nil { await store.load() }
        }
        .task { _ = await people.load() }
        // A press of Search: the farm, shown at once with the jump to its
        // first result; then the national cadastre for what the farm does
        // not have, added when it answers. A newer press, a clear or leaving
        // the screen cancels a search still under way; coming back asks the
        // cadastre again for the numbers it had not answered.
        .task(id: searchAsked) {
            if let asked = searchAsked { await answer(asked) }
        }
    }

    @ViewBuilder
    private var content: some View {
        switch store.state {
        case .loading:
            ProgressView("Зареждане…").frame(maxWidth: .infinity, maxHeight: .infinity)

        case .failed(let message):
            ErrorState(message: message) { await store.load() }

        case .loaded(let response, _):
            let drawable = response.parcels.filter(\.isDrawable)
            VStack(spacing: 0) {
                // Above the map, not over it: the map keeps its corners for
                // its buttons and its footer, and the results and what the
                // search has to say go in the list below (owner, 2026-11-07,
                // on the wind: below the map, not inside it).
                if searchOpen && !drawable.isEmpty {
                    CadastreSearchBar(text: $searchText, search: runSearch, close: closeSearch,
                                      here: (people.user?.isOperator ?? false) ? nil : { searchHere() })
                }
                map(response, drawable: drawable)
                    .mapFrame(fullScreen: mapFullScreen || drawable.isEmpty)
                // Select mode's one row, under the map (owner, 2026-12-19:
                // «the whole pop up is not needed, just have a new row
                // beneath the map appear with two buttons») — in full screen
                // too, or a selection there could not be exported.
                if let selection = fbSelection { selectionRow(selection) }
                if !mapFullScreen {
                    if mode.showsSownFallow && !drawable.isEmpty { legend }
                    // The vegetation indices are the precise map's: the photo
                    // has no index tiles over it.
                    if mode == .precise && !drawable.isEmpty { indexControls }
                    parcelList(response, drawable: drawable)
                }
            }
            // The page's own colour behind the framed map: the gap round the
            // frame showed the window's black.
            .background(Palette.Surface.page)
        }
    }

    // MARK: - Map

    /// For the mode that colours a parcel by crop state — simplified — where
    /// the fill is the only thing on screen saying which fields are sown. The precise view has the vegetation indices and their
    /// own legend, and paints every parcel alike, so a sown/fallow key there
    /// would explain a distinction it does not draw.
    private var legend: some View {
        HStack(spacing: 16) {
            swatch(Palette.Map.sownFill, "Засят", dashed: false)
            swatch(Palette.Map.fallowFill, "Угар", dashed: true)
            Spacer()
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 10)
        .solidBar(hairline: .bottom)
        // The swatches ARE the content here; spoken, they are two unlabelled
        // rectangles followed by two words. Said once, as what the key means.
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Легенда: плътно зелено е засят парцел, пунктирано светло е угар.")
    }

    /// The key must track the map. A legend showing a 0.85 tint beside a map
    /// drawing a near-solid fill is a key to a different picture, and it is
    /// exactly the person relying on the key who would be misled.
    private func swatch(_ color: Color, _ label: String, dashed: Bool) -> some View {
        HStack(spacing: 7) {
            RoundedRectangle(cornerRadius: 3)
                // THE SAME OPACITY THE MAP DRAWS. This was 0.85/0.95 against
                // the map's 0.55/0.92 — a key showing a stronger tint than
                // the picture it explains, which is the exact failure the
                // comment above claims to prevent, with the exact number in
                // it. It also ignored Increase Contrast entirely, so the one
                // person relying on the key hardest got the worst match.
                .fill(color.opacity(Palette.Map.fillOpacity(contrast)))
                .frame(width: 14, height: 14)
                .overlay(
                    RoundedRectangle(cornerRadius: 3)
                        .strokeBorder(
                            dashed ? Palette.Map.fallowStroke : Palette.Map.sownStroke,
                            // Width tracks the map. The DASH deliberately
                            // does not: `Palette.Map.dash` is [7, 5], and a
                            // 14pt swatch is 12 points of perimeter per side
                            // — one dash and a gap, which reads as a solid
                            // line and destroys the very distinction the
                            // dash exists to carry. Scaled to keep the
                            // MEANING, which is what the key is for.
                            style: StrokeStyle(
                                lineWidth: Palette.Map.strokeWidth(contrast) * 0.6,
                                dash: dashed ? [3, 2] : []
                            )
                        )
                )
            Text(label).font(.footnote).foregroundStyle(.primary)
        }
    }

    @ViewBuilder
    private func map(_ response: ParcelsResponse, drawable: [Parcel]) -> some View {
        if drawable.isEmpty {
            EmptyState(
                "Няма очертания",
                icon: "map",
                message: "Парцелите съществуват, но нямат географски очертания."
            )
        } else {
            // ONE map view for all three modes, differing by `shape` and
            // `base`. Two views in an if/else would give SwiftUI different
            // structural identity, tearing down the MKMapView and re-firing
            // the index refresh on every switch.
            //
            // No index tiles under the rectangles. Earth Engine clips each
            // tile to the TRUE parcel shape, so beneath a box the colour
            // would stop at the field's real edge and the corners stay bare —
            // which reads as "the data ends here" rather than as a
            // simplification.
            SatelliteParcelMap(
                parcels: drawable,
                region: mapRegion(for: mode),
                base: mode == .orthophoto ? .orthophoto : .apple,
                blocks: mode == .orthophoto ? ortho.blocks : [],
                onRegionChange: { region in
                    if mode == .orthophoto { ortho.showBlocks(in: region) }
                },
                onVisibleRegion: { [windRegion] area in windRegion.area = area },
                overlayLocked: windOnMap,
                tileTemplate: mode == .precise ? indices.tiles?.tileUrl : nil,
                shape: mode == .simplified ? .boundingBoxes : .outlines,
                contrast: contrast,
                camera: camera,
                onTap: { tapped($0) },
                // Any ФБ, the farm's or not (owner, 2026-12-08, #747); never
                // for a MECHANISATOR, whom the server keeps off the cadastre.
                onBlockTap: mode == .orthophoto && !(people.user?.isOperator ?? false)
                    ? { block in
                        // In select mode a tap adds or removes it (#796).
                        if fbSelection != nil { fbSelection?.toggle(block) } else { blockShown = block }
                    } : nil,
                // Holding a ФБ starts select mode for a СЕУ pack (#796);
                // `onPointLongPress` below decides first, since markers (#805).
                onBlockLongPress: offersBlockSelection ? { startSelection(with: $0) } : nil,
                selectedBlocks: fbSelection?.ids ?? [],
                blocksFirst: fbSelection != nil,
                showsDeviceLocation: deviceLocation.access == .allowed,
                found: search.results.compactMap(\.found),
                markers: markers.shown,
                onMarkerTap: { markerOpen = $0 },
                onPointLongPress: { coordinate, block in held(coordinate, on: block) }
            )
            .overlay(alignment: .bottom) { FarmMarkerUndoBar(store: markers) }
            .animation(.default, value: markers.pendingRemoval)
            .task { await markers.load() }
            .overlay {
                if windOnMap, let field = windField {
                    // Clouds and rain under the wind (owner, 2026-11-07).
                    ZStack {
                        CloudLayer(field: field, hour: windHour,
                                   area: { [windRegion] in windRegion.area },
                                   onImagery: true)
                        PressureLayer(field: field, hour: windHour, area: { [windRegion] in windRegion.area })
                        WindFlowLayer(wind: WindVectors(field, hour: windHour),
                                      area: { [windRegion] in windRegion.area }, particles: windParticles,
                                      halo: true)
                    }
                }
            }
            .overlay(alignment: .bottomTrailing) {
                // The next parcel first and «Цял екран» last (owner, 2026-12-26).
                VStack(spacing: 0) {
                    // Its padding is for the foot of a column, where the
                    // other maps have it; here the next disc brings the gap.
                    targetButton(drawable)
                        .padding(.bottom, -16)
                    windToggle
                    MapLocationButton { centre(on: $0) }
                    fullScreenToggle
                }
            }
            // At the TOP: the bottom corners are the buttons' and Apple's
            // legal link's, which must stay visible. The search's magnifier
            // takes the empty top-right corner (owner, 2026-12-03: on the
            // map, not in the bar, which is full and would cut a long block
            // name), in one row with the footer so the two never overlap.
            .overlay(alignment: .top) {
                HStack(alignment: .top, spacing: 0) {
                    VStack(alignment: .leading, spacing: 0) {
                        if mode == .orthophoto { orthophotoInfo }
                        StandingInLabel(parcels: drawable)
                    }
                    Spacer(minLength: 0)
                    // The magnifier's footprint, there with or without it:
                    // ✨ sits under it in full screen, clear of the
                    // bottom-right column of map buttons (owner, 2026-12-20);
                    // in the page it keeps the page's corner, below the map
                    // (owner, 2026-12-21, #868).
                    ZStack(alignment: .topTrailing) {
                        Color.clear
                            .frame(width: 64, height: 64)
                            .placesAssistantBelow(mapFullScreen)
                            .accessibilityHidden(true)
                        if !searchOpen { searchToggle }
                    }
                }
            }
            .showsDeviceLocation()
            .task { await indices.refreshIfNeeded() }
            // The farm's flight date, and the blocks for where the map
            // opens: a pan reads them again (`onRegionChange`).
            .task(id: mode) {
                guard mode == .orthophoto else { return }
                if let box = response.bounds ?? location.boundsJson {
                    // The farm first, so the blocks have it to fall back on.
                    let farm = OrthophotoAPI.Box(box)
                    ortho.showBlocks(in: mapRegion(for: .orthophoto), farm: farm)
                    await ortho.loadCoverage(farm)
                } else {
                    ortho.showBlocks(in: mapRegion(for: .orthophoto))
                }
            }
        }
    }

    /// The «i» in the corner (owner, 2026-12-06, #731): the source lines
    /// were printed over the photo, a box of text across the corner of the
    /// map. They are a tap away now, in a popover over the button.
    ///
    /// The photo's source is still one tap from the map, which is what the
    /// МЗХ permission asks of an attribution (#579); the button says so.
    private var orthophotoInfo: some View {
        Button {
            orthoInfoOpen = true
        } label: {
            Image(systemName: "info.circle")
                .font(.title3)
                .foregroundStyle(Palette.Field.text)
                .padding(6)
                .background(Palette.Surface.page.opacity(0.9), in: Circle())
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(4)
        .accessibilityLabel(OrthoInfoWords.label)
        .accessibilityInputLabels(A11y.spokenNames(OrthoInfoWords.label, "Информация", "Info"))
        .popover(isPresented: $orthoInfoOpen) {
            orthophotoFooter
                .presentationCompactAdaptation(.popover)
        }
    }

    /// Whose photo it is and when it was taken, as a ДФЗ map prints it, and
    /// why no blocks show when the map is out too far for them.
    private var orthophotoFooter: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(ortho.coverage?.footer ?? OrthoCoverage(year: nil, flightDate: nil, attribution: nil).footer)
            // The blocks' own year (#569): it can differ from the photo's.
            if !ortho.blocks.isEmpty, let year = ortho.blocksYear {
                Text(OrthoBlocks.footer(year: year))
            }
            if ortho.tooFarOut {
                Text("Приближете, за да видите физическите блокове.")
            } else if ortho.truncated {
                Text("Показани са част от блоковете — приближете картата.")
            }
        }
        .font(.footnote)
        .foregroundStyle(.primary)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: 300, alignment: .leading)
        .padding(14)
        .accessibilityElement(children: .combine)
    }

    /// Cycle to the next mode, and move the camera to match.
    ///
    /// THE CAMERA HAS TO BE TOLD. One map view serves both modes, so a
    /// toggle is not a rebuild, and `region` is read only when the view is
    /// first made — deliberately, since honouring it on every update would
    /// undo the farmer's zoom each time they tapped an index chip. Without
    /// this command the shapes would change under an unchanged camera and
    /// "zoomed in versus zoomed out" would not happen at all.
    ///
    /// A method rather than a closure in the toolbar so that the action can
    /// be invoked from somewhere other than the button — which is the only
    /// way this path gets exercised outside a human thumb.
    ///
    /// While a search is on, the camera STAYS on the result it is at: the
    /// farmer switched to the photo to look at that parcel, not to be sent
    /// back to the whole block (#711).
    private func cycleMode() {
        storedMode = mode.next(in: modes)
        cameraTick += 1
        camera = .init(tick: cameraTick, region: focusedResult?.region ?? mapRegion(for: mode))
    }

    // MARK: - Full screen (owner, 2026-12-19)

    /// «Цял екран» and back: the map over the whole screen, then into its
    /// framed place in the page again. The foot of the column of discs.
    private var fullScreenToggle: some View {
        Button {
            withAnimation(.snappy) { mapFullScreen.toggle() }
        } label: {
            Image(systemName: mapFullScreen ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right")
                .foregroundStyle(Palette.Field.text)
                .mapDisc()
        }
        .buttonStyle(.plain)
        .padding(16)
        .accessibilityLabel(mapFullScreen ? ParcelMapWords.exitFullScreen : ParcelMapWords.fullScreen)
        .accessibilityInputLabels(A11y.spokenNames(mapFullScreen ? ParcelMapWords.exitFullScreen : ParcelMapWords.fullScreen,
                                                   "Цял екран", "Full screen"))
    }

    // MARK: - The wind on the map (owner, 2026-11-07)

    /// Above «Моето местоположение», in the same disc: the wind on, then off.
    /// Shown once the block has a centre, as «Вятър» is.
    @ViewBuilder
    private var windToggle: some View {
        if weatherCentre != nil {
            Button {
                windOnMap.toggle()
                windPlaying = false
                if windOnMap { Task { await loadWind() } }
            } label: {
                Image(systemName: windOnMap ? "wind.circle.fill" : "wind")
                    .foregroundStyle(windOnMap ? Palette.Gold.text : AnyShapeStyle(Palette.Field.text))
                    .mapDisc()
            }
            .buttonStyle(.plain)
            .padding([.horizontal, .top], 16)
            .accessibilityLabel("Вятър на картата")
            .accessibilityValue(windOnMap ? "включен" : "изключен")
            .accessibilityInputLabels(A11y.spokenNames("Вятър на картата", "Вятър", "Wind"))
        }
    }

    /// The field, once per opening (Open-Meteo's, kept half an hour), and
    /// the streaks born over what the map shows.
    private func loadWind() async {
        guard windField == nil else { return }
        do {
            let field = try await WindFieldSources.current.field()
            windParticles.reset(latitudes: field.latitudes, longitudes: field.longitudes)
            windRegion.area = MapArea(region: mapRegion(for: mode))
            windHour = WindVectors.hourNow(field)
            windField = field
            windFailed = false
        } catch {
            windFailed = true
        }
    }

    /// «Вятър сега: 4,2 м/с от ЮЗ» (or «Вятър в 14 ч» for a later hour) at
    /// the block's centre, and its sky; or, failing, one Bulgarian sentence.
    @ViewBuilder
    private var windNow: some View {
        VStack(alignment: .leading, spacing: 2) {
            if windFailed {
                Text("Вятърът не може да се зареди в момента.")
            } else if let field = windField, let centre = weatherCentre,
                      let wind = WindVectors(field, hour: windHour)
                        .speedAndFrom(latitude: centre.latitude, longitude: centre.longitude) {
                let when = windHour == WindVectors.hourNow(field) || !field.hours.indices.contains(windHour)
                    ? "Вятър сега" : "Вятър в \(BgDate.hourMark(field.hours[windHour]))"
                Text("\(when): \(WeatherWords.speed(wind.speed)) от \(WeatherWords.compass(wind.from))")
                    .font(.subheadline.weight(.semibold))
                    .accessibilityLabel("\(when): \(WeatherWords.speed(wind.speed)) от \(WeatherWords.compassSpoken(wind.from))")
                if let sky = CloudGrid(field, hour: windHour)?
                    .at(latitude: centre.latitude, longitude: centre.longitude) {
                    Text(CloudLook.words(cover: sky.cover, rain: sky.rain).capitalizedFirst)
                        .font(.subheadline)
                }
            } else {
                ProgressView().accessibilityLabel("Зареждане на вятъра")
            }
        }
        .padding(.vertical, 4)
    }

    /// Under the map, in the list, while the wind is on: ▶ and the hour's slider, the
    /// legend, and the data's source. The 48 hours a low takes to cross the
    /// country, an hour every half second.
    private func windControls(_ field: WindField) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                // BORDERLESS, each control its own target: in a list row the
                // default style makes the whole row one button, and ▶ opened
                // Open-Meteo's page in Safari (measured in A11yShots).
                Button { windPlaying.toggle() } label: {
                    Image(systemName: windPlaying ? "pause.fill" : "play.fill")
                        .frame(width: 44, height: 44)
                }
                .buttonStyle(.borderless)
                .accessibilityLabel(windPlaying ? "Пауза" : "Пусни")
                .accessibilityInputLabels(windPlaying ? A11y.spokenNames("Пауза", "Pause")
                                                      : A11y.spokenNames("Пусни", "Play"))
                VStack(alignment: .leading, spacing: 2) {
                    if field.hours.indices.contains(windHour) {
                        Text(WindMapWords.hourText(field.hours[windHour]))
                            .font(.subheadline.weight(.semibold))
                    }
                    Slider(value: Binding(get: { Double(windHour) }, set: { windHour = Int($0.rounded()) }),
                           in: 0...Double(max(field.hours.count - 1, 1)), step: 1)
                        .tint(Palette.accent)
                        .accessibilityLabel("Час")
                        // The hour, and the centres VoiceOver cannot see.
                        .accessibilityValue(A11y.sentence(
                            [field.hours.indices.contains(windHour) ? WindMapWords.hourText(field.hours[windHour]) : nil]
                            + (field.pressure.indices.contains(windHour)
                               ? PressureAnalysis.centres(field.pressure[windHour], latitudes: field.latitudes,
                                                          longitudes: field.longitudes).map(WindMapWords.centreSpoken)
                               : [])))
                }
            }
            WindLegend()
            Link("Данни: Open-Meteo.com (CC BY 4.0)", destination: URL(string: "https://open-meteo.com")!)
                .font(.caption2)
                .buttonStyle(.borderless)
                .accessibilityInputLabels(A11y.spokenNames("Open-Meteo"))
        }
        .padding(.vertical, 4)
        .task(id: windPlaying) { await playWind(field) }
    }

    /// ▶: an hour every half second from the slider's hour to the end, then
    /// it stops; from the end, it starts over.
    private func playWind(_ field: WindField) async {
        guard windPlaying else { return }
        if windHour >= field.hours.count - 1 { windHour = 0 }
        while windPlaying, windHour < field.hours.count - 1 {
            try? await Task.sleep(for: .milliseconds(500))
            guard !Task.isCancelled, windPlaying else { return }
            windHour += 1
        }
        windPlaying = false
    }

    /// «Времето» for where the map is looking (owner, 2026-11-16: "the
    /// weather at the map's current view, not one for all locations"): the
    /// visible region's centre at the tap, named by the parcel under it, or
    /// as the map's centre. The block's centre only before the map has
    /// reported a region.
    private func weatherPoint() -> WeatherPoint? {
        let visible = windRegion.region
        let reported = visible.center.latitude != WindGrid.bulgaria.center.latitude
            || visible.center.longitude != WindGrid.bulgaria.center.longitude
        guard let centre = reported ? visible.center : weatherCentre else { return nil }
        let parcels = store.state.value?.parcels.filter(\.isDrawable) ?? []
        return WeatherPoint.mapCentre(centre, parcels: parcels, block: location.name)
    }

    /// The block's centre, for its weather: the middle of its drawn parcels,
    /// or of its bounds; nil when it has neither.
    private var weatherCentre: CLLocationCoordinate2D? {
        let response = store.state.value
        let drawable = response?.parcels.filter(\.isDrawable) ?? []
        return (MKCoordinateRegion(fitting: drawable) ?? (response?.bounds ?? location.boundsJson)?.region)?.center
    }

    /// Where each mode opens.
    ///
    /// PRECISE is unchanged: the server's bounds when it sent any, then the
    /// location's own, then the parcels, then Bulgaria. Both boxes are
    /// [minLon, minLat, …] and both are read through `BoundingBox`'s NAMED
    /// fields — never positionally, which is how a camera ends up in the Red
    /// Sea.
    ///
    /// SIMPLIFIED frames the parcels themselves, which is tighter than the
    /// farm's holding bounds by construction and needs no invented zoom
    /// number. Where a location has no server bounds the two are the same
    /// expression and the toggle will not appear to move the camera — that is
    /// honest rather than broken, since there is nothing else to frame.
    private func mapRegion(for mode: ParcelMapMode) -> MKCoordinateRegion {
        let response = store.state.value
        let drawable = response?.parcels.filter(\.isDrawable) ?? []
        if mode == .simplified, let fitted = MKCoordinateRegion(fitting: drawable) {
            return fitted
        }
        return (response?.bounds ?? location.boundsJson)?.region
            ?? MKCoordinateRegion(fitting: drawable)
            ?? .bulgaria
    }

    // MARK: - Tap


    /// The parcel's history, with «Ново мероприятие» on it for this block.
    /// Every role: the history is a read, and the button there keeps the
    /// write's own gate.
    private func openHistory(_ parcel: Parcel) {
        pushRoute(.parcelHistory(parcelID: parcel.id, parcelName: parcel.title,
                                 recordIn: ParcelInBlock(locationID: location.id, parcel: parcel)))
    }

    /// The satellite map hands over everything under the finger.
    ///
    /// One parcel opens straight through — an unambiguous tap must not cost
    /// a farmer an extra screen. Several means the finger landed where two
    /// shapes cross, which on the simplified map is ordinary, and the only
    /// person who knows which field was meant is holding the phone.
    private func tapped(_ parcels: [Parcel]) {
        if parcels.count == 1 {
            openHistory(parcels[0])
        } else if parcels.count > 1 {
            choosing = ParcelChoice(parcels: parcels)
        }
    }

    // MARK: - Target

    /// Walks the fields, one press at a time — the web's «Намери моето поле».
    ///
    /// ON THE MAP, not in the toolbar. The trailing bar slot already holds
    /// the mode toggle, and the title beside it is a principal item put there
    /// because Bulgarian titles truncate when the bar mis-measures them; a
    /// second glyph would eat what is left of that budget. It is not in the
    /// control bar under the map either, because that bar does not render at
    /// all where Earth Engine is unconfigured, and this button has nothing to
    /// do with the indices.
    ///
    /// Bottom-trailing because bottom-leading is Apple's attribution, which
    /// must not be covered, and because that is where a thumb is.
    /// «Моето местоположение» (#492): the camera to the phone, nothing else.
    private func centre(on coordinate: CLLocationCoordinate2D) {
        cameraTick += 1
        camera = .init(tick: cameraTick, region: .around(coordinate))
    }

    /// The block's parcels — or, while a search has found something to show,
    /// its results in the typed order (#711). Clearing the search gives the
    /// button back to the parcels.
    @ViewBuilder
    private func targetButton(_ drawable: [Parcel]) -> some View {
        if search.isActive {
            ParcelTargetButton(parcelCount: search.drawable.count, walk: .results) { focusNextResult() }
        } else {
            ParcelTargetButton(parcelCount: drawable.count) { focusNext(drawable) }
        }
    }

    /// Camera only — no selection, no sheet — matching the web.
    ///
    /// Cycles the DRAWABLE parcels rather than all of them. A parcel with no
    /// outline is in the list and not on the map, so a press that framed it
    /// would move the camera to nothing.
    private func focusNext(_ drawable: [Parcel]) {
        guard let next = ParcelFocus.next(after: focusedID, in: drawable) else { return }
        // Advance the focus even when the camera cannot be built, which is
        // the web's behaviour and the right one: a parcel whose geometry is
        // degenerate would otherwise trap the button on itself forever, and
        // pressing again would keep failing on the same field.
        focusedID = next.id
        guard let region = MKCoordinateRegion(fitting: [next]) else { return }

        cameraTick += 1
        camera = .init(tick: cameraTick, region: region)

        // The camera move IS the effect, and MKMapView exposes none of it to
        // VoiceOver. Said in the same order and the same words as the
        // parcel's own row, so the two do not describe one field differently.
        AccessibilityNotification.Announcement(A11y.sentence([
            ParcelFocus.position(of: next, in: drawable),
            next.name,
            CommodityName.freeText(next.cropType),
            next.areaHa.map { Area(hectares: $0).spoken },
        ])).post()
    }

    // MARK: - Search by number (#711, owner 2026-12-03)

    /// The magnifier in the map's top-right corner, the one way in.
    private var searchToggle: some View {
        Button { searchOpen = true } label: {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(Palette.Field.text)
                .mapDisc()
        }
        .buttonStyle(.plain)
        .padding(10)
        .accessibilityLabel(CadastreSearchWords.open)
        .accessibilityHint(CadastreSearchWords.openHint)
        .accessibilityInputLabels(A11y.spokenNames(CadastreSearchWords.open, "Търсене", "Search"))
    }

    /// Search — or, with nothing typed, as the field's own clear button
    /// leaves it, end the search and keep the bar open to type again.
    private func runSearch() {
        guard searchText.recorded != nil else {
            endSearch()
            return
        }
        searchAsked = SearchAsked(text: searchText, press: (searchAsked?.press ?? 0) + 1)
    }

    /// «Имоти тук» (#806; owner 2026-12-21): the part of the map on screen,
    /// as the map last reported it — never the phone's position, which is
    /// not sent. The text typed stays as it was, unsearched.
    private func searchHere() {
        let region = windRegion.region
        let area = CadastreArea(centre: region.center.latitude, region.center.longitude,
                                latitudeSpan: region.span.latitudeDelta, longitudeSpan: region.span.longitudeDelta)
        searchAsked = SearchAsked(text: "", press: (searchAsked?.press ?? 0) + 1, area: area,
                                  cut: CadastreArea.isCut(latitudeSpan: region.span.latitudeDelta,
                                                          longitudeSpan: region.span.longitudeDelta))
    }

    /// «Затвори»: the bar goes, and the button walks the parcels again.
    private func closeSearch() {
        searchOpen = false
        searchText = ""
        endSearch()
    }

    private func endSearch() {
        searchAsked = nil
        searchAnswered = nil
        search.clear()
        focusedResultID = nil
    }

    /// One press of Search, in its two parts: the farm's, shown at once,
    /// then the cadastre's. Run again each time the map comes back on
    /// screen, where it searches only for a press not yet answered, and asks
    /// the cadastre only for what it has not answered yet.
    private func answer(_ asked: SearchAsked) async {
        if asked != searchAnswered, let area = asked.area {
            focusedResultID = nil
            await search.searchArea(area, cut: asked.cut)
            guard !Task.isCancelled, search.phase == .done, let outcome = search.outcome else { return }
            searchAnswered = asked
            showFound(outcome)
            return
        }
        if asked != searchAnswered {
            focusedResultID = nil
            await search.search(asked.text, in: location, parcels: store.state.value?.parcels ?? [],
                                national: !(people.user?.isOperator ?? false))
            guard !Task.isCancelled, search.phase == .done, let outcome = search.outcome else { return }
            searchAnswered = asked
            showFound(outcome)
        }
        guard search.isChecking else { return }
        await search.checkCadastre()
        guard !Task.isCancelled, !search.isChecking, let outcome = search.outcome else { return }
        showFound(outcome)
    }

    /// After each part of a search, the farm's and then the cadastre's: the
    /// camera to the first result while it is on none of them, and what was
    /// found said as well as shown, so VoiceOver is never left with silence.
    ///
    /// A LATER PART NEVER MOVES THE CAMERA OFF A RESULT. The farm's answer
    /// came first and the farmer may be looking at it; the cadastre's
    /// parcels join the list in the typed order, and the button reaches them.
    /// Then — or with nothing to jump to — the notes are said instead.
    private func showFound(_ outcome: CadastreOutcome) {
        let checking = outcome.isChecking ? CadastreSearchWords.checking(outcome.checking) : nil
        if search.isActive, focusedResult == nil {
            focusNextResult(leading: [CadastreSearchWords.summary(outcome), checking]
                .compactMap { $0 }.joined(separator: " "))
        } else {
            let parts = [CadastreSearchWords.summary(outcome)] + CadastreSearchWords.notes(outcome).map(Optional.some)
                + [checking]
            // QUEUED behind what is being said, not over it: when the
            // cadastre answers, the farm's jump — the first result, said in
            // full — may still be speaking, and is the part worth hearing.
            var said = AttributedString(parts.compactMap { $0 }.joined(separator: " "))
            said.accessibilitySpeechAnnouncementPriority = .low
            AccessibilityNotification.Announcement(said).post()
        }
    }

    /// The result after the one the button last jumped to, in the typed
    /// order: the first, straight after a search.
    private func focusNextResult(leading: String? = nil) {
        let results = search.drawable
        guard let next = ParcelFocus.next(after: focusedResultID, in: results) else { return }
        focus(on: next, in: results, leading: leading)
    }

    /// The camera to one result, said aloud as the parcels are: its place in
    /// the list, its number and where it is, and the farm's own crop and
    /// area — after `leading`, the search's summary, on the jump a search
    /// ends with.
    // MARK: - ФБ select mode (#796)

    /// The farm's files, for whoever may download them (agri-saas #3877).
    private var offersExport: Bool { people.user?.mayExport ?? true }

    /// Selecting ФБ leads only to the СЕУ pack, so without the export there is
    /// nothing to select them for. On the orthophoto, and never for a
    /// MECHANISATOR.
    private var offersBlockSelection: Bool {
        mode == .orthophoto && !(people.user?.isOperator ?? false) && offersExport
    }

    /// A hold on the map (#805): a marker, the ФБ selection, or the question
    /// between them — `MarkerHold` decides.
    private func held(_ coordinate: CLLocationCoordinate2D, on block: OrthoBlock?) {
        let onBlock = offersBlockSelection && block != nil
        switch MarkerHold.outcome(onBlock: onBlock, mayAdd: people.user?.mayWrite ?? true, remembered: holdChoice) {
        case .addMarker: newMarkerAt = MarkerPoint(coordinate: coordinate)
        case .pickBlock: if let block { startSelection(with: block) }
        case .ask:
            if let block {
                holdAsked = HeldBlock(coordinate: coordinate, block: block)
                askingHold = true
            }
        case .nothing: break
        }
    }

    private func startSelection(with block: OrthoBlock) {
        if fbSelection == nil { fbSelection = FbSelection(block) } else { fbSelection?.add(block) }
        AccessibilityNotification.Announcement(FbSelectionWords.count(fbSelection?.count ?? 1)).post()
    }

    private func endSelection() {
        fbSelection = nil
        fbPending = nil
    }

    /// A search result in select mode: a ФБ goes in as it is; a parcel or a
    /// cadastral number brings in the ФБ under its middle, now if the map has
    /// it, else once the blocks there arrive.
    private func select(from result: CadastreResult) {
        if case .block(let block) = result.source {
            fbSelection?.add(block)
            return
        }
        guard let ring = result.geometry?.firstRing, !ring.isEmpty else { return }
        let middle = CLLocationCoordinate2D(latitude: ring.map(\.latitude).reduce(0, +) / Double(ring.count),
                                            longitude: ring.map(\.longitude).reduce(0, +) / Double(ring.count))
        fbPending = middle
        resolvePendingBlock()
    }

    private func resolvePendingBlock() {
        guard let point = fbPending, fbSelection != nil,
              let block = ortho.blocks.first(where: { $0.contains(point) }) else { return }
        fbSelection?.add(block)
        fbPending = nil
    }

    /// Select mode's row under the map: «Изтегли за СЕУ (N)» and «Отказ».
    private func selectionRow(_ selection: FbSelection) -> some View {
        HStack(spacing: 10) {
            Button {
                fbExport = FbExport(blocks: selection.blocks)
            } label: {
                Text(FbSelectionWords.export(selection.count)).frame(maxWidth: .infinity)
            }
            .prominentButton()
            .disabled(selection.isEmpty)
            .accessibilityHint(selection.isFull ? FbSelectionWords.full : FbSelectionWords.hint)
            Button(FbSelectionWords.cancel) { endSelection() }
                .buttonStyle(.bordered)
        }
        .font(.subheadline.weight(.semibold))
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .solidBar(hairline: .bottom)
    }

    private func focus(on result: CadastreResult, in results: [CadastreResult], leading: String? = nil) {
        guard let region = result.region, result.isDrawable else { return }
        focusedResultID = result.id
        cameraTick += 1
        camera = .init(tick: cameraTick, region: region)
        var said: [String?] = [ParcelFocus.position(of: result, in: results, noun: "резултат")]
        said += result.parts.map(Optional.some)
        said += [CommodityName.freeText(result.farmParcel?.cropType),
                 result.farmParcel?.areaHa.map { Area(hectares: $0).spoken }]
        let sentence = A11y.sentence(said)
        AccessibilityNotification.Announcement(leading.map { "\($0) \(sentence)" } ?? sentence).post()
    }

    /// The result the camera is on, while the search steers the button.
    private var focusedResult: CadastreResult? {
        guard search.isActive, let id = focusedResultID else { return nil }
        return search.drawable.first { $0.id == id }
    }

    // MARK: - Vegetation indices

    /// The index picker and, when one is drawn, its legend and date.
    ///
    /// Hidden entirely when `isConfigured` is nil or false — a deployment
    /// without Earth Engine has no imagery to offer, and a disabled button is
    /// a promise this screen cannot keep.
    @ViewBuilder
    private var indexControls: some View {
        if indices.isConfigured != false {
            VStack(alignment: .leading, spacing: 10) {
                indexPicker
                if let selected = indices.selected {
                    if indices.isLoading && indices.tiles == nil {
                        ProgressView().controlSize(.small)
                    } else if let failure = indices.failure {
                        Text(failure)
                            .font(.footnote)
                            .foregroundStyle(Palette.secondaryText)
                            .fixedSize(horizontal: false, vertical: true)
                    } else if indices.tiles != nil {
                        legendRamp(selected)
                        acquisition
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .solidBar(hairline: .bottom)
        }
    }

    /// A scrolling row rather than a `Picker`.
    ///
    /// Six options — off plus five indices — is two too many for a segmented
    /// control at any text size, and the first thing a segmented control does
    /// when it runs out of room is truncate the labels. NDVI and NDMI
    /// truncate to the same three letters.
    private var indexPicker: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                indexChip(nil, label: "Без слой")
                ForEach(VegetationIndex.allCases) { index in
                    indexChip(index, label: index.name)
                }
            }
            .padding(.horizontal, 2)
            .padding(.vertical, 2)
        }
        // The row is one VoiceOver container of buttons; without this the
        // horizontal scroll view is announced as a separate stop first.
        .accessibilityLabel("Растителни индекси")
    }

    private func indexChip(_ index: VegetationIndex?, label: String) -> some View {
        let isSelected = indices.selected == index
        return Button {
            Task { await indices.select(index) }
        } label: {
            Text(label)
                .font(.footnote.weight(.medium))
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                // `Palette.accent` rather than `Color.accentColor`, which is
                // the same colour — `AgrentApp` sets `.tint(Palette.accent)` —
                // but says so, and pairs with the foreground below. The
                // unselected fill is the web's neutral badge ground rather
                // than `secondarySystemFill`: it sits on `Surface.bar`, which
                // is solid now, so the composite is one measured colour
                // (`PaletteTokenTests`) instead of a system grey at 16%.
                .background(isSelected ? Palette.Gold.fill : AnyShapeStyle(Palette.Chip.neutralFill),
                            in: Capsule())
                // White on the DARK accent is 2.10:1. A selected index chip
                // in dark mode was the least readable text on a screen used
                // outdoors. See `Palette.onAccent`.
                .foregroundStyle(isSelected ? Palette.onAccent : Color.primary)
                // 44pt TALL. Footnote text with 7pt of padding is about 32pt,
                // and these sit 8pt apart in a horizontal row on a screen used
                // standing in a field. The capsule keeps its drawn size — the
                // frame extends the TARGET, not the paint, so the row does not
                // grow.
                .frame(minHeight: 44)
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
        .accessibilityHint(index.map(\.explanation) ?? "Показва само сателитната снимка")
    }

    /// The colour ramp, with the ends named.
    ///
    /// The gradient is the web's five stops in the web's order, so the same
    /// colour means the same number on both clients. A farmer comparing a
    /// phone in the field against a laptop at home is the reason that has to
    /// hold exactly.
    private func legendRamp(_ index: VegetationIndex) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(index.explanation)
                .font(.footnote)
                .foregroundStyle(Palette.secondaryText)
                .fixedSize(horizontal: false, vertical: true)

            LinearGradient(colors: index.ramp, startPoint: .leading, endPoint: .trailing)
                .frame(height: 10)
                .clipShape(RoundedRectangle(cornerRadius: 3))

            // Ends on one line is the one place here two items share a line,
            // and they can: each is a single short word pinned to its own
            // edge, so neither can grow into the other.
            HStack {
                Text(index.lowLabel)
                Spacer()
                Text(index.highLabel)
            }
            .font(.caption2)
            .foregroundStyle(Palette.secondaryText)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(index.name). \(index.explanation). "
            + "Скала от \(index.lowLabel.lowercased()) до \(index.highLabel.lowercased())")
    }

    /// WHEN THE PICTURE WAS TAKEN, and how long ago.
    ///
    /// The server composites the 30 days ending on the date asked for, and
    /// reaches further back when cloud masking leaves nothing usable — the
    /// first call this app ever made asked for today and got imagery from
    /// three days earlier, with nothing in the response marking it as old.
    ///
    /// So both the date and the age are printed. The date alone is a fact a
    /// person has to do arithmetic on; the age is the part that decides
    /// whether this canopy is worth spraying against. A false-colour field
    /// with no date is a picture that will be read as current, and that is
    /// the failure this screen would cause rather than prevent.
    /// The date on the left, the explainer on the right, one row.
    ///
    /// The bulb is placed opposite the date rather than beside the legend
    /// because the two things a reader questions at this moment are "how
    /// old is this?" and "what am I looking at?" — so the answers to both
    /// sit on the same line, at either end of it.
    @ViewBuilder
    private var acquisition: some View {
        if let selected = indices.selected {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                acquisitionText
                Spacer(minLength: 8)
                Button {
                    explaining = selected
                } label: {
                    Image(systemName: "lightbulb")
                        .font(.footnote)
                        // The GLYPH is 13pt and the glyph is not the target.
                        // A `.plain` button is hit-tested against its label's
                        // bounds, so as drawn this was roughly 10×13pt of
                        // tappable area — on a screen reached in a field, by
                        // a thumb, often in a glove. The frame supplies the
                        // target and `contentShape` is what makes its empty
                        // part tappable at all; without it the transparent
                        // space around the bulb stays dead.
                        //
                        // 32 rather than 44 in height: 44 is the minimum for
                        // a control standing alone, and this one sits in a
                        // row whose height it would otherwise set, pushing
                        // the map up by that difference. The width carries
                        // the rest, and the row is at the bar's edge where
                        // nothing else competes for the touch.
                        //
                        // Trailing-aligned so the bulb stays exactly where it
                        // was drawn — flush with the bar's edge, under the
                        // "Висока" end of the ramp. A centred frame would
                        // push it 16pt inward and break that column for a
                        // change nobody asked for; the target grows inward,
                        // where there is nothing to hit by mistake.
                        .frame(width: 44, height: 32, alignment: .trailing)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(Palette.Gold.text)
                .accessibilityLabel("Какво означава \(selected.name)")
                .accessibilityHint("Отваря обяснение на индекса")
            }
        }
    }

    @ViewBuilder
    private var acquisitionText: some View {
        if let date = indices.acquisitionDate {
            let days = Calendar.current.dateComponents(
                [.day], from: Calendar.current.startOfDay(for: date),
                to: Calendar.current.startOfDay(for: Date())).day ?? 0
            HStack(spacing: 5) {
                Image(systemName: "camera.badge.clock")
                // «Картата», as a parcel's reading can be a newer pass: the
                // server judges cloud over the parcel there and over the
                // whole tile here (#565, owner 2026-11-07).
                Text(days <= 0
                    ? "Картата е заснета днес"
                    : "Картата е заснета на \(BgDate.dayMonth(date)) · преди \(Plural.bg(days, "ден", "дни"))")
                    .fixedSize(horizontal: false, vertical: true)
            }
            .font(.caption)
            // Never `.secondary`. This is the caveat on everything above it,
            // and the one line here that must not read as a footnote.
            .foregroundStyle(days > Staleness.satellitePass ? Palette.warning : Color.primary)
        } else {
            // The server may omit the date. Saying so is the honest answer —
            // an undated overlay must not be allowed to pass as a dated one.
            Text("Датата на заснемане е неизвестна.")
                .font(.caption)
                .foregroundStyle(Palette.warning)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: - Parcels

    @ViewBuilder
    private func parcelRow(_ parcel: Parcel) -> some View {
        // A BUTTON, FOR EVERY ROLE.
        //
        // This row is the only route to a parcel's history that does not need
        // a finger on a shape drawn on a map, so for a Switch Control or Full
        // Keyboard user it is not a convenience — it IS the route. It was an
        // `.onTapGesture`, which no focus ring stops on and no activation
        // reaches, whatever traits are declared beside it.
        //
        // `ParcelChooser` already renders this same name/crop/area row as a
        // Button, so this is the app's own pattern. A Button for every role
        // now: it opens the history, which everyone may read (#387).
        Button { openHistory(parcel) } label: { parcelRowContent(parcel) }
            .buttonStyle(.plain)
            // «Преименувай» on a swipe (owner, 2026-11-17, #667), for writers.
            // In a List a swipe action is also one of the row's actions for
            // VoiceOver, Switch Control and Full Keyboard Access, so the
            // gesture is not the only way in.
            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                if people.user?.mayWrite ?? false {
                    Button { renaming = parcel } label: {
                        Label("Преименувай", systemImage: "pencil")
                    }
                    .tint(Palette.accent)
                    .accessibilityInputLabels(A11y.Spoken.rename)
                }
            }
    }

    @ViewBuilder
    private func parcelRowContent(_ parcel: Parcel) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(parcel.title).font(.subheadline.weight(.medium))
                // THREE values on one line, which at accessibility5 gave each
                // of them a few characters: «Пшени / ца · 324,78 / дка». Caught by
                // photographing the screen rather than by reading it.
                MetaRow {
                    // The number the papers carry, beside the farmer's own
                    // name, so the ДНЕВНИК stays recognisable from here.
                    if parcel.nickname != nil {
                        Text(parcel.name)
                        if parcel.cropType != nil || parcel.areaHa != nil { MetaSeparator() }
                    }
                    if let crop = CommodityName.freeText(parcel.cropType) { Text(crop) }
                    if let area = parcel.areaHa {
                        if parcel.cropType != nil { MetaSeparator() }
                        Text(Area(hectares: area).text)
                    }
                    if parcel.hasActiveLease == true {
                        MetaSeparator(); Text("под аренда")
                    }
                    // A PARCEL THE LAST IMPORT DID NOT MENTION.
                    //
                    // It was kept with all its history rather than deleted —
                    // that is what makes a re-import safe — but a boundary
                    // file that has stopped describing one of the farm's
                    // fields is worth knowing about, because the usual reason
                    // is that the field was left out by mistake.
                    if parcel.isAbsentFromLastImport {
                        MetaSeparator()
                        Text("извън последния импорт")
                            .foregroundStyle(Palette.warning)
                    }
                }
                .font(.footnote)
                .foregroundStyle(Palette.secondaryText)
            }
            Spacer()
            if !parcel.isDrawable {
                // Says WHY it is absent from the map. A parcel silently
                // missing reads as lost data — but an outline the server
                // never had is not a fault, so it is stated, not warned
                // about.
                Label("без очертание", systemImage: "questionmark.square.dashed")
                    .labelStyle(.iconOnly)
                    .foregroundStyle(Palette.secondaryText)
            }
        }
        // Up to three `·` separators in one row, so this was the worst of
        // them: "Пшеница middle dot 124 дка middle dot под аренда". Spoken
        // from the values, with the unit said in full — «дка» is read out
        // as three letters, so the audio channel gets «декара».
        // A BUTTON, NOT A TAP GESTURE.
        //
        // This row is the only route to the parcel's history that does not
        // require a finger on a shape drawn on a map — so for a Switch Control
        // or Full Keyboard user it is not a convenience, it is the route. An
        // `onTapGesture` is invisible to both: no focus ring stops on it and
        // no activation reaches it, whatever traits are declared.
        //
        // `ParcelChooser` already renders this same name/crop/area row as a
        // Button, so this is the app's own pattern rather than a new one.
        // Wrapped rather than rebuilt, so the row's layout and its spoken
        // label are untouched.
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        // WHAT IT DOES, not how to do it. A Switch Control user selects and
            // activates; a Full Keyboard user presses space. "Двоен допир" is
            // VoiceOver's gesture and instructing it is wrong for everyone else
            // — the system already announces the right verb per technology.
            .accessibilityHint("Отваря историята на парцела")
        .accessibilityLabel(A11y.sentence([
            parcel.title,
            parcel.nickname.map { _ in "номер \(parcel.name)" },
            CommodityName.freeText(parcel.cropType),
            parcel.areaHa.map { Area(hectares: $0).spoken },
            parcel.hasActiveLease == true ? "под аренда" : nil,
            // The icon carried this and only as an icon label. It belongs in
            // the row's sentence: a parcel absent from the map is the thing
            // an operator most needs told, and it is invisible in a list.
            parcel.isDrawable ? nil : "без географско очертание",
        ]))
    }

    @ViewBuilder
    private func parcelList(_ response: ParcelsResponse, drawable: [Parcel]) -> some View {
        // TOKEN SURFACES, not the grouped-list defaults: the system drew this
        // list on `systemGroupedBackground` — black in dark mode, under a
        // green page everywhere else in the app — with grey cards. Page
        // behind, `Surface.card` rows, and the header in `secondaryText`,
        // because the system's header grey is not a token and was never
        // measured against a page that is not the system's.
        List {
            // The search's answer first: it is what the farmer is doing.
            if search.phase != .idle {
                Section {
                    CadastreSearchRows(store: search, focusedID: focusedResultID) { result in
                        focus(on: result, in: search.drawable)
                        // In select mode a result adds its ФБ (#796).
                        if fbSelection != nil { select(from: result) }
                    }
                } header: {
                    SectionHeader(CadastreSearchWords.header)
                }
            }
            // The wind's words and controls, BELOW the map and not on it
            // (owner, 2026-11-07: "the map becomes too small. The additional
            // info below should appear below the map, not inside of it"):
            // the list's own first section, in its window, so the map keeps
            // its whole height and carries only the wind itself.
            if windOnMap {
                Section {
                    windNow
                        .listRowBackground(Palette.Surface.card)
                    if let field = windField {
                        windControls(field)
                            .listRowBackground(Palette.Surface.card)
                    }
                } header: {
                    SectionHeader("Вятър")
                }
            }
            Section {
                ForEach(response.parcels) { parcel in
                    parcelRow(parcel)
                        .listRowBackground(Palette.Surface.card)
                }
            } header: {
                SectionHeader(Plural.bg(response.parcels.count, "парцел", "парцела"))
            }
            if drawable.count != response.parcels.count {
                RefusalNote(
                    text: "\(response.parcels.count - drawable.count) парцела без очертания не се показват на картата.",
                    icon: "map"
                )
                .listRowBackground(Palette.Surface.card)
            }
        }
        .pageBackground()
        // No scroll-edge shading (iOS 26): this list is the page's only
        // scroll view, so both bars drew their edge effect from it — a black
        // strip under the title bar and over the tab bar, round the framed
        // map, where the page colour should run on (#800).
        .noScrollEdgeEffect()
        // THE WINDOW SCALES WITH THE TEXT IN IT. 260 points was measured
        // against rows at the default size — about four parcels — and it was
        // a constant, so at accessibility5 the same window showed ONE row of
        // a list whose whole job is comparing parcels, inside a scroll view
        // most people never discover is scrollable.
        //
        // Capped, because the map above it is the other half of this screen
        // and a list that grows without limit pushes it off. 520 is roughly
        // the default four rows at the largest size.
        .frame(maxHeight: min(scaledParcelListHeight, 520))
    }
}

/// The orthophoto's «i» (#731).
private enum OrthoInfoWords {
    static let label = "Източник на картата"
}

/// The block map's words for its own controls.
enum ParcelMapWords {
    static let fullScreen = "Цял екран"
    static let exitFullScreen = "Обратно в страницата"
}

extension View {
    /// No iOS 26 scroll-edge shading on this scroll view; nothing before 26.
    @ViewBuilder
    func noScrollEdgeEffect() -> some View {
        if #available(iOS 26.0, *) {
            scrollEdgeEffectHidden(true, for: .all)
        } else {
            self
        }
    }

    /// The block map's place (owner, 2026-12-19: «it needs to have a frame
    /// always»): in the page, a framed card a little over half the screen
    /// tall; full screen, edge to edge.
    func mapFrame(fullScreen: Bool) -> some View {
        modifier(MapFrame(fullScreen: fullScreen))
    }
}

private struct MapFrame: ViewModifier {
    let fullScreen: Bool

    func body(content: Content) -> some View {
        if fullScreen {
            content
                .frame(maxHeight: .infinity)
                .ignoresSafeArea(edges: .bottom)
        } else {
            // An old thin picture frame (owner, 2026-12-19: «A thin map frame,
            // nothing flashy, but still classy»): a fine antique-gold line and
            // a hairline liner just inside it, near-square corners, no glow.
            content
                .containerRelativeFrame(.vertical) { height, _ in height * 0.55 }
                .clipShape(RoundedRectangle(cornerRadius: 3, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                        .strokeBorder(Palette.accent.opacity(0.75), lineWidth: 1.5)
                }
                .overlay {
                    RoundedRectangle(cornerRadius: 2, style: .continuous)
                        .strokeBorder(Palette.accent.opacity(0.35), lineWidth: 0.5)
                        .padding(3.5)
                        .accessibilityHidden(true)
                }
                .padding(.horizontal, 14)
                .padding(.top, 8)
        }
    }
}

/// Paints the UIKit view hosting a pushed page, under its bars and safe areas,
/// in `color` — where a SwiftUI background did not reach on the block map.
private struct HostingBackground: UIViewRepresentable {
    let color: UIColor

    func makeUIView(context: Context) -> Probe {
        let probe = Probe()
        probe.isUserInteractionEnabled = false
        probe.color = color
        return probe
    }

    func updateUIView(_ probe: Probe, context: Context) {
        probe.color = color
        probe.paint()
    }

    final class Probe: UIView {
        var color: UIColor = .clear

        override func didMoveToWindow() {
            super.didMoveToWindow()
            paint()
        }

        /// The nearest view a view controller owns: the page's host.
        func paint() {
            var view = superview
            while let current = view {
                if current.next is UIViewController {
                    current.backgroundColor = color
                    return
                }
                view = current.superview
            }
        }
    }
}
