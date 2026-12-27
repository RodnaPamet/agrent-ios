import SwiftUI

/// Your own listing's edit form with the assistant's changes in it. Read from
/// «Моите обяви», the one read that carries what the form starts from.
struct PreparedListingEdit: View {
    let fields: AssistantProposal.ChangeFields
    let onSaved: () -> Void

    var body: some View {
        PreparedRecord(title: NewListingView.editTitle) {
            let data = try await APIClient.shared.data(for: ExchangeAPI.myListingsPath)
            let mine = try await ExchangeAPI.decodeMyListings(from: data)
            guard let listing = mine.first(where: { $0.id == fields.recordID }), listing.edit != nil,
                  listing.status == .active || listing.status == .expired
            else { throw RecordGone(text: AssistantText.listingGone) }
            return listing
        } form: { listing in
            if let edit = listing.edit {
                NewListingView(editing: .init(listingID: listing.id, edit: edit, isExpired: listing.status == .expired,
                                              onSaved: { _ in onSaved() }),
                               proposed: fields.changes)
            }
        }
    }
}

/// «Поискай оферта» for the offer that was named, once it is read: it may have
/// ended since, or been asked about already.
struct PreparedOfferRequest: View {
    let offerID: String
    let message: String
    let onSent: () -> Void

    var body: some View {
        PreparedRecord(title: PromotionsText.ask) {
            let data = try await APIClient.shared.data(for: PromotionsAPI.listPath)
            guard let offer = try await PromotionsAPI.decodeList(from: data).first(where: { $0.id == offerID })
            else { throw RecordGone(text: PromotionsText.ended) }
            guard !offer.hasRequested else { throw RecordGone(text: PromotionsText.alreadySent(offer.company)) }
            return offer
        } form: { offer in
            PromotionLeadSheet(promotion: offer, starting: message, saysWhenEnded: true) { _ in onSent() }
        }
    }
}

/// The insurance request for one parcel, filled. It stays up until the server
/// has answered: the form's own screen says a failure behind it, and here
/// there is no such screen.
struct PreparedInsuranceRequest: View {
    let parcel: AssistantProposal.NamedRecord
    let starting: InsuranceRequestForm.Starting
    let onSent: () -> Void

    @State private var store = FarmRiskStore()
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        PreparedRecord(title: InsuranceRequestForm.title) {
            // The satellite's word goes with the request, as from «Риск», and
            // its absence does not hold the form up.
            guard let row = try await store.find(parcelID: parcel.id) else {
                throw RecordGone(text: AssistantText.parcelGone)
            }
            return row
        } form: { row in
            InsuranceRequestForm(parcels: [row.parcel], alreadyAsked: store.askedParcelIDs, preselected: row.parcel,
                                 catalogue: store.catalogue.value, starting: starting, sending: !store.asking.isEmpty,
                                 closesItself: false) { parcel, area, quote, shown, question in
                Task {
                    guard await store.ask(parcel.id, area: area, quote: quote, shownPremiumCents: shown,
                                          question: question) else { return }
                    onSent()
                    // A price of the server's own is said before it goes.
                    if store.serverQuoteNotice == nil { dismiss() }
                }
            }
            .alert(InsuranceRequestForm.notSent, isPresented: Binding(
                get: { store.askFailure != nil }, set: { if !$0 { store.clearAskFailure() } })) {
                Button("Добре", role: .cancel) { store.clearAskFailure() }
            } message: {
                Text(store.askFailure ?? "")
            }
            .alert("Преизчислена премия", isPresented: Binding(
                get: { store.serverQuoteNotice != nil }, set: { if !$0 { store.clearServerQuoteNotice() } })) {
                Button("Добре", role: .cancel) {
                    store.clearServerQuoteNotice()
                    dismiss()
                }
            } message: {
                Text(store.serverQuoteNotice ?? "")
            }
        }
    }
}
