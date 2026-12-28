import Foundation

/// What a message may carry besides its words (agri-saas #3859): one value,
/// so a surface whose messages are words alone says nothing about it.
struct ChatExtras: Equatable, Sendable {
    /// A photograph, whose bytes are fetched by the message's id.
    var hasPhoto = false
    /// In the order they were first given.
    var reactions: [ChatReaction] = []
    /// Changed by its sender since it was sent.
    var edited = false
    /// The message it answers.
    var quote: ChatQuote?
    var link: ChatLinkCard?

    /// With my own `emoji` put on or taken off, as the server will answer it
    /// next — so a tap shows at once, on a message of any age: the refetch
    /// after a write brings only the newest page.
    func reacting(_ emoji: String, on: Bool) -> ChatExtras {
        var next = self
        if let index = next.reactions.firstIndex(where: { $0.emoji == emoji }) {
            guard next.reactions[index].mine != on else { return self }
            next.reactions[index].mine = on
            next.reactions[index].count += on ? 1 : -1
            if next.reactions[index].count <= 0 { next.reactions.remove(at: index) }
        } else if on {
            next.reactions.append(ChatReaction(emoji: emoji, count: 1, mine: true))
        }
        return next
    }
}

/// The message another one answers, as the server previews it.
struct ChatQuote: Equatable, Sendable {
    /// Whose words they are, as a bubble's caption says: «Вие», or the name.
    let author: String
    let mine: Bool
    /// Its words, or what stands for them: a photo, a removed message.
    let text: String

    init(author: String, mine: Bool, body: String?, deleted: Bool) {
        self.author = author
        self.mine = mine
        text = deleted ? ChatWords.deleted : (body.flatMap { $0.isEmpty ? nil : $0 } ?? ChatWords.photo)
    }

    var heading: String { mine ? "Отговор на Ваше съобщение" : "Отговор на \(author)" }

    /// Read before the answer itself. Cut short: the whole message is a few
    /// swipes up, and it may be 4000 characters.
    var spoken: String {
        let start = text.count > 120 ? String(text.prefix(120)) + "…" : text
        return "\(heading): \(start)"
    }
}

/// The page a message links to, as the server read it when it was sent.
struct ChatLinkCard: Equatable, Sendable {
    let url: URL
    let title: String?
    let description: String?

    /// Nil unless the address is https, the only kind the server stores.
    init?(url: String, title: String?, description: String?) {
        guard let parsed = URL(string: url), parsed.scheme?.lowercased() == "https", parsed.host() != nil else { return nil }
        self.url = parsed
        self.title = title.flatMap { $0.isEmpty ? nil : $0 }
        self.description = description.flatMap { $0.isEmpty ? nil : $0 }
    }

    /// Where it leads. Always shown: the title is the page's to choose, and
    /// a page can call itself anything.
    var host: String { url.host() ?? url.absoluteString }
    var spoken: String { "Връзка: " + [title, host].compactMap { $0 }.joined(separator: ", ") }

    /// The first https address in what is being sent, for the server to make
    /// a card of; nil for none.
    ///
    /// Only what the server certainly takes (`httpsUrl()`: https, at most
    /// 2000 long): a card is a courtesy, and an address it refused would
    /// refuse the message with it. «agrent.bg» alone is left as words, since
    /// guessing its scheme is not what the person wrote. Nor one that carries
    /// a user name or a password.
    static func address(in text: String) -> String? {
        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else { return nil }
        for match in detector.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
            guard let range = Range(match.range, in: text), text[range].lowercased().hasPrefix("https://"),
                  let url = match.url, url.scheme?.lowercased() == "https", url.user() == nil, url.password() == nil,
                  let host = url.host(), host.contains("."), url.absoluteString.utf16.count <= 2000,
                  // Of a longer one the detector may answer only the start,
                  // which is another page.
                  text[range.lowerBound...].prefix(while: { !$0.isWhitespace }).utf16.count <= 2000
            else { continue }
            return url.absoluteString
        }
        return nil
    }
}

/// One emoji on a message, and who put it there.
struct ChatReaction: Equatable, Sendable, Identifiable {
    let emoji: String
    var count: Int
    /// I am one of them, so a tap takes mine off.
    var mine: Bool
    var id: String { emoji }

    /// The ones the app offers. The server takes any; one it does not offer
    /// here, put on from the web, still shows and still answers a tap.
    ///
    /// With a word each: a row that is an emoji alone has no name to say to
    /// Voice Control.
    static let offered: [(emoji: String, name: String)] = [
        ("👍", "Харесвам"), ("❤️", "Сърце"), ("😄", "Смях"),
        ("😮", "Учудване"), ("😢", "Тъга"), ("🙏", "Благодаря"),
    ]

    /// One emoji written two ways: «❤» with and without the mark that asks
    /// for its coloured form. The server compares the text, so mine is taken
    /// off exactly as it was put on, from whichever device.
    static func same(_ one: String, _ other: String) -> Bool { plain(one) == plain(other) }

    private static func plain(_ emoji: String) -> String {
        String(String.UnicodeScalarView(emoji.unicodeScalars.filter { $0.value != 0xFE0F }))
    }

    /// «👍 Харесвам», or the emoji alone for one not offered.
    static func title(_ emoji: String) -> String {
        offered.first { same($0.emoji, emoji) }.map { "\($0.emoji) \($0.name)" } ?? emoji
    }

    /// The word alone, for Voice Control.
    static func name(_ emoji: String) -> String {
        offered.first { same($0.emoji, emoji) }?.name ?? emoji
    }

    /// What VoiceOver says of a chip. Two people, so it is me, them, or both.
    var spoken: String {
        let who = mine ? (count > 1 ? "от Вас и от другата страна" : "от Вас") : "от другата страна"
        return "Реакция \(ChatReaction.title(emoji)), \(who)"
    }
}

/// Words the conversation's own controls say, the web's `chat.*` where it
/// has them.
enum ChatWords {
    /// A message that is a photograph, wherever it is named rather than drawn.
    static let photo = "Снимка"
    static let addPhoto = "Добави снимка"
    static let removePhoto = "Махни снимката"
    static let openPhoto = "Отвори снимката"
    static let messageActions = "Действия със съобщението"
    static let reply = "Отговори"
    static let clearQuote = "Спри отговора"
    static let edit = "Редактирай"
    static let edited = "редактирано"
    static let openLink = "Отвори връзката"
    /// Written with no signal (the owner's words, agri-saas OD7).
    static let waiting = "Чака сигнал"
    static let resend = "Изпрати отново"
    static let deleteWaiting = "Изтрий"
    /// The same for one that may have arrived: only this copy of it goes.
    static let forgetWaiting = "Изтрий от телефона"
    /// The web's two words: Борса's for its threads, and the personal
    /// conversations' own.
    static let removed = "Съобщението е премахнато"
    static let deleted = "Съобщението е изтрито"
    static let photoUnreadable = "Снимката не може да бъде прочетена. Изберете друга."
}
