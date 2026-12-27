import Foundation

/// The prepared forms that speak to somebody OUTSIDE the farm (#907, agri-saas
/// #3891): an offer for «Борса», a request to the insurer, a request about a
/// supplier's offer, and a message.
///
/// Nothing here sends or publishes. Each form opens filled and the person
/// presses its own button. What strangers learn about the farm — the contact,
/// the name shown, the consent — is never in a draft: the server has no field
/// for it, and none is read here.
extension AssistantProposal {
    struct ListingFields: Decodable, Equatable, Sendable {
        var side: String?
        var kind: String?
        /// The crop's canonical slug, the wire's `commodity`. Named `crop`
        /// because it is data: what shows it goes through `CommodityName`.
        var crop: String?
        var quantityTonnes: WireDecimal?
        var pricePerTonne: WireDecimal?
        var regionCode: String?
        var details: String?
        /// `YYYY-MM-DD`: the last day it is shown.
        var expiresOn: String?

        private enum CodingKeys: String, CodingKey {
            case side, kind, quantityTonnes, pricePerTonne, regionCode, description, expiresOn
            case crop = "commodity"
        }

        init(side: String? = nil, kind: String? = nil, crop: String? = nil, quantityTonnes: WireDecimal? = nil,
             pricePerTonne: WireDecimal? = nil, regionCode: String? = nil, details: String? = nil,
             expiresOn: String? = nil) {
            self.side = side
            self.kind = kind
            self.crop = crop
            self.quantityTonnes = quantityTonnes
            self.pricePerTonne = pricePerTonne
            self.regionCode = regionCode
            self.details = details
            self.expiresOn = expiresOn
        }

        init(from decoder: any Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            self.init(side: c.lossy(String.self, .side), kind: c.lossy(String.self, .kind),
                      crop: c.lossy(String.self, .crop), quantityTonnes: c.lossy(WireDecimal.self, .quantityTonnes),
                      pricePerTonne: c.lossy(WireDecimal.self, .pricePerTonne),
                      regionCode: c.lossy(String.self, .regionCode), details: c.lossy(String.self, .description),
                      expiresOn: c.lossy(String.self, .expiresOn))
        }

        /// «Нова обява»'s starting values.
        var starting: NewListingView.Starting {
            .init(side: side.flatMap(ExchangeSide.init(rawValue:)), kind: kind.flatMap(ExchangeKind.init(rawValue:)),
                  commodity: crop, quantityTonnes: quantityTonnes?.value, pricePerTonne: pricePerTonne?.value,
                  regionCode: regionCode, details: details, expiresOn: expiresOn.flatMap(BgDate.parseISODay))
        }
    }

    struct InsuranceFields: Decodable, Equatable, Sendable {
        var parcel: NamedRecord?
        /// A key of the insurer's catalogue.
        var productKey: String?
        /// The risks that were said, besides hail.
        var covers: [String]?
        /// What the person wants to ask in their own words.
        var question: String?
        var areaDca: WireDecimal?
        /// Euro, as it is said. The form sends cents.
        var sumInsured: WireDecimal?
        var instalments: Int?

        private enum CodingKeys: String, CodingKey {
            case chosenParcel, productKey, covers, message, areaDca, sumInsured, instalments
        }

        init(parcel: NamedRecord? = nil, productKey: String? = nil, covers: [String]? = nil, question: String? = nil,
             areaDca: WireDecimal? = nil, sumInsured: WireDecimal? = nil, instalments: Int? = nil) {
            self.parcel = parcel
            self.productKey = productKey
            self.covers = covers
            self.question = question
            self.areaDca = areaDca
            self.sumInsured = sumInsured
            self.instalments = instalments
        }

        init(from decoder: any Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            self.init(parcel: c.lossy(NamedRecord.self, .chosenParcel), productKey: c.lossy(String.self, .productKey),
                      covers: c.lossy([String].self, .covers),
                      question: c.lossy(String.self, .message), areaDca: c.lossy(WireDecimal.self, .areaDca),
                      sumInsured: c.lossy(WireDecimal.self, .sumInsured), instalments: c.lossy(Int.self, .instalments))
        }

        /// The insurance form's starting values.
        var starting: InsuranceRequestForm.Starting {
            .init(productKey: productKey, covers: covers, question: question, areaDca: areaDca?.value, sumInsured: sumInsured?.value,
                  instalments: instalments)
        }
    }

    /// Something of other people, found by the server from the person's own
    /// words. `said` is those words, never the name on the record: the screen
    /// it opens says whose it is.
    struct FoundBySaying: Decodable, Equatable, Sendable {
        let id: String
        let said: String
    }

    struct OfferRequestFields: Decodable, Equatable, Sendable {
        var offer: FoundBySaying?
        var message: String?

        private enum CodingKeys: String, CodingKey { case chosenOffer, message }

        init(offer: FoundBySaying? = nil, message: String? = nil) {
            self.offer = offer
            self.message = message
        }

        init(from decoder: any Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            self.init(offer: c.lossy(FoundBySaying.self, .chosenOffer), message: c.lossy(String.self, .message))
        }
    }

    /// The composers this build opens with a text in them, by the server's
    /// names (`MESSAGE_TARGETS`).
    enum MessageTarget: String, CaseIterable, Decodable, Sendable {
        /// A first question about somebody's listing.
        case listing
        /// An answer in a conversation about a listing.
        case thread
        /// A personal message to someone they already write with.
        case conversation
        /// A post in a channel they have joined.
        case channel
    }

    /// Nothing in it may be missing: a message without its text or its reader
    /// is no message, so the draft does not decode and there is no button.
    struct MessageFields: Decodable, Equatable, Sendable {
        let target: MessageTarget
        let text: String
        let recipient: FoundBySaying
    }
}
