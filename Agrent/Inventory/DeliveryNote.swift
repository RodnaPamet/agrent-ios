import Foundation
import Observation

/// `POST /api/t/{farm}/inventory/note-scan` (agri-saas #3899): a delivery note
/// read into deliveries. It saves nothing and keeps nothing; each line opens
/// «Нова доставка» filled.
struct DeliveryNoteScan: Decodable, Equatable, Sendable {
    let lines: [AssistantProposal.StockReceiptFields]
    let warnings: [InvoiceWarning]
    /// The positions of the lines whose purchase is in «Разходи» already, as
    /// when the invoice was read first. None from an older server.
    let inCosts: Set<Int>

    private enum CodingKeys: String, CodingKey { case lines, warnings, inCosts }

    init(lines: [AssistantProposal.StockReceiptFields], warnings: [InvoiceWarning] = [], inCosts: Set<Int> = []) {
        self.lines = lines
        self.warnings = warnings
        self.inCosts = inCosts
    }

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        lines = try c.decode([AssistantProposal.StockReceiptFields].self, forKey: .lines)
        warnings = (try? c.decodeIfPresent([InvoiceWarning].self, forKey: .warnings)) ?? []
        inCosts = (try? c.decodeIfPresent(Set<Int>.self, forKey: .inCosts)) ?? []
    }

    static func text(_ warning: InvoiceWarning) -> String {
        let count = warning.params["count"] ?? 0
        return switch warning.code {
        case "DELIVERY_NOTE_LINES_UNREADABLE":
            "\(Plural.bg(count, "ред не беше разчетен", "реда не бяха разчетени")). Въведете ги отделно."
        case "DELIVERY_NOTE_LINES_TRUNCATED":
            "Разписката има \(warning.params["found"] ?? 0) реда. Показани са първите \(warning.params["proposed"] ?? 0)."
        case "DELIVERY_NOTE_PRICES_NOT_IN_EURO":
            "Цените не са в евро и не са попълнени."
        default:
            "Проверете редовете спрямо разписката."
        }
    }
}

enum DeliveryNoteAPI {
    static var path: String { "\(FarmPath.root)/inventory/note-scan" }

    /// Not retried: a read spends the farm's AI allowance, and a second one is
    /// the person's choice.
    static func scan(_ file: DocumentUpload) async throws -> DeliveryNoteScan {
        let data = try await APIClient.shared.postMultipart(
            path, file: file.data, fileName: file.fileName, mimeType: file.mimeType)
        return try await APIClient.shared.decode(data, as: DeliveryNoteScan.self)
    }
}

/// A delivery note while its goods are being taken in, one form for each.
///
/// The forms live here and not in the sheets that show them: one whose answer
/// was lost must be opened again as it is, or the delivery could be booked
/// twice (#905). A note with such a line outlives its own sheet.
@MainActor
@Observable
final class DeliveryNote {
    struct Line: Identifiable {
        let id = UUID()
        let form: StockReceiptForm
        /// As the paper says it, whatever the person corrects in the form.
        let name: String
        let amount: String

        @MainActor var isSaved: Bool { form.saved != nil }
        @MainActor var isUnknown: Bool { form.failure?.isUnknown == true }
    }

    let lines: [Line]
    let warnings: [InvoiceWarning]

    init(_ scan: DeliveryNoteScan, form: (AssistantProposal.StockReceiptFields) -> StockReceiptForm = { StockReceiptForm(proposed: $0) }) {
        warnings = scan.warnings
        lines = scan.lines.enumerated().map { index, fields in
            let form = form(fields)
            form.draft.purchaseIsRecorded = scan.inCosts.contains(index)
            return Line(form: form, name: fields.productName ?? "Продукт",
                 amount: [fields.quantity.map { StockText.number($0.value) }, fields.unitLabel.map(StockUnits.word)]
                    .compactMap { $0 }.joined(separator: StockText.space))
        }
    }

    var isPending: Bool { lines.contains { $0.form.pending } }
    var allSaved: Bool { lines.allSatisfy(\.isSaved) }

    /// The note put away with a line nobody knows the end of. It is shown
    /// before another paper is read.
    private(set) static var unanswered: DeliveryNote?

    func putAway() { Self.unanswered = isPending ? self : nil }
    static func reset() { unanswered = nil }
}
