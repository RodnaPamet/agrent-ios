import MapKit
import SwiftUI

/// «Парцели в блока»: the cadastre имоти inside one of the farm's fields
/// (owner, 2026-12-07, #743).
///
/// A farm's numbered parcel is often a whole масив or more — measured,
/// «00000.13» is all 118 имоти of масив 13 — so it has no single full number
/// to show. The field keeps its name, and this lists what is inside it, each
/// with its own number, drawn over the field on the map.
///
/// The server decides what is inside (agri-saas #3424: half of the имот
/// within the field's outline), so a neighbour's имот on the edge is not
/// listed. The first look in a settlement starts its download: the screen
/// says so and asks again, as the search does, for as long as
/// `retryBudget` allows.
struct FieldCadastreView: View {
    /// What the map and the screen are of: the farm's field, or a ФБ.
    private let name: String
    private let title: String
    private let outline: ParcelGeometry?

    @State private var store: FieldCadastreStore
    @State private var position: MapCameraPosition
    /// The parcels picked on the map or in the list (owner, 2026-12-08), by
    /// number; «Общо» sums these, or every parcel while none is picked.
    @State private var selected: Set<String> = []
    /// The parcel whose «i» page is open (agri-saas #3474).
    @State private var ownersOf: CadastreParcel?

    init(locationID: String, parcel: Parcel) {
        name = parcel.title
        title = FieldCadastreWords.title
        outline = parcel.geometry
        _store = State(initialValue: FieldCadastreStore(locationID: locationID, parcelID: parcel.id))
        _position = State(initialValue: .region(MKCoordinateRegion(fitting: [parcel]) ?? .bulgaria))
    }

    /// The имоти inside a physical block (ФБ) on the orthophoto map, the
    /// farm's or a neighbour's (owner, 2026-12-08, #747).
    init(block: OrthoBlock) {
        let shape = ParcelGeometry(type: "MultiPolygon", coordinates: block.polygons)
        name = FieldCadastreWords.blockName(block.id)
        title = FieldCadastreWords.blockName(block.id)
        outline = shape
        _store = State(initialValue: FieldCadastreStore(read: { try await CadastreAPI.within(block) }))
        _position = State(initialValue: .region(MKCoordinateRegion(fittingOutlines: [shape]) ?? .bulgaria))
    }

    var body: some View {
        List {
            map
                .listRowSeparator(.hidden)
                .pageRow()
            if case .loaded(let answer) = store.phase, !answer.parcels.isEmpty {
                totalRow(answer.parcels)
                    .pageRow()
            }
            Group {
                switch store.phase {
                case .loading:
                    ProgressView(FieldCadastreWords.loading)
                        .frame(maxWidth: .infinity)
                case .waiting:
                    note(FieldCadastreWords.stillLoading)
                case .failed(let message):
                    note(message)
                case .loaded(let answer):
                    loaded(answer)
                }
            }
            .pageRow()
        }
        .listStyle(.plain)
        .pageBackground()
        .inlineTitle(title)
        .task { await store.load() }
        .sheet(item: $ownersOf) { ParcelOwnersView(parcel: $0) }
    }

    @ViewBuilder
    private func loaded(_ answer: CadastrePrefixAnswer) -> some View {
        if answer.parcels.isEmpty {
            note(answer.state == .noSettlement ? FieldCadastreWords.noSettlement : FieldCadastreWords.none)
        } else {
            SectionTitle(FieldCadastreWords.count(answer.parcels.count))
            ForEach(answer.parcels, id: \.upi) { found in
                let chosen = selected.contains(found.upi)
                HStack {
                Button {
                    toggle(found.upi)
                } label: {
                    HStack {
                        // Marked, not only tinted on the map: the row says
                        // it is picked by shape as well as by colour.
                        Image(systemName: chosen ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(chosen ? Palette.Gold.text : AnyShapeStyle(Palette.secondaryText))
                            .accessibilityHidden(true)
                        Text(found.upi)
                            .font(.body.monospacedDigit().weight(chosen ? .semibold : .regular))
                        Spacer()
                        // Its size (owner, 2026-12-08), worked out from the
                        // outline: the cadastre sends none.
                        if let area = found.geometry.geodesicArea {
                            Text(area.text)
                                .font(.subheadline.monospacedDigit())
                                .foregroundStyle(Palette.secondaryText)
                                .fixedSize()
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(A11y.sentence([found.upi, found.geometry.geodesicArea?.spoken]))
                .accessibilityHint(FieldCadastreWords.rowHint(chosen: chosen))
                .accessibilityAddTraits(chosen ? .isSelected : [])
                // «i» — the parcel's owners (owner, 2026-12-09). Its own
                // borderless button, so a tap here opens the page and does
                // not also pick the row.
                Button {
                    ownersOf = found
                } label: {
                    Label(ParcelOwnersText.infoLabel, systemImage: "info.circle")
                        .labelStyle(.iconOnly)
                        .foregroundStyle(Palette.Gold.text)
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.borderless)
                .accessibilityLabel(A11y.sentence([ParcelOwnersText.infoLabel, found.upi]))
                .accessibilityHint(ParcelOwnersText.infoHint)
                .accessibilityInputLabels(A11y.spokenNames(ParcelOwnersText.title, "Owners", "Info"))
                }
            }
            if answer.truncated {
                note(FieldCadastreWords.truncated)
            }
        }
    }

    /// «Общо» between the map and the list (owner, 2026-12-08): the picked
    /// parcels' size together, or every parcel's while none is picked.
    private func totalRow(_ parcels: [CadastreParcel]) -> some View {
        let total = FieldCadastreRules.total(parcels, selected: selected)
        return HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text(FieldCadastreWords.total).font(.headline)
                if !selected.isEmpty {
                    Text(FieldCadastreWords.picked(selected.count, of: parcels.count))
                        .font(.footnote)
                        .foregroundStyle(Palette.secondaryText)
                }
            }
            Spacer()
            if let total {
                Text(total.text)
                    .font(.headline.monospacedDigit())
                    .fixedSize()
            }
            if !selected.isEmpty {
                Button(FieldCadastreWords.clear) { selected = [] }
                    .font(.footnote)
                    .buttonStyle(.borderless)
                    .tint(Palette.accent)
            }
        }
        .padding(.vertical, 6)
        .accessibilityElement(children: .combine)
    }

    private func toggle(_ upi: String) {
        if selected.contains(upi) { selected.remove(upi) } else { selected.insert(upi) }
    }

    private func note(_ text: String) -> some View {
        Text(text)
            .font(.footnote)
            .foregroundStyle(Palette.secondaryText)
            .fixedSize(horizontal: false, vertical: true)
    }

    @MapContentBuilder
    private var fieldOutline: some MapContent {
        let polygons = outline?.mapPolygons ?? []
        ForEach(polygons.indices, id: \.self) { index in
            MapPolygon(polygons[index])
                .foregroundStyle(.clear)
                .stroke(Palette.Map.TaskParcels.marked, lineWidth: 3)
        }
    }

    @MapContentBuilder
    private func imotOutline(_ found: CadastreParcel) -> some MapContent {
        let polygons = found.geometry.mapPolygons
        let chosen = selected.contains(found.upi)
        let tint = Palette.Map.TaskParcels.marked
        ForEach(polygons.indices, id: \.self) { index in
            MapPolygon(polygons[index])
                .foregroundStyle(tint.opacity(chosen ? 0.45 : 0.06))
                .stroke(tint.opacity(0.8), lineWidth: chosen ? 2 : 1)
        }
    }

    /// The field, and every имот found in it; the one chosen in the list
    /// stands out.
    private var map: some View {
        // A tap on a parcel picks it, or puts it back (owner, 2026-12-08).
        // The list below is the same choice for anyone who cannot tap a
        // shape: every row is a toggle.
        MapReader { proxy in
            Map(position: $position) {
                fieldOutline
                ForEach(store.phase.parcels, id: \.upi) { found in
                    imotOutline(found)
                }
            }
            .onTapGesture { point in
                guard let coordinate = proxy.convert(point, from: .local),
                      let hit = FieldCadastreRules.parcel(at: coordinate, in: store.phase.parcels) else { return }
                toggle(hit)
            }
        }
        .mapStyle(.hybrid(elevation: .flat, pointsOfInterest: .excludingAll))
        .frame(height: 260)
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(FieldCadastreWords.mapLabel(name, count: store.phase.parcels.count))
        .accessibilityAddTraits(.isImage)
    }
}

/// Where «Парцели в блока» is pushed from a parcel's screen.
struct FieldCadastreRoute: Hashable {
    let place: ParcelInBlock
}

/// The read behind «Парцели в блока», with the waiting a first look in a
/// settlement needs.
@MainActor
@Observable
final class FieldCadastreStore {
    enum Phase: Equatable {
        case loading
        /// The settlement's archive is downloading on the server.
        case waiting
        case loaded(CadastrePrefixAnswer)
        case failed(String)

        var parcels: [CadastreParcel] {
            if case .loaded(let answer) = self { return answer.parcels }
            return []
        }
    }

    private(set) var phase: Phase = .loading

    typealias Read = @Sendable () async throws -> CadastrePrefixAnswer
    typealias Delay = @Sendable (Int?) -> Duration

    @ObservationIgnored private let read: Read
    @ObservationIgnored private let delay: Delay
    @ObservationIgnored private let retryBudget: Duration

    convenience init(locationID: String, parcelID: String,
                     delay: @escaping Delay = CadastreSearchStore.serverDelay,
                     retryBudget: Duration = .seconds(90)) {
        self.init(read: { try await CadastreAPI.field(locationID: locationID, parcelID: parcelID) },
                  delay: delay, retryBudget: retryBudget)
    }

    init(read: @escaping Read,
         delay: @escaping Delay = CadastreSearchStore.serverDelay,
         retryBudget: Duration = .seconds(90)) {
        self.read = read
        self.delay = delay
        self.retryBudget = retryBudget
    }

    /// Reads, and reads again while the settlement downloads, until it
    /// answers or the budget is spent. Cancelled, it publishes nothing more.
    func load() async {
        var waited = Duration.zero
        while !Task.isCancelled {
            do {
                let answer = try await read()
                guard !Task.isCancelled else { return }
                if !answer.configured {
                    phase = .failed(CadastreSearchWords.reason(.notOffered))
                    return
                }
                switch answer.state {
                case .ok, .noSettlement:
                    phase = .loaded(answer)
                    return
                case .unavailable:
                    phase = .failed(CadastreSearchWords.reason(.unavailable))
                    return
                case .pending:
                    phase = .waiting
                    let pause = delay(answer.retryAfterSeconds)
                    guard waited + pause <= retryBudget else {
                        phase = .failed(CadastreSearchWords.reason(.stillLoading))
                        return
                    }
                    do { try await Task.sleep(for: pause) } catch { return }
                    waited += pause
                }
            } catch {
                guard !Task.isCancelled else { return }
                phase = .failed(CadastreSearchWords.reason(CadastreProblem.from(error)))
                return
            }
        }
    }
}

/// What «Парцели в блока» says, in plain Bulgarian.
enum FieldCadastreWords {
    /// «Парцели в блока» (owner, 2026-12-08): the farm's field is the block
    /// here, and the cadastre's имоти inside it are its parcels.
    static let title = "Парцели в блока"
    static let row = "Парцели в блока"
    static let rowHint = "Показва кадастралните парцели в този блок с пълните им номера"
    static let loading = "Зареждане на парцелите…"
    static let stillLoading = "Кадастърът на това населено място се изтегля. Изчакайте малко."
    static let none = "В блока няма намерени кадастрални парцели."
    static let noSettlement = "Не е ясно в кое населено място е блокът, затова парцелите не могат да бъдат показани."
    static let truncated = "Показани са само част от парцелите в блока."

    /// «ФБ 00000-1365»: a physical block's screen.
    static func blockName(_ id: String) -> String { "ФБ \(id)" }
    static let blockHint = "Показва кадастралните парцели в този физически блок"

    /// «Общо» (owner, 2026-12-08).
    static let total = "Общо"
    static let clear = "Изчисти"

    /// «Избрани: 3 от 118», under «Общо» while something is picked.
    static func picked(_ n: Int, of all: Int) -> String { "Избрани: \(n) от \(all)" }

    static func rowHint(chosen: Bool) -> String {
        chosen ? "Маха го от общата площ" : "Добавя го към общата площ"
    }

    static let parcelNumber = "Номер"
    static let parcelArea = "Площ"

    static func count(_ n: Int) -> String {
        n == 1 ? "1 парцел" : "\(n) парцела"
    }

    static func mapLabel(_ field: String, count found: Int) -> String {
        A11y.sentence(["\(field) на картата", found > 0 ? count(found) : nil])
    }
}

/// What the page picks and sums, from values — so the rules are tests
/// rather than screenshots (owner, 2026-12-08).
enum FieldCadastreRules {
    /// The picked parcels' size together, or every parcel's while none is
    /// picked. Nil when none of them has a usable outline.
    static func total(_ parcels: [CadastreParcel], selected: Set<String>) -> Area? {
        let counted = selected.isEmpty ? parcels : parcels.filter { selected.contains($0.upi) }
        let areas = counted.compactMap(\.geometry.geodesicArea)
        guard !areas.isEmpty else { return nil }
        return Area(hectares: areas.reduce(0) { $0 + $1.wireHectares })
    }

    /// The parcel under a tap: the SMALLEST whose outline holds the point,
    /// where two overlap — the one drawn on top, and the likelier intent.
    static func parcel(at point: CLLocationCoordinate2D, in parcels: [CadastreParcel]) -> String? {
        parcels
            .filter { $0.geometry.contains(point) }
            .min { ($0.geometry.geodesicArea?.decares ?? .infinity) < ($1.geometry.geodesicArea?.decares ?? .infinity) }?
            .upi
    }
}
