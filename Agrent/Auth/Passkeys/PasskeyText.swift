import Foundation

/// The words, in plain Bulgarian. «passkey» stays in Latin (owner,
/// 2026-12-10): «ключ за достъп» is already the AGR license key.
enum PasskeyText {
    static let signIn = "Вход с passkey"
    static let signInFailed = "Входът с passkey не успя. Опитайте отново или изберете друг начин."

    static let title = "Passkey"
    static let intro = "Влизайте с Face ID вместо с Google или Apple. Passkey, добавен тук, работи и в уеб версията."
    static let add = "Добави passkey"
    static let added = "Passkey е добавен."
    static let addFailed = "Passkey не беше добавен. Опитайте отново."
    static let password = "Текуща парола"
    static let passwordHint = "Потвърдете, че сте Вие. След това iPhone ще поиска да създадете passkey."
    static let proceed = "Продължи"
    static let cancel = "Отказ"
    /// «Изход» is one page back, on «Профил».
    static let signInAgain = "За Ваша сигурност излезте от профила и влезте отново, преди да добавите passkey. "
        + "След това имате десет минути да го добавите."
    static let none = "Още нямате passkey."
    static let remove = "Премахни"
    static let removed = "Passkey е премахнат."
    static let removeFailed = "Passkey не беше премахнат. Опитайте отново."
    static let removeTitle = "Да премахнем ли този passkey?"
    static let removeMessage = "С него вече няма да може да се влиза в профила Ви."
    static let unnamed = "Passkey"
    static let neverUsed = "Още не е ползван"

    static func addedOn(_ date: Date) -> String { "Добавен на \(BgDate.full(date))" }
    static func lastUsed(_ date: Date) -> String { "Последно ползван на \(BgDate.full(date))" }
}
