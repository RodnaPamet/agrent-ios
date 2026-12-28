import Foundation

/// Every word the assistant's sheet says that the model does not (#483).
/// Bulgarian only (owner, 2026-10-13): the stream carries CODES for its
/// refusals and stops, never prose, so each has its sentence here.
enum AssistantText {
    static let title = "Агрент"
    static let prompt = "Попитайте Агрент"
    static let ask = "Попитай"
    static let stop = "Спри отговора"
    /// Where the answer was stopped by the person.
    static let stopped = "Спряхте отговора."
    static let welcome = "Какво проверяваме?"
    static let intro = "Отговарям от записите на стопанството: задачи, дневник, склад, разходи, риск и цени. "
        + "Подготвям и формите. Вие проверявате и записвате."
    /// A mechanisator's (#915).
    static let introForOperator = "Казвам Ви какви задачи имате, отварям ги и подготвям коментар към тях. "
        + "Отварям и картата и казвам какъв е рискът по полетата."

    /// A past conversation, for a mechanisator (#915).
    static let onlyToRead = "Този разговор е само за четене."

    // MARK: - While a turn runs

    static let thinking = "Мисля…"
    static let reading = "Чета данните на стопанството…"

    /// What the wait says while a tool runs (owner, 2026-11-01: "a bit slow
    /// in answering"): the data being read, by the tool's name, so twenty
    /// seconds read as work being done rather than a stuck screen. A tool
    /// this build does not know is the general sentence above.
    static func reading(_ tool: String) -> String {
        switch tool {
        case "list_farm_tasks": "Чета задачите…"
        case "list_journal_entries": "Чета дневника…"
        case "list_blocks": "Чета блоковете…"
        case "analyze_block_risk": "Проверявам риска по парцелите…"
        case "grain_calculator": "Смятам в калкулатора…"
        case "list_cost_entries": "Чета разходите…"
        case "list_stock": "Гледам какво има в склада…"
        case "offer_file", "offer_diary_document": "Търся файла…"
        case "list_exchange_listings": "Чета обявите в Борса…"
        case "price_trends": "Проверявам цените…"
        case "list_promotions": "Чета офертите…"
        case "search_past_conversations": "Търся в предишните разговори…"
        case "parcel_risk_trend": "Проверявам риска по парцелите…"
        case "lunar_calendar": "Проверявам лунния календар…"
        case "soil_guide": "Чета за почвите…"
        case "open_screen": "Търся страницата…"
        case "propose_message": "Подготвям съобщението…"
        // Every form's: the server adds one more often than the app does.
        default: tool.hasPrefix("propose_") ? "Подготвям записа…" : reading
        }
    }

    /// After the data is read and before the answer arrives: the model
    /// writing it, which is the longest single wait.
    static let writing = "Пиша отговора…"

    /// The sheet's button for a fresh conversation (#507).
    static let newConversation = "Нов разговор"
    /// A past conversation of another farm: read, not continued, as on the web.
    static func fromFarm(_ name: String) -> String { "Стопанство: \(name)" }
    static func otherFarm(_ name: String) -> String {
        "Този разговор е за стопанство „\(name)“ и може да бъде продължен само там. Тук можете да го прочетете или да започнете нов."
    }
    static let openNow = "Отворен сега"
    /// A past conversation (#525): a turn the server holds but could not
    /// read, an answer that was never kept, an answer whose question the
    /// cap left out, and the note above a transcript that lost its start.
    static let unreadableTurn = "(тази реплика не може да бъде прочетена)"
    static let answerNotKept = "Отговорът не е запазен."
    static let earlierQuestion = "(по-ранен въпрос)"
    static let earlierLeftOut = "По-ранните реплики от този разговор не са показани."

    /// The connection went while the answer was coming (`AssistantKeepAlive`
    /// covers a short trip out of the app; this is past it, or the signal).
    static let lostMidAnswer = "Връзката прекъсна, преди отговорът да пристигне. Задайте въпроса отново."

    // MARK: - How a turn ended

    // ── The server's own sentences ──
    //
    // agri-saas #2595's catalogue (`messages/bg/app.json`, `errors.*`), word
    // for word. The server sends them itself, in the person's language; the
    // phone shows THAT when it is Bulgarian, and these only when it is not
    // — an `en` account, or an older server — because the phone shows no
    // English (owner, 2026-10-13). A copy pinned by test, never a second
    // wording.

    /// `refusal.reason`: no answer, and not a fault.
    static func refusal(_ code: String) -> String {
        switch code {
        case "ASSISTANT_NO_GROUNDING":
            "Не намерих нищо в данните на стопанството, с което да отговоря, и няма да предполагам."
        case "ASSISTANT_OUT_OF_SCOPE":
            "Това е извън онова, на което мога да отговоря от данните на стопанството."
        case "ASSISTANT_HIGH_STAKES_NEEDS_SOURCE":
            "Тук е нужна точна стойност от етикета на регистриран продукт, а аз не разполагам с такава. "
                + "Проверете етикета или се консултирайте с агроном."
        case "ASSISTANT_EGRESS_BLOCKED":
            "Спрях този отговор, защото изглеждаше, че съдържа идентификационни данни. Нищо не беше изпратено."
        case "ASSISTANT_INPUT_REJECTED":
            "Не можах да прочета въпроса безопасно. Опитайте да го формулирате иначе."
        // agri-saas #3818: not until the farm is verified. The web's words.
        case "ASSISTANT_FARM_NOT_VERIFIED":
            "Ще мога да отговарям, когато стопанството бъде потвърдено. "
                + "Дотогава функциите с изкуствен интелект не са достъпни за него."
        default:
            "Агрент не отговори на този въпрос."
        }
    }

    /// `halt.outcome`: the answer above is real but incomplete — except a
    /// provider failure, which can come before any answer, and says so.
    static func halt(_ outcome: String) -> String {
        switch outcome {
        case "ASSISTANT_TOOL_BUDGET":
            "Отговорът по-горе е верен, но непълен — достигнах ограничението колко мога да проверя за един въпрос."
        case "ASSISTANT_SPEND_CEILING":
            "Отговорът по-горе е непълен, защото стопанството достигна месечния си лимит за Агрент."
        case "ASSISTANT_BUDGET_IN_USE":
            "Други въпроси от стопанството още се обработват, затова спрях дотук и нищо не беше създадено. "
                + "Опитайте отново след малко."
        case "ASSISTANT_PAUSED":
            "Функциите с изкуствен интелект са временно спрени, затова спрях дотук и нищо не беше създадено. "
                + "Причината не е във Вашето стопанство."
        case "ASSISTANT_TIME_BUDGET":
            "Отговорът по-горе е непълен — отнемаше твърде дълго и спрях, вместо да Ви карам да чакате."
        case "ASSISTANT_PROVIDER_UNAVAILABLE":
            "Не успях да се свържа с модела. Данните на стопанството не бяха прочетени и нищо не беше създадено."
        case "ASSISTANT_TRUNCATED_RESULT":
            "Отговорът по-горе използва част от данните — един от списъците, които прочетох, беше твърде дълъг, "
                + "за да го използвам цял."
        // agri-saas #2648 (#490): a read that did not gather everything that
        // exists, such as satellite risk for 24 of a block's 30 parcels. Not
        // the truncation above: there the list was read and then shortened.
        // agri-saas #2663 (#506): the model REFUSED the request (a 400),
        // which used to come back as «could not reach the model». Ours, not
        // the person's, and it says so.
        case "ASSISTANT_REQUEST_REJECTED":
            "Моделът отказа заявката, така че няма отговор и нищо не беше създадено. "
                + "Това е наша грешка, не Ваша — моля, съобщете за нея."
        case "ASSISTANT_PARTIAL_DATA":
            "Отговорът по-горе е непълен — част от Вашите записи не можаха да бъдат включени, "
                + "така че го приемете като частична картина."
        default:
            "Отговорът е непълен."
        }
    }

    /// The sentence a refusal or a halt shows: the server's own, when it
    /// sent one in Bulgarian; the copy above otherwise.
    static func said(_ message: String?, else copy: String) -> String {
        if let message, UserMessage.isBulgarianSentence(message) { return message }
        return copy
    }

    // ── A prepared entry ──

    static let openEntry = "Отвори в «Нов запис»"
    /// An expense the assistant prepared (owner, 2026-11-20).
    static let openCost = "Отвори разхода"
    static let preparedCostNote = "Проверете сумата и вида и запишете."
    static let preparedNote = "Изберете парцелите и мерната единица и запазете."

    /// A delivery the assistant prepared (#905).
    static let openDelivery = "Отвори доставката"
    static let preparedDeliveryNote = "Проверете продукта и количеството и запишете."
    /// Under its button after a save whose answer was lost: the form it
    /// opens is the same one, still able to ask again.
    static let deliveryUnknown = "Може вече да е записана. Отворете я и натиснете „Опитай пак“ или проверете в „Склад“."
    static let costUnknown = "Може вече да е записан. Отворете го и натиснете „Опитай пак“ или проверете в „Разходи“."
    /// In the button's place once the person has saved what it opened.
    static let saved = "Записано"
    /// The same, when the answer prepared several and each says which it is.
    static func saved(_ what: String) -> String { "Записано: \(what)" }
    /// In its place when the entry is kept on the phone and not sent yet
    /// (#324). True after it has gone too: nothing here hears when it does.
    static let waiting = "Запазено на телефона. В „Дневник“ се вижда дали е изпратено."

    // ── The daily forms it fills (#907) ──
    //
    // Each note names the field or the task, because it is chosen from the
    // person's words: the wrong one must be seen before the tap.

    static let openTask = "Отвори задачата"
    static func preparedTaskNote(_ title: String) -> String {
        "„\(title)“. Проверете и запишете."
    }
    static let openFieldNote = "Отвори бележката"
    static func preparedFieldNoteNote(_ parcel: String) -> String {
        "За „\(parcel)“. Проверете и запишете."
    }
    static let openWeeds = "Отвори плевелите"
    static func preparedWeedsNote(_ parcel: String) -> String {
        "За „\(parcel)“. Проверете и запишете."
    }
    static let openCropSeason = "Отвори културата"
    static func preparedCropSeasonNote(_ parcel: String) -> String {
        "За „\(parcel)“. Проверете годината и културата и запишете."
    }
    static let openTaskClose = "Завърши задачата"
    static func preparedTaskCloseNote(_ task: String) -> String {
        "„\(task)“. Проверете отговорите и завършете."
    }

    static let openWebForm = "Отвори формата"
    static func preparedWebFormNote(_ form: String) -> String {
        "„\(form)“. Проверете данните и запишете."
    }

    // The forms that speak to somebody outside the farm: each says that the
    // person sends it, because nothing has gone yet.
    static let openTaskComment = "Отвори коментара"
    static let openListing = "Отвори обявата"
    static func preparedListingNote(_ what: String) -> String { "„\(what)“. Проверете и публикувайте Вие." }
    static let openInsurance = "Отвори заявката"
    static func preparedInsuranceNote(_ parcel: String) -> String {
        "Застраховка за „\(parcel)“. Проверете и изпратете Вие."
    }
    static let openOfferRequest = "Отвори заявката"
    static func preparedOfferNote(_ said: String) -> String { "Заявка до „\(said)“. Проверете и изпратете Вие." }
    static let openMessage = "Отвори съобщението"
    static func preparedMessageNote(_ said: String) -> String { "До „\(said)“. Прочетете го и го изпратете Вие." }
    /// On a listing's page, over the button that opens the conversation.
    static let messageReady = "Съобщението от Агрент е готово. Ще го видите в разговора, преди да го изпратите."
    static let channelGone = "Вече не сте в този канал. Отворете „Канали“, за да се присъедините."
    static let listingGone = "Тази обява вече не може да се редактира."
    static let parcelGone = "Парцелът не беше намерен."
    static let sent = "Изпратено"
    static func sent(_ what: String) -> String { "Изпратено: \(what)" }

    static let openChange = "Отвори промените"
    static func preparedChangeNote(_ record: String) -> String {
        "„\(record)“. Проверете промените и запишете."
    }
    /// Over the changed fields in the form itself.
    static let changesHeading = "Промени от Агрент"
    static let taskNotYours = "Само създателят и администраторите могат да редактират тази задача."
    static let recordNotRead = "Записът не можа да се зареди. Опитайте отново."

    // ── A page it opens (#909) ──

    /// On the button that leads back to the chat after a page opened.
    static let backToChat = "Назад към разговора"
    /// Beside a page this person cannot be shown, in place of its button.
    static let notYourRole = "Тази страница не е достъпна за Вашата роля."
    static let pageSwitchedOff = "Тази страница не е включена за Вас или за стопанството."
    /// A filter asked for that the page does not have (#909).
    static let filterLeftOut = "Тази страница няма всички филтри, които поискахте. Част от списъка може да е извън въпроса Ви."
    /// On a mechanisator's one screen, opened for some of their tasks (#915).
    static let allOfYourTasks = "Тук са всичките Ви задачи, не само тези, за които попитахте."
    /// A form is open under the chat. It is never closed for the person.
    static let waitsForAForm = "Имате отворена форма. Ще отворя страницата, след като я запишете или затворите."

    /// `done` with no answer before it.
    static let noAnswer = "Агрент няма отговор на този въпрос."

    /// The connection closed with no `refusal`, `halt` or `done`: the server
    /// never says "error", so this is the transport and nothing else.
    static let interrupted = "Връзката прекъсна, преди Агрент да довърши. Опитайте отново."

    /// 204: the route is off for this person.
    static let notForYou = "Агрент не е включен за Вас."
    static let noConnection = "Няма връзка с Агрент. Опитайте отново, когато има."
    static let switchedOff = "Агрент не е включен за това стопанство."

    /// The turn, as VoiceOver hears the answer arrive.
    static func answered(_ text: String) -> String { "Агрент отговори: \(text)" }
}
