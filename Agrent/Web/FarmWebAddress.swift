import Foundation

/// Where a web page of the farm is, and where it may lead (#910).
///
/// Pure rules, apart from the view, because they are the whole of its safety:
/// the page is signed in as this person, so it stays on Agrent's own address,
/// and it never shows what is paid for (App Store rule 3.1.1).
enum FarmWebAddress {
    /// The server's exchange of this app's token for a web session, answered
    /// with a cookie and a redirect to `next` (agri-saas
    /// `api/auth/native/adopt`). The cookie holds the SAME session as the
    /// token, so ending that session ends the page's as well.
    static let adopt = "/api/auth/native/adopt"

    /// A page inside the farm, `/rent?tab=…`, as an address of the site.
    /// nil for anything that is not a plain path: it came over the wire.
    static func page(_ inside: String, farm: String?) -> String? {
        guard let farm, !farm.isEmpty, inside.hasPrefix("/"), !inside.hasPrefix("//"), !inside.contains("\\"),
              !inside.contains(".."), let parts = URLComponents(string: inside),
              parts.scheme == nil, parts.host == nil, parts.fragment == nil,
              !isPaidFor(parts.path)
        else { return nil }
        return ["", "t", farm].joined(separator: "/") + inside
    }

    /// `next` as one query value: a page with its own `?` and `&` stays whole.
    static func signedIn(_ page: String) -> String? {
        var plain = CharacterSet.alphanumerics
        plain.insert(charactersIn: "-._~/")
        return page.addingPercentEncoding(withAllowedCharacters: plain).map { "\(adopt)?next=\($0)" }
    }

    /// What to do with an address the page wants to go to.
    enum Step: Equatable {
        case stay
        /// The site asks to sign in: the session ended while the page was up.
        case signedOut
        /// A page of ours that this app does not show.
        case refused
        /// Another farm's: the site has a switch of its own, and what is saved
        /// there would go to a farm the app does not have open.
        case otherFarm
        /// Somebody else's: the system opens it, and this session stays here.
        case outside
    }

    static func step(to url: URL, farm: String? = nil) -> Step {
        guard let scheme = url.scheme?.lowercased() else { return .refused }
        if scheme == "about" { return .stay }
        guard scheme == "https" else {
            // A phone number and an email address are for the system. A file or
            // a script is for nobody.
            return ["http", "tel", "mailto"].contains(scheme) ? .outside : .refused
        }
        guard url.host()?.lowercased() == Config.baseURL.host()?.lowercased(), url.port == nil else { return .outside }
        let path = url.path()
        if isPaidFor(path) { return .refused }
        if ["/login", "/register", "/start"].contains(path) { return .signedOut }
        if let farm, let other = Self.farm(in: path), other != farm { return .otherFarm }
        return .stay
    }

    /// The farm a page of the site belongs to: `/t/{farm}/…`.
    static func farm(in path: String) -> String? {
        let parts = path.split(separator: "/")
        guard parts.count > 1, parts[0] == "t" else { return nil }
        return String(parts[1]).removingPercentEncoding ?? String(parts[1])
    }

    /// The subscription's pages. By the word anywhere in the path, not by a
    /// list of addresses: a new one must not slip past an old build.
    static func isPaidFor(_ path: String) -> Bool {
        path.lowercased().split(separator: "/").contains { part in
            ["billing", "pricing", "checkout", "subscribe", "upgrade"].contains(where: part.hasPrefix)
        }
    }
}
