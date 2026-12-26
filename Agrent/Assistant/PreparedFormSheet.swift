import SwiftUI

/// One of the daily forms the assistant filled (#907), over the conversation:
/// a task, a note on a field, weeds, a crop season, or the closing of a task.
///
/// Each is the form the person already knows, opened with values in it. The
/// assistant writes nothing: the form's own «Запази» does, with the form's
/// own checks and its own key against a second save.
struct PreparedFormSheet: View {
    let proposal: AssistantProposal
    let onSaved: () -> Void

    var body: some View {
        switch proposal.draft {
        case .task(let fields):
            NewTaskView(seed: fields.seed) { _ in onSaved() }
        case .fieldNote(let fields):
            if let parcel = fields.parcel {
                NewParcelNoteSheet(parcelID: parcel.id, starting: fields.body ?? "", parcelName: parcel.label,
                                   onSaved: onSaved)
            }
        case .weeds(let fields):
            if let parcel = fields.parcel {
                NewWeedObservationSheet(parcelID: parcel.id, starting: fields.starting, onSaved: onSaved)
            }
        case .cropSeason(let fields):
            if let parcel = fields.parcel {
                PreparedCropSeason(parcelID: parcel.id, fields: fields, onSaved: onSaved)
            }
        case .taskClose(let fields):
            if let task = fields.task {
                PreparedTaskPage { TaskLinkView(id: task.id, closing: fields.answers, onClosed: onSaved) }
            }
        case .taskComment(let fields):
            if let task = fields.task {
                PreparedTaskPage { TaskLinkView(id: task.id, commenting: fields.text, onCommented: onSaved) }
            }
        case .listing(let fields):
            NewListingView(starting: fields.starting, onPosted: onSaved)
        case .insurance(let fields):
            if let parcel = fields.parcel {
                PreparedInsuranceRequest(parcel: parcel, starting: fields.starting, onSent: onSaved)
            }
        case .offerRequest(let fields):
            if let offer = fields.offer {
                PreparedOfferRequest(offerID: offer.id, message: fields.message ?? "", onSent: onSaved)
            }
        case .message(let fields):
            PreparedMessageView(fields: fields, onSent: onSaved)
        case .change(let fields):
            switch fields.subject {
            case .task: PreparedTaskEdit(fields: fields, onSaved: onSaved)
            case .expense: PreparedCostEdit(recordID: fields.recordID, changes: fields.changes, onSaved: onSaved)
            case .product: PreparedProductEdit(fields: fields, onSaved: onSaved)
            case .stockCount: PreparedStockCount(fields: fields, onSaved: onSaved)
            case .diaryRecord: PreparedDiaryEdit(fields: fields, onSaved: onSaved)
            case .listing: PreparedListingEdit(fields: fields, onSaved: onSaved)
            }
        case .webForm(let prepared):
            // Saved on the page, which has no way to say so here: its place
            // in the conversation keeps the button.
            if let page = FarmWebAddress.page(prepared.web, farm: FarmPath.openSlug) {
                FarmWebPage(title: prepared.form.title, page: page, draft: prepared.draft)
            }
        case nil, .treatment, .activity, .cost, .stockReceipt:
            // Opened by the conversation itself, each its own way.
            EmptyView()
        }
    }
}

/// «Нова култура», once the field's seasons are read: the form needs them to
/// say that a year already has a crop, and to put a yield on the season it
/// belongs to instead of a second one.
private struct PreparedCropSeason: View {
    let parcelID: String
    let fields: AssistantProposal.CropSeasonFields
    let onSaved: () -> Void

    private var forYield: Bool { fields.yieldKgPerDca != nil }

    var body: some View {
        // Not opened over seasons that did not load: a year with a crop would
        // look empty, and its yield would go to a second season.
        PreparedRecord(title: forYield ? ParcelHistoryCopy.yieldAdd : ParcelHistoryCopy.cropsAdd) {
            let page = try await APIClient.shared.data(for: ParcelHistoryAPI.historyPath(parcelID: parcelID))
            return try await ParcelHistoryAPI.decodeHistory(from: page).cropSeasons
        } form: { seasons in
            NewCropSeasonSheet(parcelID: parcelID, forYield: forYield, seasons: seasons,
                               starting: fields.starting, onSaved: onSaved)
        }
    }
}

/// The task's own page, with its closing form open over it, filled, or with a
/// comment written in its box. It stays up once that is saved: the page says so,
/// and says it when the weeds did not reach every field.
private struct PreparedTaskPage<Page: View>: View {
    @ViewBuilder let page: Page
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        RoutedStack {
            page
                .floatingClose { dismiss() }
        }
        .environment(\.routedSurface, nil)
        .environment(\.sheetStack, true)
    }
}

extension AssistantProposal.WeedsFields {
    /// The weeds form's starting values.
    var starting: NewWeedObservationSheet.Starting {
        .init(weeds: weeds, notes: notes ?? "", observedOn: observedOn.flatMap(BgDate.parseISODay),
              parcelName: parcel?.label)
    }
}

extension AssistantProposal.CropSeasonFields {
    /// The crop season form's starting values.
    var starting: NewCropSeasonSheet.Starting {
        .init(year: year, crop: cropType, yieldKgPerDca: yieldKgPerDca?.value,
              sownOn: sownOn.flatMap(BgDate.parseISODay), harvestedOn: harvestedOn.flatMap(BgDate.parseISODay),
              notes: notes ?? "", parcelName: parcel?.label)
    }
}
