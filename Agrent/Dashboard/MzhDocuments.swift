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
    /// RETIRED (owner, 2026-12-08, agri-saas #3457): the server sends null.
    /// Decoded only so an older answer still reads; never shown.
    let summary: String?
    /// The key points someone asked for with «Обобщи» (agri-saas #3457); nil
    /// until then. Shown only after a tap, never by default — the default
    /// summary is what the owner removed.
    let keyPoints: [String]?
    /// Our topics for it, as keys of the response's catalogue (owner,
    /// 2026-12-06, agri-saas #3390): «Субсидии и плащания», «Технологии и
    /// растениевъдство», «Пазари и анализи», «Законодателство». Empty until
    /// the server tags, and for a document it has not tagged.
    let topics: [String]
    /// Already on МЗХ's page when the server began watching (agri-saas
    /// #3398): the «МЗХ» page's archive. Its `firstSeenAt` is the first
    /// crawl, not a publication date, so no date is shown for it.
    let baseline: Bool

    enum CodingKeys: String, CodingKey {
        case id, series, seriesLabel, title, url, summary, keyPoints, topics, baseline
        case firstSeenAtRaw = "firstSeenAt"
    }

    init(id: String, series: String, seriesLabel: String, title: String?, url: String,
         firstSeenAtRaw: String, summary: String?, keyPoints: [String]? = nil, topics: [String] = [],
         baseline: Bool = false) {
        self.id = id
        self.series = series
        self.seriesLabel = seriesLabel
        self.title = title
        self.url = url
        self.firstSeenAtRaw = firstSeenAtRaw
        self.summary = summary
        self.keyPoints = keyPoints
        self.topics = topics
        self.baseline = baseline
    }

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        series = try c.decode(String.self, forKey: .series)
        seriesLabel = try c.decode(String.self, forKey: .seriesLabel)
        title = try c.decodeIfPresent(String.self, forKey: .title)
        url = try c.decode(String.self, forKey: .url)
        firstSeenAtRaw = try c.decode(String.self, forKey: .firstSeenAtRaw)
        summary = try c.decodeIfPresent(String.self, forKey: .summary)
        // Leniently: absent before agri-saas #3457, and an odd value costs
        // the points, never the document.
        keyPoints = ((try? c.decodeIfPresent([String].self, forKey: .keyPoints)) ?? nil)
            .map { $0.compactMap(\.recorded) }.flatMap { $0.isEmpty ? nil : $0 }
        // Leniently: a server that does not tag yet, or an odd value, costs
        // the topics, never the document.
        topics = (try? c.decodeIfPresent([String].self, forKey: .topics)) ?? []
        // Absent from a server before #3398, which listed new documents only.
        baseline = (try? c.decodeIfPresent(Bool.self, forKey: .baseline)) ?? false
    }

    /// Whether `query` is in its heading, series or summary, case and
    /// accents of Cyrillic aside: the page's search (#734).
    func matches(_ query: String) -> Bool {
        let words = Self.fold(query).split(separator: " ")
        guard !words.isEmpty else { return true }
        let text = Self.fold(([title, seriesLabel] + (keyPoints ?? [])).compactMap { $0 }.joined(separator: " "))
        return words.allSatisfy { text.contains($0) }
    }

    static func fold(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .widthInsensitive], locale: BgDate.locale)
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    var firstSeenAt: Date? { BgDate.parseInstantOrDay(firstSeenAtRaw) }

    /// What the row is called: the title, or the series' name when МЗХ's
    /// link had no text — never the URL, which the contract says not to show.
    var heading: String { title?.recorded ?? seriesLabel }

    /// The series' name under the heading, and nil when the heading already
    /// is that name, so a row never says it twice.
    var seriesLine: String? { title?.recorded == nil ? nil : seriesLabel }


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
    /// The topics a document can carry, in the order to offer them; empty
    /// until the server tags (agri-saas #3390).
    let topics: [Topic]

    struct Topic: Decodable, Equatable, Identifiable, Sendable {
        let key: String
        let label: String
        var id: String { key }
    }

    enum CodingKeys: String, CodingKey { case documents, topics }

    init(documents: [MzhDocument], topics: [Topic] = []) {
        self.documents = documents
        self.topics = topics
    }

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        documents = try c.decode([MzhDocument].self, forKey: .documents)
        topics = (try? c.decodeIfPresent([Topic].self, forKey: .topics)) ?? []
    }
}

enum MzhDocumentsAPI {
    /// «Начало» shows the latest one (owner, 2026-12-06, #734; three until
    /// then). The server refuses a limit outside its range with 400
    /// `INVALID_LIMIT` rather than clamping it.
    static let limit = 1

    /// «Ново от МЗХ»'s own page: the last hundred (#734). The server takes
    /// up to 100 since agri-saas #3390, which ships before this build.
    static let pageLimit = 100

    static var path: String { "\(FarmPath.root)/mzh/documents?limit=\(limit)" }
    /// With the back catalogue (owner, 2026-12-06, #737): `archive=1`, after
    /// the new documents. «Начало» never asks for it.
    static var pagePath: String { "\(FarmPath.root)/mzh/documents?limit=\(pageLimit)&archive=1" }

    static func decode(_ data: Data) async throws -> MzhDocumentsResponse {
        try await APIClient.shared.decode(data, as: MzhDocumentsResponse.self)
    }

    /// «Обобщи» (agri-saas #3457): a POST, because the first ask writes the
    /// points; every later one, anyone's, reads them back.
    static func keyPointsPath(_ id: String) -> String {
        "\(FarmPath.root)/mzh/documents/\(URLEscape.segment(id))/key-points"
    }

    static func keyPoints(_ id: String) async throws -> MzhKeyPoints {
        // The server reads the whole document and asks a model: ~17 s
        // measured, past the ordinary fifteen (agri-saas #3471).
        try await APIClient.shared.postAllowedToThink(keyPointsPath(id), body: EmptyBody(), as: MzhKeyPoints.self)
    }

    private struct EmptyBody: Encodable {}
}

/// `POST …/key-points`: the points, or why there are none. A state this app
/// does not know reads as «not available now», never as «nothing to say».
struct MzhKeyPoints: Decodable, Equatable, Sendable {
    enum State: String, Equatable, Sendable { case ok, unreadable, unavailable }

    let state: State
    let points: [String]

    init(state: State, points: [String] = []) {
        self.state = state
        self.points = points
    }

    private enum CodingKeys: String, CodingKey { case state, points }

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let said = (try? c.decodeIfPresent(String.self, forKey: .state)).flatMap { $0.flatMap(State.init) } ?? .unavailable
        points = ((try? c.decodeIfPresent([String].self, forKey: .points)) ?? nil)?.compactMap(\.recorded) ?? []
        // «ok» with nothing to show is not an answer.
        state = said == .ok && points.isEmpty ? .unavailable : said
    }
}

/// The block's words, in plain Bulgarian.
enum MzhWords {
    static let title = "Ново от МЗХ"
    static let pageTitle = "МЗХ"
    static let searchPrompt = "Търсене в документите"
    static let searchField = "Търсене в документите на МЗХ"
    static let allTopics = "Всички"
    static let nothingFound = "Няма документи за това търсене."
    /// Above every summary (owner, 2026-12-03: show the AI summaries, clearly
    /// labelled). A model read an official text: the reader checks a figure
    /// in the document itself, as the contract asks the client to say.
    static let summaryLabel = "Обобщение от ИИ — проверете в документа"
    /// «Обобщи» (owner, 2026-12-08, agri-saas #3457).
    static let summarise = "Обобщи"
    static let summariseHint = "Показва основните точки на документа"
    static let summarising = "Обобщаване…"
    static let hideSummary = "Скрий"
    static let tryAgain = "Опитай пак"
    static let unreadable = "Този документ не може да бъде обобщен. Отворете го, за да го прочетете."
    static let unavailable = "Обобщението не е достъпно в момента. Опитайте пак по-късно."
    static let empty = "Няма нови документи от МЗХ."
    static let opens = "Отваря документа в браузър"

    /// The reason after it is `UserMessage`'s sentence, which ends in a full
    /// stop of its own.
    static func failed(_ reason: String) -> String {
        "Документите от МЗХ не се заредиха. \(reason)"
    }
}

/// What «Обобщи» shows, from the server's answer — a value, so the rule is a
/// test rather than a screenshot (agri-saas #3457).
enum MzhKeyPointsRules {
    enum Phase: Equatable {
        case closed
        case loading
        case shown([String])
        case failed(String)
    }

    static func phase(after answer: Result<MzhKeyPoints, any Error>) -> Phase {
        switch answer {
        case .success(let said):
            switch said.state {
            case .ok: .shown(said.points)
            case .unreadable: .failed(MzhWords.unreadable)
            case .unavailable: .failed(MzhWords.unavailable)
            }
        case .failure(let error):
            .failed(UserMessage.text(for: error))
        }
    }
}
