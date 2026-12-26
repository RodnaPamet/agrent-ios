import Foundation

/// The words of dictation. The agreement's are a version of their own: change
/// what is sent, or to whom, and `version` changes with the server's.
enum VoiceText {
    static let version = "2026-12-24"

    static let title = "Диктуване"
    static let speak = "Диктувай"
    static let done = "Готово"
    static let cancel = "Откажи записа"
    static let listening = "Слушам…"
    static let working = "Разпознавам…"
    static let again = "Изпрати пак"
    static let settings = "Настройки"
    static let denied = "Няма достъп до микрофона. Разрешете го в настройките на телефона."
    static let notHeard = "Не Ви чух. Кажете го пак."
    static let failed = "Записът не стана. Опитайте отново."

    static let agree = "Съгласявам се"
    static let notNow = "Не сега"
    static let lead = "Гласът Ви се превръща в текст и той отива при Агрент като Ваш въпрос. Нищо не се записва без Вас."
    static let sent = [
        "Записът отива при Google и се обработва в Европейския съюз.",
        "Ако асистентът вижда данните на стопанството, с него отиват и имената на блоковете, парцелите, "
            + "продуктите, културите и хората, за да бъдат чути правилно.",
        "Agrent не пази нито записа, нито тези имена.",
    ]
    static let change = "Можете да спрете диктуването по всяко време в „Профил“."

    static let farmOffTitle = "Диктуването е изключено за стопанството"
    static let farmOn = "Включи за стопанството"

    static let readAloud = "Прочети на глас"
    static let stopReading = "Спри четенето"
    static let speaksBack = "Отговаряй с глас на въпрос с глас"

    static let personSwitch = "Диктуване с глас"
    static let farmSwitch = "Диктуване в стопанството"
    static let farmNote = "Хората в стопанството могат да говорят на Агрент, след като всеки от тях се съгласи. "
        + "Записите и имената от стопанството се обработват от Google в Европейския съюз. Agrent не ги пази."

    /// «0:07».
    static func clock(_ seconds: TimeInterval) -> String { VoiceNoteWords.clock(seconds) }
}
