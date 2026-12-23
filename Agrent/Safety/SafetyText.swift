import Foundation

/// The words, in plain Bulgarian and the web's where the web has them.
enum SafetyText {
    static let report = "Сигнализирай"
    static let reportListing = "Сигнализирай обявата"
    static let reportFarm = "Сигнализирай страницата"
    static let reportTitle = "Сигнал"
    static let reportIntro = "Кажете ни какво не е наред и ще го разгледаме. Може да изпратите сигнал и без да пишете нищо."
    static let reasonHeader = "Какъв е проблемът?"
    static let detailHeader = "Нещо, което искате да добавите (по избор)"
    static let detailPrompt = "Какво да разгледаме?"
    static let detailHint = "Не пишете лични данни на хора, които ги няма в съдържанието."
    static let send = "Изпрати"
    static let sent = "Сигналът е изпратен. Ще го разгледаме. Решението ще видите в „Профил“ → „\(myReports)“."

    // MARK: «Моите сигнали» (agri-saas #3876, the web's words)

    static let myReports = "Моите сигнали"
    static let noReports = "Не сте подавали сигнали."
    static let reportsFooter = "Когато решим сигнал, ще Ви пишем и на имейла. Казваме Ви дали сме предприели действие, но не и какво точно, защото то засяга друг човек."
    static let subjects = [
        "LISTING": "Обява",
        "MESSAGE": "Съобщение в борсата",
        "PROFILE": "Профил",
        "THREAD": "Разговор",
        "DIRECT_MESSAGE": "Лично съобщение",
        "CHANNEL_POST": "Публикация в канал",
        "ACCOUNT": "Профил на потребител",
    ]
    static let statuses = [
        "RECEIVED": "Получен",
        "TRIAGED": "Преглежда се",
        "ACTIONED": "Предприехме действие",
        "REJECTED": "Не предприехме действие",
    ]
    static func reportedOn(_ date: Date) -> String { "Подаден на \(BgDate.full(date))" }
    static func reportNumber(_ id: String) -> String { "№ \(id)" }
    static let sentHeader = "Благодарим"

    static let block = "Блокирай потребителя"
    static let blockTitle = "Да блокираме ли този потребител?"
    static let blockMessage = "Няма да може да Ви пише. Публикациите му в каналите няма да се показват при Вас. Той не научава, че сте го блокирали. Може да го отблокирате от «Профил»."
    /// Said to a seller, who also has the exchange's own block on the same
    /// screen — the two do different things (agri-saas P5.3).
    static let distinctFromExchange = "Това е различно от «Блокирай» за обявата."
    static let blocked = "Потребителят е блокиран."
    static let blockFailed = "Потребителят не може да бъде блокиран. Опитайте отново."

    static let blockedPeople = "Блокирани потребители"
    static let noneBlocked = "Не сте блокирали никого."
    static let blockedFooter = "Блокираният не научава за това. Отблокирането също е без известие."
    static let unnamed = "Потребител без публично име"
    static let unblock = "Отблокирай"
    static let unblocked = "Потребителят е отблокиран."
    static let unblockFailed = "Потребителят не може да бъде отблокиран. Опитайте отново."

    static func blockedOn(_ date: Date) -> String { "Блокиран на \(BgDate.full(date))" }
}
