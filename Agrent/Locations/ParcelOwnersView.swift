import SwiftUI
import UIKit

/// The «i» page for one cadastral parcel (agri-saas #3474, owner 2026-12-09):
/// its number and size, its owners as КАИС publishes them, the farm's own
/// lessor, and the way to the Имотен регистър for a private owner's name.
struct ParcelOwnersView: View {
    let parcel: CadastreParcel

    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var store: ParcelOwnersStore
    @State private var copied = false

    init(parcel: CadastreParcel) {
        self.parcel = parcel
        _store = State(initialValue: ParcelOwnersStore(cadastralId: parcel.upi))
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ValueRow(FieldCadastreWords.parcelNumber) { Text(parcel.upi).monospacedDigit() }
                    if let area = parcel.geometry.geodesicArea {
                        ValueRow(FieldCadastreWords.parcelArea) { Text(area.text).monospacedDigit() }
                    }
                }
                .pageRow()
                content
                registerSection
            }
            .pageBackground()
            .inlineTitle(ParcelOwnersText.title)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(ParcelOwnersText.close) { dismiss() }
                        .accessibilityInputLabels(A11y.spokenNames(ParcelOwnersText.close, "Done"))
                }
            }
            .task { await store.load() }
        }
    }

    @ViewBuilder
    private var content: some View {
        switch store.owners {
        case .loading:
            ProgressView(ParcelOwnersText.loading).frame(maxWidth: .infinity).pageRow()
        case .failed(let message):
            ErrorState(message: message) { await store.load() }.pageRow()
        case .loaded(let owners, _):
            ParcelOwnersSections(owners: owners)
        }
    }

    private var registerSection: some View {
        Section {
            Button(action: openRegister) {
                Label(ParcelOwnersText.openRegister, systemImage: "building.columns")
            }
            .accessibilityHint(ParcelOwnersText.openRegisterHint)
            .accessibilityInputLabels(A11y.spokenNames(ParcelOwnersText.openRegister, "Property register"))
        } header: {
            SectionHeader(ParcelOwnersText.register)
        } footer: {
            SectionFooter(copied ? ParcelOwnersText.copied : ParcelOwnersText.privateNote)
        }
        .pageRow()
    }

    /// The portal takes no number in its address, so the number goes on the
    /// clipboard for its search box — and the page says so.
    private func openRegister() {
        UIPasteboard.general.string = parcel.upi
        copied = true
        AccessibilityNotification.Announcement(ParcelOwnersText.copied).post()
        openURL(ParcelOwnersAPI.registerPortal)
    }
}

/// The owners as the server answered: companies by name, private owners as a
/// count, the farm's own lessor.
private struct ParcelOwnersSections: View {
    let owners: ParcelOwnersAPI.Owners

    var body: some View {
        Section {
            switch owners.state {
            case .pending:
                Text(ParcelOwnersText.pending).foregroundStyle(Palette.secondaryText)
            case .unavailable where owners.companies.isEmpty && owners.privateOwners == 0:
                Text(ParcelOwnersText.unavailable).foregroundStyle(Palette.secondaryText)
            default:
                if owners.companies.isEmpty && owners.privateOwners == 0 {
                    Text(ParcelOwnersText.none).foregroundStyle(Palette.secondaryText)
                }
                ForEach(owners.companies, id: \.eik) { company in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(company.name).font(.body.weight(.medium))
                        Text(A11y.sentence([ParcelOwnersText.eik(company.eik), company.rightType]))
                            .font(.footnote)
                            .foregroundStyle(Palette.secondaryText)
                    }
                    .accessibilityElement(children: .combine)
                }
                if owners.privateOwners > 0 {
                    Text(ParcelOwnersText.privateOwners(owners.privateOwners))
                }
            }
        } header: {
            SectionHeader(ParcelOwnersText.companies)
        } footer: {
            SectionFooter {
                if let date = owners.sourceDate { Text(ParcelOwnersText.source(date)) }
            }
        }
        .pageRow()
        if let lease = owners.lease {
            Section {
                VStack(alignment: .leading, spacing: 2) {
                    Text(A11y.sentence([ParcelOwnersText.lessor, lease.lessorName]))
                    if let eik = lease.lessorEik {
                        Text(ParcelOwnersText.eik(eik)).font(.footnote).foregroundStyle(Palette.secondaryText)
                    }
                    if let end = lease.endDate {
                        Text(ParcelOwnersText.until(end)).font(.footnote).foregroundStyle(Palette.secondaryText)
                    }
                }
                .accessibilityElement(children: .combine)
            } header: {
                SectionHeader(ParcelOwnersText.lease)
            }
            .pageRow()
        }
    }
}
