import SwiftUI

/// A laboratory's report on the paperclip (agri-saas #4012): which block, which
/// parcel, and then that parcel's own form, which reads the paper. The parcel is
/// never guessed from what the report calls the sample.
struct AttachedSoilReport: View {
    let file: AttachedFile
    let onSaved: () -> Void

    @State private var blocks = LocationsStore()
    @State private var parcel: Parcel?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        if let parcel {
            SoilAnalysisSheet(parcelID: parcel.id, parcelName: parcel.title, paper: file, onSaved: onSaved)
                .closesForRoutes()
        } else {
            NavigationStack {
                Group {
                    switch blocks.state {
                    case .loading:
                        ProgressView(AttachmentText.loadingBlocks).frame(maxWidth: .infinity, maxHeight: .infinity)
                    case .failed(let message):
                        ErrorState(message: message) { await blocks.load() }
                    case .loaded(let list, _):
                        // Fields only: a silo has no soil.
                        let fields = list.filter { $0.kind == nil || $0.kind == "FIELD" }
                        PageForm {
                            Section {
                                ForEach(fields) { block in
                                    NavigationLink(block.name) { SoilReportParcels(block: block) { parcel = $0 } }
                                }
                                if fields.isEmpty { Text("Стопанството още няма блок.") }
                            } header: {
                                SectionHeader("От кой блок е пробата")
                            }
                        }
                    }
                }
                .pageBackground()
                .inlineTitle(AttachedForm.soil.title)
                .floatingClose { dismiss() }
            }
            // A link or a notification closes it to show where it leads (#714).
            .closesForRoutes()
            .task { await blocks.load() }
        }
    }
}

private struct SoilReportParcels: View {
    let block: Location
    let pick: (Parcel) -> Void
    @State private var store: ParcelsStore

    init(block: Location, pick: @escaping (Parcel) -> Void) {
        self.block = block
        self.pick = pick
        _store = State(initialValue: ParcelsStore(locationID: block.id))
    }

    var body: some View {
        Group {
            switch store.state {
            case .loading:
                ProgressView("Зареждат се парцелите…").frame(maxWidth: .infinity, maxHeight: .infinity)
            case .failed(let message):
                ErrorState(message: message) { await store.load() }
            case .loaded(let answer, _):
                PageForm {
                    Section {
                        ForEach(answer.parcels) { parcel in
                            ChoiceRow(title: parcel.title, chosen: false) { pick(parcel) }
                        }
                        if answer.parcels.isEmpty { Text("В този блок няма парцели.") }
                    } header: {
                        SectionHeader("От кой парцел е пробата")
                    }
                }
            }
        }
        .pageBackground()
        .inlineTitle(block.name)
        .task { await store.load() }
    }
}
