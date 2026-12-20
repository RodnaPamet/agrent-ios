import CoreLocation
import Foundation

/// МЗХ physical blocks (ФБ) picked on the «Ортофотокарта» for a СЕУ pack
/// (agrent-ios #796; owner, 2026-12-19: «the СЕУ download set of files needs
/// to be able to be drawn for any set of fields selected on the map»). In the
/// order they were picked; values only, so the rules are tested without a map.
struct FbSelection: Equatable {
    /// The server's cap (agri-saas #3629).
    static let max = 200

    private(set) var blocks: [OrthoBlock] = []

    init(_ first: OrthoBlock? = nil) {
        if let first { blocks = [first] }
    }

    var ids: Set<String> { Set(blocks.map(\.id)) }
    var count: Int { blocks.count }
    var isEmpty: Bool { blocks.isEmpty }
    var isFull: Bool { blocks.count >= Self.max }

    func contains(_ id: String) -> Bool { blocks.contains { $0.id == id } }

    /// A tap on a block: in if it was out, out if it was in.
    mutating func toggle(_ block: OrthoBlock) {
        if let i = blocks.firstIndex(where: { $0.id == block.id }) {
            blocks.remove(at: i)
        } else {
            add(block)
        }
    }

    /// In, once; never past the cap.
    mutating func add(_ block: OrthoBlock) {
        guard !contains(block.id), !isFull else { return }
        blocks.append(block)
    }

    mutating func clear() { blocks = [] }
}

extension OrthoBlock {
    /// Whether `point` is inside the block — even-odd over every ring, so a
    /// hole is outside. For a search result: the ФБ under the parcel found.
    func contains(_ point: CLLocationCoordinate2D) -> Bool {
        var inside = false
        for rings in polygons {
            for ring in rings where ring.count >= 3 {
                var j = ring.count - 1
                for i in 0..<ring.count {
                    let (xi, yi) = (ring[i][0], ring[i][1]), (xj, yj) = (ring[j][0], ring[j][1])
                    if (yi > point.latitude) != (yj > point.latitude),
                       point.longitude < (xj - xi) * (point.latitude - yi) / (yj - yi) + xi {
                        inside.toggle()
                    }
                    j = i
                }
            }
        }
        return inside
    }
}

/// What select mode says. Values only.
enum FbSelectionWords {
    static func count(_ n: Int) -> String { n == 1 ? "Избран: 1 ФБ" : "Избрани: \(n) ФБ" }
    static let export = "Изтегли за СЕУ"
    /// The row's button, with how many are picked.
    static func export(_ n: Int) -> String { "Изтегли за СЕУ (\(n))" }
    static let cancel = "Отказ"
    static let start = "Избери за СЕУ"
    static let startHint = "Започва избор на физически блокове за файл за СЕУ. Добавяйте още с докосване или търсене."
    static let hint = "Докоснете блок, за да го добавите или махнете. Търсете по номер на ФБ, парцел или кадастрален номер."
    static let full = "Избрани са 200 блока — повече не могат в един файл."
    static let sheetTitle = "Файл за СЕУ — физически блокове"
    static func summary(_ p: SeuPreview) -> String { "\(p.exported) от \(p.parcels) блока влизат във файла за СЕУ." }
    static let note = "Очертанията са на физическите блокове на МЗХ. В СЕУ начертайте в тях парцелите, които заявявате."
}
