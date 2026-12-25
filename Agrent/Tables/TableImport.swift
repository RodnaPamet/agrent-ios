import Foundation
import Observation

/// `POST /api/t/{farm}/tables/read` (agri-saas #3899): a farmer's .xlsx or
/// .csv as the rows it would save. Nothing is stored and no AI reads it.
struct TableRead: Decodable, Equatable, Sendable {
    enum Kind: String, Codable, CaseIterable, Identifiable, Sendable {
        case stock, costs, fields
        var id: Self { self }
        var title: String {
            switch self {
            case .stock: "Склад"
            case .costs: "Разходи"
            case .fields: "Парцели"
            }
        }
        /// The fields of the kind, in the order they are shown.
        var fields: [String] {
            switch self {
            case .stock: ["product", "quantity", "unit", "unitPrice", "totalPrice", "category", "supplier", "lot", "receivedOn", "expiresOn"]
            case .costs: ["day", "amount", "category", "supplier", "description"]
            case .fields: ["field", "cadastralId", "nickname", "crop", "landDistrict", "locality", "store"]
            }
        }
        /// A person chooses one for the rows that name none.
        var categories: [String] {
            switch self {
            case .stock: ["SEED", "FERTILIZER", "AMENDMENT", "FUEL", "OTHER"]
            case .costs: CostCategory.selectable.map(\.rawValue)
            case .fields: []
            }
        }
    }

    struct Row: Decodable, Equatable, Identifiable, Sendable {
        struct Save: Codable, Equatable, Sendable {
            let key: String
            /// As the server gave it, and sent back so.
            let row: JSONValue
        }
        /// Its number in the person's own program.
        let line: Int
        let values: [String: JSONValue]
        let problems: [String]
        let hint: String?
        let save: Save?
        var id: Int { line }
    }

    struct LeftOut: Decodable, Equatable, Sendable {
        let totalRows: Int
        let personalColumns: Int
        let personalCells: Int
    }

    let kind: Kind
    let headings: [String]
    let columns: [String: Int]
    let missing: [String]
    let asks: [String]
    let dayOrder: String?
    let rows: [Row]
    let leftOut: LeftOut
}

/// What the person chose. Left out, it is guessed.
struct TableChoices: Encodable, Equatable, Sendable {
    var kind: TableRead.Kind?
    var columns: [String: Int]?
    var dayOrder: String?
    var category: String?
}

struct SavedTableRow: Decodable, Equatable, Sendable {
    let key: String
    /// `saved`, `already` or `refused`.
    let result: String
    let code: String?
    var isDone: Bool { result != "refused" }
}

enum TablesAPI {
    static var readPath: String { "\(FarmPath.root)/tables/read" }
    static var savePath: String { "\(FarmPath.root)/tables/save" }
    /// The server's most in one request.
    static let rowsPerSave = 25

    private struct Batch: Encodable, Sendable {
        let kind: TableRead.Kind
        let rows: [TableRead.Row.Save]
    }
    private struct Answer: Decodable { let rows: [SavedTableRow] }

    static func read(_ file: DocumentUpload, _ choices: TableChoices) async throws -> TableRead {
        let said = String(data: try JSONEncoder().encode(choices), encoding: .utf8) ?? "{}"
        let data = try await APIClient.shared.postMultipart(
            readPath, file: file.data, fileName: file.fileName, mimeType: file.mimeType, fields: ["choices": said])
        return try await APIClient.shared.decode(data, as: TableRead.self)
    }

    /// Each row carries its own key, made from the file, so the same rows
    /// again add nothing.
    static func save(_ kind: TableRead.Kind, _ rows: [TableRead.Row.Save]) async throws -> [SavedTableRow] {
        let data = try await APIClient.shared.postReturningData(
            savePath, body: Batch(kind: kind, rows: rows), idempotencyKey: nil)
        return try await APIClient.shared.decode(data, as: Answer.self).rows
    }

    /// A table by its name: nobody has to recognise it.
    static func isTable(named name: String) -> Bool {
        ["xlsx", "csv"].contains((name as NSString).pathExtension.lowercased())
    }
}

/// One table on its way in: read, corrected, saved a few rows at a time.
@MainActor
@Observable
final class TableImport {
    typealias Reader = @Sendable (DocumentUpload, TableChoices) async throws -> TableRead
    typealias Saver = @Sendable (TableRead.Kind, [TableRead.Row.Save]) async throws -> [SavedTableRow]
    enum Busy: Equatable { case reading, saving }

    private(set) var table: TableRead?
    private(set) var choices = TableChoices()
    /// Switched off by the person, or because it is in the costs already.
    private(set) var off: Set<Int> = []
    private(set) var results: [String: SavedTableRow] = [:]
    private(set) var busy: Busy?
    private(set) var failure: String?

    private let file: DocumentUpload
    private let reader: Reader
    private let saver: Saver
    private let delays: [Duration]
    private let changed: @MainActor (TableRead.Kind) -> Void
    private var turn = 0

    init(_ file: DocumentUpload, delays: [Duration] = IdempotentRetry.delays,
         read: @escaping Reader = { try await TablesAPI.read($0, $1) },
         save: @escaping Saver = { try await TablesAPI.save($0, $1) },
         changed: @escaping @MainActor (TableRead.Kind) -> Void = { if $0 == .stock { StockChanges.shared.changed() } }) {
        self.file = file
        self.delays = delays
        reader = read
        saver = save
        self.changed = changed
    }

    /// Once a row is in the books, reading the table another way would record
    /// it again.
    var locked: Bool { busy == .saving || !results.isEmpty }
    var savedCount: Int { results.values.filter(\.isDone).count }

    /// Ready, switched on and not in the books yet. A refused one is tried again.
    var waiting: [TableRead.Row] {
        (table?.rows ?? []).filter { row in
            guard let save = row.save, !off.contains(row.line) else { return false }
            return results[save.key]?.isDone != true
        }
    }

    func result(of row: TableRead.Row) -> SavedTableRow? { row.save.flatMap { results[$0.key] } }

    func read() async {
        turn += 1
        let mine = turn
        busy = .reading
        failure = nil
        do {
            let next = try await reader(file, choices)
            // A slower answer to an older choice says nothing any more.
            guard mine == turn else { return }
            table = next
            off = Set(next.rows.filter { $0.hint == "IN_COSTS" }.map(\.line))
        } catch {
            guard mine == turn else { return }
            if !Task.isCancelled { failure = UserMessage.text(for: error) }
        }
        busy = nil
    }

    func choose(_ change: (inout TableChoices) -> Void) async {
        guard !locked else { return }
        change(&choices)
        await read()
    }

    func choose(kind: TableRead.Kind) async {
        guard kind != table?.kind else { return }
        // The columns and the category of one kind mean nothing to another.
        await choose { $0 = TableChoices(kind: kind, dayOrder: $0.dayOrder) }
    }

    /// `column` nil: the table has no such column.
    func choose(column: Int?, for field: String) async {
        // A column says one thing: taken for this field, it leaves the other.
        var columns = (table?.columns ?? [:]).filter { $0.key != field && $0.value != column }
        columns[field] = column
        await choose { $0.columns = columns }
    }

    func toggle(_ row: TableRead.Row) {
        if off.remove(row.line) == nil { off.insert(row.line) }
    }

    /// True when nothing is left to save.
    func save() async -> Bool {
        guard let kind = table?.kind, busy == nil else { return false }
        busy = .saving
        failure = nil
        defer {
            busy = nil
            changed(kind)
        }
        let rows = waiting.compactMap(\.save)
        do {
            for start in stride(from: 0, to: rows.count, by: TablesAPI.rowsPerSave) {
                let batch = Array(rows[start..<min(start + TablesAPI.rowsPerSave, rows.count)])
                let answer = try await IdempotentRetry.run(delays: delays) { try await saver(kind, batch) }
                for row in answer { results[row.key] = row }
            }
        } catch {
            // It may or may not have been saved: the same rows go again under
            // the same keys, so either is safe.
            failure = TableText.stopped
        }
        return waiting.isEmpty && failure == nil
    }
}
