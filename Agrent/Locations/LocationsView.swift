import SwiftUI

struct LocationsView: View {
    @State private var store = LocationsStore()
    /// Who is offered the import (`SpatialImportAccess`).
    @State private var people = CurrentUserStore.shared
    /// «Импорт на граници» is open (#712).
    @State private var importing = false
    /// «Наклон на улица» is open (agri-saas #3597).
    @State private var streetSlope = false
    /// «Файлове за СЕУ и GPS» for the whole farm is open (agrent-ios #782).
    @State private var exporting = false
    /// Whose farm this is: «Наклон на улица» is the platform farm's only.
    @State private var farms = FarmStore.shared
    /// «Блокове» or «По землища» (agrent-ios #807; owner 2026-12-21: inside
    /// «Карта», not a page of its own). «По землища» first (owner, 2026-12-21,
    /// #843: «This has to be the default option for Map, not Blocks»).
    @State private var mode: LocationsMode = .districts

    enum LocationsMode: Hashable { case blocks, districts }

    private var offersImport: Bool { SpatialImportAccess.offered(to: people.user) }

    var body: some View {
        RoutedStack {
            // `.safeAreaInset`, NOT a VStack.
            //
            // Wrapped in a VStack the List is no longer the scroll view the
            // navigation bar tracks, so a pull-to-refresh drags the whole
            // stack — banner, header and all — down the screen with the
            // rows. The owner described it as pulling the page title along
            // with the contents.
            //
            // As a safe-area inset the banner is chrome: it stays put, and
            // the List underneath is the primary scrollable, which is what
            // makes the refresh gesture behave the way every other iOS app
            // does.
            // Chrome in a VStack above the scrollable — Борса's
            // arrangement, the one confirmed by use. See
            // `JournalListView` for why this is no longer a
            // `safeAreaInset(edge: .top)`.
            VStack(spacing: 0) {
                modePicker
                switch mode {
                case .blocks: content
                case .districts: FieldsByDistrictView()
                }
            }
                .background(Palette.Surface.page)
            .navigationTitle(AppSurface.locations.label)
            .appMenu()
            // «Импорт на граници», top right (owner, 2026-12-03, #712): the
            // rightmost item, as every screen's main action is
            // (`ScreenAction`), and the bar's only trailing one here. Here
            // rather than on a block's map, whose bar already carries
            // «Времето» and the map mode and cuts long block names short; the
            // window asks which block, or makes one.
            //
            // Only for a writer, never a mechanisator (`SpatialImportAccess`),
            // and only once the blocks are known: the window's first choice
            // is made from them, and an unknown list would read as a farm
            // with none.
            .toolbar {
                // The whole farm's packs (agrent-ios #782): a tool, left of
                // «Импорт на граници», which stays rightmost (owner,
                // 2026-11-06). Not in the overflow: that put «Още» after it.
                ToolbarItem(placement: .topBarTrailing) {
                    Button { exporting = true } label: {
                        Label(ExportsWords.title, systemImage: "square.and.arrow.up.on.square")
                    }
                }
                // «Наклон на улица» (agri-saas #3597): a tool rather than this
                // screen's main action, so it sits left of «Импорт на граници»
                // and reads the same for every role there.
                // The platform farm only, for now (owner 2026-12-19).
                if farms.activeFarm?.offersStreetSlope == true {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button(StreetSlopeWords.title, systemImage: "mountain.2") { streetSlope = true }
                            .accessibilityInputLabels(A11y.Spoken.streetSlope)
                    }
                }
                if offersImport, store.state.value != nil {
                    ScreenAction(title: "Импорт на граници", systemImage: "square.and.arrow.down",
                                 spoken: A11y.Spoken.importBoundaries) {
                        importing = true
                    }
                }
            }
            // Re-read when the window says the server's blocks moved (a new
            // block, the parcel counts once the job is done, a create whose
            // reply was lost) and again as it closes. That second read is
            // for the lost reply: the first one was made on the connection
            // that just lost it, and the next window must open on a list
            // that shows the block if it was made (`SpatialImportRun`).
            // Cheap the rest of the time: an unchanged list is a 304
            // (#329), and a failed read leaves the list on screen.
            .sheet(isPresented: $streetSlope) { StreetSlopeSheet() }
            .sheet(isPresented: $exporting) { ExportsSheet(locationID: nil) }
            .sheet(isPresented: $importing, onDismiss: refreshBlocks) {
                SpatialImportView(blocks: store.state.value ?? [], onFinished: refreshBlocks)
            }
            .task {
                if store.state.value == nil { await store.load() }
            }
            .task { _ = await people.load() }
        }
    }

    /// Chrome above the list, as Борса's filters are: the list under it
    /// stays the scroll view the bar tracks.
    private var modePicker: some View {
        Picker("Изглед", selection: $mode) {
            Text(FieldsByDistrictWords.blocks).tag(LocationsMode.blocks)
            Text(FieldsByDistrictWords.districts).tag(LocationsMode.districts)
        }
        .pickerStyle(.segmented)
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .accessibilityInputLabels(A11y.spokenNames("Изглед", FieldsByDistrictWords.districts, "View"))
    }

    private func refreshBlocks() {
        Task { await store.refresh() }
    }

    @ViewBuilder
    private var content: some View {
        switch store.state {
        case .loading:
            ProgressView("Зареждане…").frame(maxWidth: .infinity, maxHeight: .infinity)

        case .failed(let message):
            ErrorState(message: message) { await store.load() }

        case .loaded(let locations, _) where locations.isEmpty:
            // Where a farm's first block comes from, for whoever may make
            // one: the import's «Нов блок» (#712).
            EmptyState(
                "Няма блокове",
                icon: "map",
                message: offersImport
                    ? "Това стопанство още няма въведени блокове. Можете да импортирате "
                      + "файл с границите на парцелите от бутона горе вдясно."
                    : "Това стопанство още няма въведени блокове."
            )

        case .loaded(let locations, _):
            List(locations) { location in
                NavigationLink(value: AppRoute.location(location)) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(location.name).font(.headline)
                        // No kind: every row is a block now (`LocationsAPI.
                        // listPath` asks for FIELD only), and the line used
                        // to print the server's enum, «FIELD», in English.
                        if let count = location.parcelCount {
                            Text(Plural.bg(count, "парцел", "парцела"))
                                .font(.footnote)
                                .foregroundStyle(Palette.secondaryText)
                        }
                    }
                    .padding(.vertical, 2)
                    // `.combine` was here and it read the `·` aloud as
                    // "middle dot". Built from the values instead, and
                    // covering the name too, so the row is one stop rather
                    // than a heading followed by a combined fragment.
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(A11y.sentence([
                        location.name,
                        location.parcelCount.map { Plural.bg($0, "парцел", "парцела") },
                    ]))
                }
                .pageRow()
            }
            .refreshable { await PullToRefresh.bounded { await store.refresh() } }
            .pageBackground()
        }
    }
}
