import SwiftUI

/// «По землища» on «Карта» (agrent-ios #807; owner 2026-12-20/21): the farm's
/// fields in a box per землище for one harvest year — местност, crop, area —
/// «Всички на картата» for each, and «Площи по години» below. Inside «Карта»,
/// not a page of its own (owner, 2026-12-21).
///
/// A field's crop for a year is its «История» record; for the current year
/// with none, its crop today. Every year is reckoned at today's areas, and
/// the screen says so.
struct FieldsByDistrictView: View {
    @State private var store = FieldsByDistrictStore()
    @Environment(\.pushRoute) private var pushRoute

    var body: some View {
        content
            .task { if store.state.value == nil { await store.load(year: nil) } }
    }

    @ViewBuilder
    private var content: some View {
        switch store.state {
        case .loading:
            ProgressView("Зареждане…").frame(maxWidth: .infinity, maxHeight: .infinity)
        case .failed(let message):
            ErrorState(message: message) { await store.load(year: store.year) }
        case .loaded(let report, _):
            List {
                yearPicker(report).formPageRow()
                if report.districts.isEmpty {
                    Text(FieldsByDistrictWords.noFields)
                        .foregroundStyle(Palette.secondaryText)
                        .formPageRow()
                }
                ForEach(report.districts) { district in
                    FormListSection(district.title) {
                        ForEach(district.fields) { field in fieldRow(field) }
                        districtFooter(district)
                    }
                }
                if !report.areasByYear.isEmpty {
                    FormListSection(FieldsByDistrictWords.areasByYear) {
                        ForEach(report.areasByYear) { year in yearRow(year) }
                        Text(FieldsByDistrictWords.todaysAreas)
                            .font(.footnote)
                            .foregroundStyle(Palette.secondaryText)
                    }
                }
                if report.truncated {
                    Text(FieldsByDistrictWords.truncated)
                        .font(.footnote)
                        .foregroundStyle(Palette.secondaryText)
                        .formPageRow()
                }
            }
            .formList()
            .pageBackground()
            .refreshable {
                await APIClient.shared.tryRefreshAgain()
                await store.load(year: store.year)
            }
        }
    }

    /// «Реколта 2026 ⌄»: every year the farm has a record for, and this one.
    private func yearPicker(_ report: FieldsByDistrict) -> some View {
        Menu {
            ForEach(report.years, id: \.self) { year in
                Button {
                    Task { await store.load(year: year) }
                } label: {
                    if year == report.year {
                        Label(FieldsByDistrictWords.harvest(year), systemImage: "checkmark")
                    } else {
                        Text(FieldsByDistrictWords.harvest(year))
                    }
                }
            }
        } label: {
            HStack(spacing: 6) {
                Text(FieldsByDistrictWords.harvest(report.year)).font(.title3.weight(.semibold))
                Image(systemName: "chevron.down").font(.footnote.weight(.semibold))
            }
            .foregroundStyle(Palette.Gold.text)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .contentShape(Rectangle())
        }
        .accessibilityLabel(FieldsByDistrictWords.yearSpoken(report.year))
        .accessibilityHint(FieldsByDistrictWords.yearHint)
        .accessibilityInputLabels(A11y.spokenNames("Реколта", "Година", "Year"))
    }

    static func history(of field: FieldsByDistrict.Field) -> AppRoute {
        .parcelInBlockID(parcelID: field.id, name: field.title, blockID: field.locationId)
    }

    /// Opens the field's history (owner, 2026-12-26).
    private func fieldRow(_ field: FieldsByDistrict.Field) -> some View {
        let crop = FieldsByDistrictWords.crops(field)
        let area = field.areaHa.map { Area(hectares: $0) }
        return Button { pushRoute(Self.history(of: field)) } label: {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(field.title).fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 8)
                        if let area { Text(area.text).foregroundStyle(Palette.secondaryText) }
                    }
                    MetaRow {
                        if let locality = field.locality { Text(locality) }
                        if field.locality != nil { MetaSeparator() }
                        Text(crop)
                    }
                    .font(.footnote)
                    .foregroundStyle(Palette.secondaryText)
                }
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Palette.secondaryText)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(A11y.sentence([field.title, field.locality, crop, area?.spoken]))
        .accessibilityHint("Отваря историята на парцела")
        .accessibilityInputLabels([field.title])
    }

    /// The землище's total, and «Всички на картата».
    private func districtFooter(_ district: FieldsByDistrict.District) -> some View {
        HStack {
            Text(FieldsByDistrictWords.total(Area(hectares: district.areaHa).text))
                .font(.footnote)
                .foregroundStyle(Palette.secondaryText)
            Spacer(minLength: 8)
            Button {
                pushRoute(.districtMap(title: district.title, fieldIDs: district.fields.map(\.id)))
            } label: {
                Text(FieldsByDistrictWords.allOnMap)
                    .foregroundStyle(Palette.Gold.text)
            }
            .buttonStyle(.borderless)
            .fixedSize()
            .accessibilityHint(FieldsByDistrictWords.allOnMapHint(district.title))
        }
    }

    private func yearRow(_ year: FieldsByDistrict.YearArea) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline) {
                Text(String(year.year)).font(.headline)
                Spacer(minLength: 8)
                Text(Area(hectares: year.areaHa).text)
            }
            if !year.crops.isEmpty {
                Text(year.crops.map { "\(CommodityName.freeText($0.crop) ?? $0.crop) \(Area(hectares: $0.areaHa).text)" }
                    .joined(separator: ", "))
                    .font(.footnote)
                    .foregroundStyle(Palette.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Text(FieldsByDistrictWords.noRecord)
                    .font(.footnote)
                    .foregroundStyle(Palette.secondaryText)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// «Всички на картата»: the землище's fields on the treatment map, which
/// already frames a set of fields from several blocks and walks them. A parcel
/// opens its history, from its row or its shape (owner, 2026-12-26).
struct DistrictFieldsMap: View {
    let title: String
    let fieldIDs: Set<String>
    @State private var farm = FarmParcelsStore()
    @Environment(\.pushRoute) private var pushRoute

    /// The same screen as from the block's own map: the parcel in its block, so
    /// «Ново мероприятие» and «Нова задача» are there too.
    static func history(of field: TreatmentPlace.Field) -> AppRoute {
        .parcelHistory(parcelID: field.parcel.id, parcelName: field.parcel.title,
                       recordIn: ParcelInBlock(locationID: field.blockID, parcel: field.parcel))
    }

    var body: some View {
        Group {
            if farm.settled, let blocks = farm.blocks.value {
                let fields = blocks.flatMap { block in
                    (farm.parcels[block.id] ?? []).filter { fieldIDs.contains($0.id) }
                        .map { TreatmentPlace.Field(parcel: $0, blockID: block.id, blockName: block.name) }
                }
                TreatmentMapView(fields: fields, title: title) { pushRoute(Self.history(of: $0)) }
            } else if case .failed(let message) = farm.blocks {
                ErrorState(message: message) { await farm.load() }
            } else {
                ProgressView("Зареждане…").frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .task { await farm.load() }
    }
}

/// A field of «По землища» opened from its row. The report has no outlines, so
/// its block's parcels are read first — cache first, as «Карта» reads them —
/// and then it is the page the block's map opens. A parcel the block no longer
/// lists still has a history, without «Ново мероприятие».
struct ParcelInBlockLinkView: View {
    let parcelID: String
    let name: String
    let blockID: String

    @State private var state: LoadState<ParcelsResponse> = .loading

    var body: some View {
        Group {
            switch state {
            case .loading:
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .accessibilityLabel("Зареждане на парцела")
            case .failed(let message):
                ErrorState(message: message) { await load() }
            case .loaded(let response, _):
                let place = Self.place(parcelID, in: response, blockID: blockID)
                ParcelHistoryView(parcelID: parcelID, parcelName: name, recordIn: place)
                    // The page takes its block once, when it is made. A parcel
                    // newer than the kept copy arrives with the second answer.
                    .id(place == nil)
            }
        }
        .task { if state.value == nil { await load() } }
    }

    static func place(_ parcelID: String, in response: ParcelsResponse, blockID: String) -> ParcelInBlock? {
        response.parcels.first { $0.id == parcelID }.map { ParcelInBlock(locationID: blockID, parcel: $0) }
    }

    private func load() async {
        await CachedResource.loadShowingCacheFirst(LocationsAPI.parcelsPath(blockID)) {
            try await LocationsAPI.decodeParcels(from: $0)
        } publish: { state = $0 }
    }
}

/// The report, read for one year at a time; never kept on the phone.
@MainActor @Observable
final class FieldsByDistrictStore {
    private(set) var state: LoadState<FieldsByDistrict> = .loading
    /// The year last asked for; nil for the current one.
    private(set) var year: Int?

    typealias Load = @Sendable (Int?) async throws -> FieldsByDistrict
    @ObservationIgnored private let read: Load

    init(read: @escaping Load = { try await FieldsReportAPI.load(year: $0) }) {
        self.read = read
    }

    func load(year: Int?) async {
        self.year = year
        do {
            state = .loaded(try await read(year), .fresh)
        } catch {
            // A failed change of year keeps the year on screen.
            if state.value == nil { state = .failed(UserMessage.text(for: error)) }
        }
    }
}

/// Plain Bulgarian (owner, 2026-11-13).
enum FieldsByDistrictWords {
    static let blocks = "Блокове"
    static let districts = "По землища"
    static let areasByYear = "Площи по години"
    static let allOnMap = "Всички на картата"
    static let noRecord = "няма запис"
    static let noFields = "Стопанството още няма полета."
    static let todaysAreas = "Площите за всяка година са по днешната площ на полетата."
    static let truncated = "Стопанството има повече полета, отколкото справката показва."
    static let yearHint = "Избира годината на реколтата"

    static func harvest(_ year: Int) -> String { "Реколта \(year)" }
    static func yearSpoken(_ year: Int) -> String { "Година на реколтата: \(year)" }
    static func total(_ area: String) -> String { "Общо \(area)" }
    static func allOnMapHint(_ district: String) -> String { "Показва полетата в \(district) на картата" }

    /// The field's crops for the year in Bulgarian, «и» between a main and a
    /// catch crop; «няма запис» when none is known.
    static func crops(_ field: FieldsByDistrict.Field) -> String {
        let names = field.crops.map { CommodityName.freeText($0) ?? $0 }
        return names.isEmpty ? noRecord : names.joined(separator: " и ")
    }
}
