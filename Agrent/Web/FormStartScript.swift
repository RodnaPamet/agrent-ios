import Foundation

/// What runs in a farm's web page before it draws (#910).
///
/// Two things, both agreed with the site by name: `data-embedded` makes it
/// leave out its own menu (agri-saas `globals.css`), and a prepared form is
/// left in `sessionStorage` where the page looks for it (agri-saas
/// `src/lib/assistant/form-start.ts`). Never in the address: that is kept in
/// logs and in the page's history, and a rent or a name belongs in neither.
enum FormStartScript {
    static func source(page: String, draft: JSONValue?) -> String {
        let embedded = "document.documentElement.setAttribute('data-embedded', '');"
        guard let draft, let path = literal(String(page.prefix { $0 != "?" })),
              let data = try? JSONEncoder().encode(draft), let text = literal(String(decoding: data, as: UTF8.self))
        else { return embedded }
        // Once: the script runs again whenever the page is loaded again, and
        // a form that was saved would open filled a second time.
        return """
        \(embedded)
        try {
          if (location.pathname === \(path) && !sessionStorage.getItem('agrent.form-start.given')) {
            sessionStorage.setItem('agrent.form-start.given', '1');
            sessionStorage.setItem('agrent.form-start', JSON.stringify({
              page: \(path), at: Date.now(), draft: JSON.parse(\(text))
            }));
          }
        } catch (e) {}
        """
    }

    /// A text as JavaScript writes it, quotes included. The draft goes through
    /// here too and is parsed on the other side, so nothing in it can be code.
    private static func literal(_ text: String) -> String? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .withoutEscapingSlashes
        guard let data = try? encoder.encode(text) else { return nil }
        // Two line ends that JSON allows bare in a text and older JavaScript
        // does not.
        return String(decoding: data, as: UTF8.self)
            .replacingOccurrences(of: "\u{2028}", with: "\\u2028")
            .replacingOccurrences(of: "\u{2029}", with: "\\u2029")
    }
}
