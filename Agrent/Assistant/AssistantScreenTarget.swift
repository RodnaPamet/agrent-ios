import Foundation

/// A page the answer opens, or offers as one of a few (#909, agri-saas
/// `open-screen.ts`).
struct AssistantScreenTarget: Decodable, Hashable, Sendable {
    /// What the server decided about opening it.
    enum Mode: String, Decodable, Sendable {
        /// Asked for plainly, one match, nothing read from strangers' text.
        case now
        /// The person presses first.
        case tap
    }

    /// nil for a page only the website has: then `web` says which.
    let destination: AssistantDestination?
    /// The page inside the farm, for one opened from the website (#910).
    let web: String?
    /// «Отвори парцел: Нива 3, …», in the server's words.
    let label: String
    let id: String?
    /// The filters to open it with, by the server's names.
    let params: [String: String]
    let mode: Mode

    enum CodingKeys: String, CodingKey { case key, label, id, params, mode, web, outsideFarm }

    init(destination: AssistantDestination?, label: String, id: String? = nil,
         params: [String: String] = [:], mode: Mode = .tap, web: String? = nil) {
        self.destination = destination
        self.web = web
        self.label = label
        self.id = id
        self.params = params
        self.mode = mode
    }

    /// Fails on a page this build does not have, and `Lossy` then drops it:
    /// a button that opens nothing is worse than none.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let key = try c.decode(String.self, forKey: .key)
        destination = AssistantDestination(rawValue: key)
        if destination == nil {
            let address = try? c.decodeIfPresent(String.self, forKey: .web)
            guard AssistantWebScreen(rawValue: key) != nil, let address, !c.contains(.outsideFarm),
                  FarmWebAddress.page(address, farm: "x") != nil else {
                throw DecodingError.dataCorruptedError(forKey: .key, in: c, debugDescription: "unknown screen \(key)")
            }
            web = address
        } else {
            web = nil
        }
        label = try c.decode(String.self, forKey: .label)
        id = try? c.decodeIfPresent(String.self, forKey: .id)
        params = (try? c.decodeIfPresent([String: String].self, forKey: .params)) ?? [:]
        // Anything this build does not know waits for the person.
        mode = (try? c.decodeIfPresent(Mode.self, forKey: .mode)) ?? .tap
    }

    struct Lossy: Decodable {
        let value: AssistantScreenTarget?
        init(from decoder: Decoder) throws { value = try? AssistantScreenTarget(from: decoder) }
    }

    /// The record's own name, the label's part after the page's title.
    var recordName: String? {
        guard id != nil, let colon = label.range(of: ": ") else { return nil }
        let name = label[colon.upperBound...].trimmingCharacters(in: .whitespaces)
        return name.isEmpty ? nil : name
    }

    var opening: AssistantDestination.Opening? { opening(onOneScreen: false) }

    func opening(onOneScreen: Bool) -> AssistantDestination.Opening? {
        destination?.opening(id: id, name: recordName, onOneScreen: onOneScreen)
    }

    /// Why this person cannot be shown it, or nil when they can. The server
    /// has asked that already for a page of the website, and the page asks
    /// again.
    func unavailable(for reader: AssistantReader) -> String? { destination?.unavailable(for: reader) }
}
