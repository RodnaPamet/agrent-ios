import Foundation

/// The words of dictation. The agreement's are a version of their own: change
/// what is sent, or to whom, and `version` changes with the server's.
enum VoiceText {
    static let version = "2026-12-27"

    static let title = "Диктуване и глас"
    static let speak = "Диктувай"
    static let done = "Готово"
    static let cancel = "Откажи записа"
    static let listening = "Слушам…"
    static let working = "Разпознавам…"
    static let again = "Изпрати пак"
    static let settings = "Настройки"
    static let assistantSettings = "Настройки на Агрент"
    static let denied = "Няма достъп до микрофона. Разрешете го в настройките на телефона."
    static let notHeard = "Не Ви чух. Кажете го пак."
    static let failed = "Записът не стана. Опитайте отново."

    static let converse = "Разговор"
    static let endConversation = "Край"
    static let interrupt = "Прекъсни"
    static let thinking = "Мисля…"
    static let speakingNow = "Говоря…"
    /// VoiceOver spoke into the microphone, and what was recorded is gone.
    static let notListening = "Не слушам. Натиснете „Микрофон“ и кажете всичко отначало."
    static let soon = "Сега ще слушам…"
    static let afterTheTone = "Слушам след сигнала"
    static let microphone = "Микрофон"
    static let backToChatHint = "Отваря разговора"
    static let formIsReady = "Формата е готова на екрана. Проверете я и я запишете."
    static let tapToSave = "За да се запише, докоснете „Запази“."
    /// Asked for from the Action button, and it cannot begin.
    static let noConversation = "Разговорът не може да започне: гласът на Агрент не е включен или няма връзка."
    static let endedInSilence = "Разговорът спря, защото никой не говори."
    static let endedByCall = "Разговорът спря заради обаждане."
    static let endedByCallMidWord = "Разговорът спря заради обаждане. Каквото казвахте тогава, не е изпратено."
    static let endedByHeadphones = "Слушалките се изключиха и разговорът спря."
    static let endedWithoutVoice = "Разговорът спря, защото отговорът не можа да се прочете."
    static let endedSwitchedOff = "Разговорът спря, защото гласът на Агрент вече не е достъпен."
    static let endedByVoiceNote = "Разговорът спря заради гласовото съобщение."
    static let endedUnseen = "Разговорът спря, защото нямаше къде да се вижда, че слушам."
    static let endedWithWordsKept = "Разговорът спря. Каквото казахте, е в полето за въпрос."
    static let endedWithoutAnswer = "Разговорът спря, защото няма отговор."

    static let agree = "Съгласявам се"
    static let notNow = "Не сега"
    static let lead = "Гласът Ви се превръща в текст и той отива при Агрент като Ваш въпрос. Нищо не се записва без Вас."
    static let sent = [
        "Записът отива при Google и се обработва в Европейския съюз.",
        "Ако асистентът вижда данните на стопанството, с него отиват и имената на блоковете, парцелите, "
            + "продуктите, културите и хората, за да бъдат чути правилно.",
        "Ако стопанството включи гласа на Агрент, при Google отива и текстът на отговорите, които чувате.",
        "Agrent не пази нито звука, нито тези имена.",
    ]
    static let change = "Можете да оттеглите съгласието си по всяко време в „Профил“."

    static let farmOffTitle = "Диктуването е изключено за стопанството"
    static let farmOn = "Включи за стопанството"

    static let readAloud = "Прочети на глас"
    static let stopReading = "Спри четенето"
    static let speaksBack = "Отговаряй с глас на въпрос с глас"

    static let aiVoiceSwitch = "Глас на Агрент (ИИ)"
    static let whichVoice = "Чий глас"
    static let hearVoice = "Чуй гласа"
    static let voiceSample = "Здравейте, аз съм Агрент. За утре имате една задача: преглед на комбайна."
    static let aiVoiceNote = "Агрент изговаря отговорите си с глас, създаден от изкуствен интелект. Текстът на отговора се обработва "
        + "от Google в Европейския съюз. Agrent не пази звука."

    static let personSwitch = "Диктуване с глас"
    static let farmSwitch = "Диктуване в стопанството"
    static let farmNote = "Хората в стопанството могат да говорят на Агрент, след като всеки от тях се съгласи. "
        + "Записите и имената от стопанството се обработват от Google в Европейския съюз. Agrent не ги пази."

    /// «0:07».
    static func clock(_ seconds: TimeInterval) -> String { VoiceNoteWords.clock(seconds) }
}
