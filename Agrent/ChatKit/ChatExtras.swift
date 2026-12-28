import Foundation

/// What a message may carry besides its words (agri-saas #3859): one value,
/// so a surface whose messages are words alone says nothing about it.
struct ChatExtras: Equatable, Sendable {
    /// A photograph, whose bytes are fetched by the message's id.
    var hasPhoto = false
    /// In the order they were first given.
    var reactions: [ChatReaction] = []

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
        ("👍", "Харесвам"), ("❤️", "Сърце"), ("😂", "Смях"),
        ("😮", "Изненада"), ("😢", "Тъга"), ("🙏", "Благодаря"),
    ]

    /// «👍 Харесвам», or the emoji alone for one not offered.
    static func title(_ emoji: String) -> String {
        offered.first { $0.emoji == emoji }.map { "\($0.emoji) \($0.name)" } ?? emoji
    }

    /// The word alone, for Voice Control.
    static func name(_ emoji: String) -> String {
        offered.first { $0.emoji == emoji }?.name ?? emoji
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
    static let photoUnreadable = "Снимката не може да бъде прочетена. Изберете друга."
}
