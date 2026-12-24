import Foundation

/// The words, the web's where the web has them (agri-saas #3872,
/// `account.security.signInMethods` and `relayAccount`). The phone has no
/// «Сигурност» page: the same thing is «Профил» → «Вход с Google и Apple».
enum SignInMethodsText {
    static let recentNeeded = "За да промените начините си за вход, влезте отново. Така знаем, че сте Вие. "
        + "Изберете «Изход», влезте и веднага след това направете промяната."
    /// In place of `recentNeeded` for somebody who could not come back.
    static let noWayBack = "За да промените начините си за вход, трябва да влезете отново, но Вие влизате с "
        + "Microsoft, а той вече не се предлага. Не излизайте от профила, защото няма да можете да се върнете. "
        + "Пишете на екипа на Agrent."
    static let farmWantsCode = "Едно от стопанствата Ви изисква код за двуфакторно потвърждение. "
        + "Отворете го, въведете кода и опитайте отново."

    static let title = "Вход с Google и Apple"
    static let intro = "Свържете Google или Apple с този профил и ще влизате в него и с двата. "
        + "Така вход с Apple и скрит имейл няма да създаде втори, празен профил."
    static let remove = "Премахни"

    static func connect(_ provider: SignInMethodsAPI.Provider) -> String { "Свържете \(provider.name)" }
    static func removeNamed(_ provider: SignInMethodsAPI.Provider) -> String { "Премахни \(provider.name)" }

    static func standing(_ method: SignInMethodsAPI.Method) -> String {
        if method.connected {
            return method.canDisconnect ? "Свързан" : "Това е единственият Ви начин за вход."
        }
        return method.connectableInApp ? "Не е свързан" : "Не е наличен тук"
    }

    // MARK: What became of it

    static let cancelled = "Свързването беше прекъснато. Нищо не е променено."
    static let expired = "Заявката изтече. Започнете отново."
    static let failed = "Не се получи. Нищо не е променено. Опитайте отново."

    static func done(_ done: SignInMethodsAPI.Completed, _ provider: SignInMethodsAPI.Provider) -> String {
        switch done.outcome {
        case .connected: "\(provider.name) е свързан. Вече можете да влизате и с него."
        case .alreadyConnected: "\(provider.name) вече е свързан с този профил."
        case .moved:
            if let date = done.otherAccountErasesAt {
                "\(provider.name) вече отваря този профил. Празният профил ще бъде изтрит на \(BgDate.fullEndingSentence(date))"
            } else {
                "\(provider.name) вече отваря този профил."
            }
        }
    }

    static func removed(_ provider: SignInMethodsAPI.Provider) -> String {
        "\(provider.name) е премахнат. Другите Ви устройства излязоха от профила."
    }

    // MARK: The two questions

    /// Names no provider: the title outlives the question by the length of
    /// the closing animation, when there is none left to name.
    static let moveTitle = "Този вход отваря друг, празен профил"
    static func moveBody(_ provider: SignInMethodsAPI.Provider) -> String {
        "Вероятно е създаден при предишно влизане с \(provider.name). В него няма стопанство, публикации или "
            + "съобщения. Искате ли \(provider.name) да отваря този профил? Празният профил ще бъде затворен сега "
            + "и изтрит по-късно."
    }
    static func moveConfirm(_ provider: SignInMethodsAPI.Provider) -> String { "Преместете \(provider.name) тук" }

    static let removeTitle = "Да премахнем ли този вход?"
    static func removeBody(_ provider: SignInMethodsAPI.Provider) -> String {
        "Вече няма да влизате с \(provider.name), а другите Ви устройства ще излязат от профила. Ако имейлът в "
            + "\(provider.name) е същият като на профила, следващо влизане с \(provider.name) ще го свърже отново."
    }
}
