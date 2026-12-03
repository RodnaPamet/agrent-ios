import Foundation

/// «Ново от МЗХ» on «Начало» (#715, owner 2026-12-03): the documents МЗХ has
/// newly published — technology cards, the weekly «Оперативен анализ», the
/// «Аграрен доклад» and the rest the server watches — each with the one-line
/// summary its daily analysis wrote.
///
/// `GET /api/t/{tenantSlug}/mzh/documents?limit=3`, agri-saas #3308
/// (`listMzhDocuments`, live since 85bea10): `{ documents: [...] }`, newest
/// first. National reference data: the farm in the path authenticates and
/// scopes nothing. A MECHANISATOR is refused (`operator_scope`), and never
/// meets «Начало» anyway. An empty list is a normal answer — what was on
/// МЗХ's pages when the watching began is never listed.
struct MzhDocument: Decodable, Equatable, Identifiable, Sendable {
    /// Stable for the document's life; the list's identity.
    let id: String
    /// The series as a KEY (`technology-card`), never shown: the server
    /// watches more series over time, and `seriesLabel` names each.
    let series: String
    /// The series' Bulgarian name, as the server's catalogue gives it.
    let seriesLabel: String
    /// The link text as МЗХ wrote it; nil when the link had none.
    let title: String?
    /// The document on МЗХ's own site, `https://`: a PDF, or a news page for
    /// the series МЗХ announces only as news.
    let url: String
    /// When the daily run first found it — an instant, and the nearest thing
    /// to a publication date МЗХ's pages give. Read leniently, as every
    /// dashboard date is: a malformed one costs the date, not the list.
    let firstSeenAtRaw: String
    /// One or two Bulgarian sentences a model wrote after reading the
    /// document. nil until that analysis ran, and a document may keep it nil
    /// for good: the daily run reads only a few.
    let summary: String?

    enum CodingKeys: String, CodingKey {
        case id, series, seriesLabel, title, url, summary
        case firstSeenAtRaw = "firstSeenAt"
    }

    var firstSeenAt: Date? { BgDate.parseInstantOrDay(firstSeenAtRaw) }

    /// What the row is called: the title, or the series' name when МЗХ's
    /// link had no text — never the URL, which the contract says not to show.
    var heading: String { title?.recorded ?? seriesLabel }

    /// The series' name under the heading, and nil when the heading already
    /// is that name, so a row never says it twice.
    var seriesLine: String? { title?.recorded == nil ? nil : seriesLabel }

    /// The summary to show, if any. A blank one is none.
    var shownSummary: String? { summary?.recorded }

    /// The document, only over `https` with a host: the contract's promise,
    /// checked rather than trusted, since a tap hands it to Safari. Anything
    /// else leaves the row in the list and not tappable.
    var link: URL? {
        guard let link = URL(string: url), link.scheme?.lowercased() == "https",
              let host = link.host(), !host.isEmpty
        else { return nil }
        return link
    }
}

/// `MzhDocumentsResponse`.
struct MzhDocumentsResponse: Decodable, Equatable, Sendable {
    let documents: [MzhDocument]
}

enum MzhDocumentsAPI {
    /// The latest three (owner, 2026-12-03; five until then). The server
    /// takes 1 to 30 and refuses anything else with 400 `INVALID_LIMIT`
    /// rather than clamping it.
    static let limit = 3

    static var path: String { "\(FarmPath.root)/mzh/documents?limit=\(limit)" }

    static func decode(_ data: Data) async throws -> MzhDocumentsResponse {
        try await APIClient.shared.decode(data, as: MzhDocumentsResponse.self)
    }
}

/// The block's words, in plain Bulgarian.
enum MzhWords {
    static let title = "Ново от МЗХ"
    /// Above every summary (owner, 2026-12-03: show the AI summaries, clearly
    /// labelled). A model read an official text: the reader checks a figure
    /// in the document itself, as the contract asks the client to say.
    static let summaryLabel = "Обобщение от ИИ — проверете в документа"
    static let empty = "Няма нови документи от МЗХ."
    static let opens = "Отваря документа в браузър"

    /// The reason after it is `UserMessage`'s sentence, which ends in a full
    /// stop of its own.
    static func failed(_ reason: String) -> String {
        "Документите от МЗХ не се заредиха. \(reason)"
    }
}
