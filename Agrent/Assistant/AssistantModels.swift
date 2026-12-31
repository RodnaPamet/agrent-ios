import Foundation

/// The assistant's wire (#483, agri-saas #2578, phase 1: answers only).
///
/// ── A conversation, by its id (agri-saas #2694, #507) ──
///
/// `POST /assistant/stream` takes `{ question, pageContext?, conversationId? }`
/// and answers with server-sent events, the FIRST of which names the
/// conversation it used. The phone sends that id back with the next question,
/// so «а каква доза?» follows the question before it: the server replays the
/// conversation's recent turns, fenced as data, and keeps every exchange
/// (owner, 2026-11-01). Never a turn's text from the phone: the history is the
/// server's, and the phone only names it.
///
/// No id is sent until the server has given one, so a server without
/// conversations (which answers 400 to a field it does not know) never sees
/// it. An unknown or someone else's id starts a fresh conversation there, and
/// the first event says which.
struct AssistantRequest: Encodable, Sendable {
    let question: String
    let pageContext: AssistantPageContext?
    /// Absent, not null, while there is none: `encodeIfPresent`.
    var conversationId: String? = nil
}

/// What the person is looking at, as IDENTIFIERS only: the web PAGE
/// TEMPLATE the screen corresponds to, brackets intact
/// (`/t/[tenantSlug]/journal`), never a concrete URL (agri-saas #2591 checks it
/// against a generated set of page templates). An open record's id goes beside
/// it, and a list's filters as the server's own codes (`OnScreen`). Never a title, a label, or anything typed, a search
/// term included — the server reads this into the prompt, so it is an
/// injection surface, and it answers 400 to a field it does not know.
struct AssistantPageContext: Encodable, Equatable, Sendable {
    let route: String
    var selectedIds: [String]? = nil
    /// The server takes codes only (letters, digits and `_,:.-`, up to 64),
    /// so a crop's or a block's name is never one of these.
    var filters: [String: String]? = nil

    /// A bar or menu surface: its web page's template. Every surface has one
    /// since the web got «Документи» (2026-12-25); a route outside the
    /// server's set is refused, which `AssistantTests` holds.
    static func surface(_ surface: AppSurface) -> AssistantPageContext {
        AssistantPageContext(route: template(surface))
    }

    /// `AppSurface` is the web page without its farm; the template puts the
    /// farm back as the template's own placeholder.
    static func template(_ surface: AppSurface) -> String {
        "/t/[tenantSlug]\(surface.rawValue)"
    }
}

/// One event of a turn. The payload's own `type` names it; there is no
/// `event:` field to subscribe to, so a type this build does not know
/// decodes as `.unknown` and is ignored — an older phone keeps working
/// against a newer server.
///
/// There is no `error` event, by design: every end is `refusal`, `halt` or
/// `done`. A connection that closes without one of those is a transport
/// failure and nothing else.
enum AssistantEvent: Decodable, Equatable, Sendable {
    /// The conversation this turn belongs to: first, before any work, so a
    /// stream that drops still leaves the phone holding it.
    case conversation(id: String)
    case thinking
    case toolCall(name: String)
    case toolResult(name: String, ok: Bool, truncated: Bool)
    /// `promotions` (#508, agri-saas #2665): the catalogue's, beside the
    /// answer and never inside its text. Absent from the payload is none.
    /// Part of the answer as it is written (#587; agri-saas #2670): only the
    /// NEW text, whole sentences that cleared the server's egress scan.
    /// Provisional: `answer` replaces it. `seq` counts from 0, and a gap
    /// means a part was lost. `restarted`: the server began the answer again
    /// (a retry), and this part's text replaces everything before it.
    case answerDelta(text: String, seq: Int, restarted: Bool = false)
    /// `document` (#661, agri-saas#3158): a ДНЕВНИК PDF offered as a
    /// download. Absent, unknown or unreadable is none — never the answer.
    /// `open` (#909, agri-saas #3897): the page the person asked for.
    /// `choices`: up to five, when what they said fits more than one record.
    /// A page this build does not have is left out.
    /// `replies` (agri-saas #4123): what the question may be answered with,
    /// the farm's crops or a crop's growth stages.
    /// `proposals` (#907, agri-saas #3890): every form of the answer, in the
    /// order they were said. `proposal` stays the last of them, for the
    /// builds from before; a server that sends no list has only that one.
    case answer(text: String, links: [AssistantLink], proposal: AssistantProposal?,
                promotions: [AssistantPromotion] = [], documents: [AssistantDocument] = [],
                open: AssistantScreenTarget? = nil, choices: [AssistantScreenTarget] = [],
                proposals: [PreparedForm] = [], replies: [String] = [])
    /// No answer, and not a fault: the reason is a CODE, and `message` the
    /// server's sentence for it in the person's language, when it sends one.
    case refusal(reason: String, message: String?)
    /// A bound was reached: what came before is real but incomplete.
    /// Exactly `{type, code, message}` (backend 2, measured 2026-11-01): no
    /// counts ride on it, and the per-turn signals are `done`'s (#499).
    case halt(outcome: String, message: String?)
    /// The turn is over. `truncatedAny` / `partialAny` (agri-saas #2648):
    /// some read was shortened, or did not gather everything, even when a
    /// halt of higher precedence (time, tool calls) was the one sent.
    case done(truncatedAny: Bool, partialAny: Bool = false)
    case unknown(type: String)

    private enum CodingKeys: String, CodingKey {
        case type, name, ok, truncated, text, links, proposal, code, reason, outcome, truncatedAny, partialAny, message
        case promotions
        case document, documents
        case open, choices, replies
        case proposals
        case conversationId
        case seq, restarted
    }

    /// Every download of the answer (agri-saas #3900), or the one an older
    /// server sends. One this build does not know is left out, never the rest.
    private static func documents(_ c: KeyedDecodingContainer<CodingKeys>) -> [AssistantDocument] {
        struct Lossy: Decodable {
            let value: AssistantDocument?
            init(from decoder: any Decoder) throws { value = try? AssistantDocument(from: decoder) }
        }
        if let all = (try? c.decodeIfPresent([Lossy].self, forKey: .documents)) ?? nil { return all.compactMap(\.value) }
        return ((try? c.decodeIfPresent(AssistantDocument.self, forKey: .document)) ?? nil).map { [$0] } ?? []
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let type = try c.decode(String.self, forKey: .type)
        switch type {
        case "conversation":
            // No id is a frame this phone cannot use: read as unknown, so it
            // costs the follow-up, never the answer.
            if let id = try? c.decode(String.self, forKey: .conversationId), !id.isEmpty {
                self = .conversation(id: id)
            } else {
                self = .unknown(type: type)
            }
        case "thinking":
            self = .thinking
        case "tool_call":
            self = .toolCall(name: (try? c.decode(String.self, forKey: .name)) ?? "")
        case "tool_result":
            self = .toolResult(name: (try? c.decode(String.self, forKey: .name)) ?? "",
                               ok: (try? c.decode(Bool.self, forKey: .ok)) ?? false,
                               truncated: (try? c.decode(Bool.self, forKey: .truncated)) ?? false)
        case "answer_delta":
            // A part with no text or no sequence is one this phone cannot
            // place: skipped, and the whole `answer` still comes.
            if let text = try? c.decode(String.self, forKey: .text), let seq = try? c.decode(Int.self, forKey: .seq) {
                self = .answerDelta(text: text, seq: seq,
                                    restarted: (try? c.decodeIfPresent(Bool.self, forKey: .restarted)) ?? false)
            } else {
                self = .unknown(type: type)
            }
        case "answer":
            self = .answer(text: try c.decode(String.self, forKey: .text),
                           links: (try? c.decodeIfPresent([AssistantLink].self, forKey: .links)) ?? [],
                           proposal: try? c.decodeIfPresent(AssistantProposal.self, forKey: .proposal),
                           promotions: ((try? c.decodeIfPresent([AssistantPromotion.Lossy].self, forKey: .promotions))
                               ?? nil)?.compactMap(\.value) ?? [],
                           documents: Self.documents(c),
                           open: ((try? c.decodeIfPresent(AssistantScreenTarget.Lossy.self, forKey: .open))
                               ?? nil)?.value,
                           choices: ((try? c.decodeIfPresent([AssistantScreenTarget.Lossy].self, forKey: .choices))
                               ?? nil)?.compactMap(\.value) ?? [],
                           proposals: ((try? c.decodeIfPresent([PreparedForm.Lossy].self, forKey: .proposals))
                               ?? nil)?.compactMap(\.value) ?? [],
                           replies: ((try? c.decodeIfPresent([String].self, forKey: .replies)) ?? nil) ?? [])
        case "refusal":
            // `code` (agri-saas #2595); `reason` was the draft's name for it.
            let code = (try? c.decode(String.self, forKey: .code)) ?? (try? c.decode(String.self, forKey: .reason))
            self = .refusal(reason: code ?? "", message: try? c.decodeIfPresent(String.self, forKey: .message))
        case "halt":
            let code = (try? c.decode(String.self, forKey: .code)) ?? (try? c.decode(String.self, forKey: .outcome))
            self = .halt(outcome: code ?? "", message: try? c.decodeIfPresent(String.self, forKey: .message))
        case "done":
            self = .done(truncatedAny: (try? c.decode(Bool.self, forKey: .truncatedAny)) ?? false,
                         partialAny: (try? c.decode(Bool.self, forKey: .partialAny)) ?? false)
        default:
            self = .unknown(type: type)
        }
    }

    /// Whether the turn is over once this arrives.
    var ends: Bool {
        switch self {
        case .refusal, .halt, .done: true
        default: false
        }
    }
}

/// A screen the answer points at: a web page route the server checked
/// against its page table before sending (a link to nothing is dropped
/// there), and the Bulgarian words for it. Links are a field, never Markdown
/// in the answer's text (agri-saas #2578).
struct AssistantLink: Decodable, Equatable, Sendable, Hashable {
    let route: String
    let label: String

    /// The route without a leading `/t/<farm>`, which a link may or may not
    /// carry: the farm is the one open either way.
    var page: String {
        let parts = route.split(separator: "/", omittingEmptySubsequences: false)
        guard parts.count >= 3, parts[0].isEmpty, parts[1] == "t" else { return route }
        return "/" + parts.dropFirst(3).joined(separator: "/")
    }

    /// The bar tab the route is, when it is one.
    var surface: AppSurface? { AppSurface(rawValue: page) }

    /// The one thing the route names — `/farm-tasks/{id}`, `/locations/{id}`,
    /// with the REAL id, which the server sends only for a record the turn
    /// read — as a notification's link names it (`PushLink`), in the farm
    /// the person has open.
    func screen(inFarm farm: String?) -> AppRoute? {
        guard let farm, !farm.isEmpty else { return nil }
        return PushLink.parse("/t/\(URLEscape.segment(farm))\(page)").map(AppRoute.init)
    }
}
