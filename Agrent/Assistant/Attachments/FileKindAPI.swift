import Foundation

/// The forms a file attached in the conversation can go to (#911).
enum AttachedForm: String, CaseIterable, Identifiable, Sendable {
    /// Read into expenses (`InvoiceScanAPI`).
    case invoice
    /// Read into deliveries for the store (`DeliveryNoteAPI`).
    case delivery
    /// A laboratory's soil report, for a parcel the person names (`SoilReportAPI`).
    case soil
    /// A hint about a sick plant (`PhotoHintAPI`).
    case plant
    /// Kept in «Документи».
    case document
    /// Field boundaries. The phone's own: a KML needs nobody to recognise it.
    case boundaries
    /// A .xlsx or .csv into the store, the costs or the fields. The phone's
    /// own as well: its name says what it is.
    case table

    var id: Self { self }

    var title: String {
        switch self {
        case .invoice: "Фактура"
        case .delivery: "Стокова разписка"
        case .soil: "Почвен анализ"
        case .plant: "Болно растение"
        case .document: "Запази в „Документи“"
        case .boundaries: "Граници на полета"
        case .table: TableText.title
        }
    }

    var icon: String {
        switch self {
        case .invoice: "eurosign.circle"
        case .delivery: "shippingbox"
        case .soil: "testtube.2"
        case .plant: "leaf"
        case .document: "doc"
        case .boundaries: "map"
        case .table: "tablecells"
        }
    }

    /// The name Voice Control answers to besides the button's own.
    var english: String {
        switch self {
        case .invoice: "Invoice"
        case .delivery: "Delivery"
        case .soil: "Soil analysis"
        case .plant: "Plant"
        case .document: "Document"
        case .boundaries: "Boundaries"
        case .table: "Table"
        }
    }
}

/// `POST /api/t/{farm}/assistant/file-kind` (agri-saas #3898): what an
/// attached photo or PDF is, in one word. The server stores nothing of it; the
/// form that opens sends the file again and has its own rules for keeping it.
enum FileKindAPI {
    static var path: String { "\(FarmPath.root)/assistant/file-kind" }

    /// The server's cap. A larger PDF is asked about instead.
    static let maxBytes = 10 * 1024 * 1024
    /// As much of the person's words as the server reads.
    static let maxWords = 500

    struct Answer: Decodable, Equatable, Sendable {
        /// nil when the server is not sure, and for a word this build does
        /// not know: the person is asked.
        let form: AttachedForm?
        /// The forms this person has for the file, the ones this build knows.
        let opens: [AttachedForm]

        private enum CodingKeys: String, CodingKey { case kind, opens }

        init(form: AttachedForm?, opens: [AttachedForm]) {
            self.form = form
            self.opens = opens
        }

        init(from decoder: any Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            let kind = try c.decode(String.self, forKey: .kind)
            let known = try c.decode([String].self, forKey: .opens).compactMap(AttachedForm.init(rawValue:))
            opens = known
            form = known.first { $0.rawValue == kind }
        }
    }

    static func recognise(_ file: AttachedFile, words: String) async throws -> Answer {
        let data = try await APIClient.shared.postMultipart(
            path, file: file.seen, fileName: file.upload.fileName, mimeType: file.upload.mimeType,
            fields: ["words": String(words.prefix(maxWords))])
        return try await APIClient.shared.decode(data, as: Answer.self)
    }
}
