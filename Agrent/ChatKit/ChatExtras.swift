import Foundation

/// What a message may carry besides its words (agri-saas #3859): one value,
/// so a surface whose messages are words alone says nothing about it.
struct ChatExtras: Equatable, Sendable {
    /// A photograph, whose bytes are fetched by the message's id.
    var hasPhoto = false
}

/// Words the conversation's own controls say, the web's `chat.*` where it
/// has them.
enum ChatWords {
    /// A message that is a photograph, wherever it is named rather than drawn.
    static let photo = "Снимка"
    static let addPhoto = "Добави снимка"
    static let removePhoto = "Махни снимката"
    static let openPhoto = "Отвори снимката"
    static let photoUnreadable = "Снимката не може да бъде прочетена. Изберете друга."
}
