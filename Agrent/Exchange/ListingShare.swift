import SwiftUI

/// `GET /exchange/listings/{listingId}/share`'s answer (agri-saas #2772,
/// `ExchangeListingShareTarget`).
///
/// A listing has no public page of its own: the exchange is members-only,
/// and a farm-scoped link opens only for the sharer's colleagues. So `url` is
/// the public page of the farm that PUBLISHED the listing (selling or
/// buying), `/f/{handle}`, or nil when that farm has not published one, and
/// then the listing's text goes alone.
struct ListingShareTarget: Decodable, Equatable, Sendable {
    let listingId: String
    let farm: Farm?
    let url: URL?

    struct Farm: Decodable, Equatable, Sendable {
        let handle: String
        let displayName: String
    }

    private enum CodingKeys: String, CodingKey { case listingId, farm, url }

    init(listingId: String, farm: Farm?, url: URL?) {
        self.listingId = listingId
        self.farm = farm
        self.url = url
    }

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        listingId = try c.decode(String.self, forKey: .listingId)
        farm = try c.decodeIfPresent(Farm.self, forKey: .farm)
        // An https link or none: what goes to Viber and onto the clipboard
        // must not be whatever a malformed answer happened to hold.
        url = (try c.decodeIfPresent(String.self, forKey: .url))
            .flatMap(URL.init(string:))
            .flatMap { $0.scheme == "https" ? $0 : nil }
    }
}

/// A listing's line, as the web words it (`shareKit.listingMessage`):
/// «{side}: {commodity}, {quantity}, {price}». Composed on the phone from
/// the listing it holds; the route returns no prose.
enum ListingShareMessage {
    static let negotiable = "Пазарна / по договаряне"

    static func text(for listing: ExchangeListing) -> String {
        let commodity = CommodityName.canonical(listing.commodity) ?? listing.commodity
        let quantity = listing.quantityTonnes.flatMap { Exchange.tonnes($0) }.map { "\($0) т" }
        let price = listing.pricePerTonne.flatMap { Exchange.money($0) }
            .map { "\($0) \(currencySymbol(listing.priceCurrency))/т" } ?? negotiable
        let facts = [commodity, quantity, price].compactMap { $0 }.joined(separator: ", ")
        return "\(listing.side.label): \(facts)"
    }

    /// The kit for `listing` AS IT IS NOW with the server's `target`. Built
    /// on every draw, never stored: the owner can edit the price with the
    /// pencil while the kit is open, and Viber must then send the new one.
    static func kit(for listing: ExchangeListing, target: ListingShareTarget) -> ShareKit {
        ShareKit(text: text(for: listing), url: target.url)
    }

    /// The web's `currencySymbol`: € and лв, and any other code as it is.
    static func currencySymbol(_ code: String?) -> String {
        // No currency is euro: new listings are EUR-only (`EXCHANGE_CURRENCY`).
        let code = (code ?? "").trimmingCharacters(in: .whitespaces)
        return switch code.uppercased() {
        case "", "EUR": "€"
        case "BGN": "лв"
        default: code
        }
    }
}

/// «Сподели обявата» on an open listing. The target is ASKED for on the
/// tap, never derived from the listing on screen, which can be minutes old:
/// two rules must hold at the moment of sharing — the farm is not past its
/// payment grace, and the listing is in none of its hidden states — and both
/// are the server's (`getListingShareTarget`).
///
/// A refusal for either is a statement and the control goes; a failure to
/// reach the server keeps the control, to try again.
struct ListingShareSection: View {
    let listing: ExchangeListing

    enum Phase: Equatable {
        case closed
        case loading
        /// Only the server's answer is kept; the text is composed from the
        /// listing on every draw (`ListingShareMessage.kit`).
        case ready(ListingShareTarget)
        /// The farm is past its payment grace (`PAST_DUE_RESTRICTED`). Said
        /// as a fact and nothing more: App Store guideline 3.1.1.
        case pastDue
        /// `LISTING_NOT_FOUND`: withdrawn, fulfilled, expired, moderated or
        /// gone. One answer for all of them, so nobody learns why.
        case unavailable
        case failed
    }

    @State private var phase: Phase = .closed

    var body: some View {
        switch phase {
        case .closed, .loading, .failed:
            Section {
                Button {
                    Task { await open() }
                } label: {
                    HStack(spacing: 8) {
                        Label(ShareWords.shareListing, systemImage: "square.and.arrow.up")
                        if phase == .loading {
                            Spacer()
                            ProgressView()
                        }
                    }
                }
                .disabled(phase == .loading)
                .accessibilityInputLabels(A11y.spokenNames(ShareWords.shareListing, "Сподели", "Share listing"))
                if phase == .failed {
                    Text(ShareWords.failed)
                        .font(.footnote)
                        .foregroundStyle(Palette.error)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        case .ready(let target):
            let kit = ListingShareMessage.kit(for: listing, target: target)
            Section {
                ShareKitButtons(kit: kit, subject: .listing)
            } header: {
                SectionHeader(ShareWords.heading)
            } footer: {
                SectionFooter(kit.url == nil ? ShareWords.listingNoPage : ShareWords.listingFarmPage)
            }
        case .pastDue, .unavailable:
            Section {
                Text(phase == .pastDue ? ShareWords.listingPastDue : ShareWords.listingUnavailable)
                    .font(.footnote)
                    .foregroundStyle(Palette.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func open() async {
        phase = .loading
        do {
            let target = try await ExchangeAPI.shareTarget(listingID: listing.id)
            phase = .ready(target)
        } catch {
            phase = Self.phase(for: error)
        }
        if case .ready = phase { return }
        AccessibilityNotification.Announcement(Self.statement(phase)).post()
    }

    /// The refusal a failure is, by the server's code and then its status.
    nonisolated static func phase(for error: any Error) -> Phase {
        if case APIClient.APIError.http(let status, let code, _, _, _) = error {
            if code == "PAST_DUE_RESTRICTED" { return .pastDue }
            if status == 404 { return .unavailable }
        }
        return .failed
    }

    private static func statement(_ phase: Phase) -> String {
        switch phase {
        case .pastDue: ShareWords.listingPastDue
        case .unavailable: ShareWords.listingUnavailable
        default: ShareWords.failed
        }
    }
}
