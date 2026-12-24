import SwiftUI

/// «Вече имате профил в Agrent?», for a person whose account was just made by
/// «Вход с Apple» with a hidden address (agri-saas #3872). On the screens a new
/// account is held at, before a key is spent on it or anything accepted; both
/// have the «Изход» it names. Draws nothing for anybody else.
///
/// A view of its own, with nothing passed in, so typing a key beside it does
/// not read the Keychain again for every letter.
struct RelayAccountNotice: View {
    @Environment(AuthClient.self) private var auth

    var body: some View {
        if auth.isNewRelayAccount {
            Section {
                Text(RelayAccountText.body)
                    .fixedSize(horizontal: false, vertical: true)
            } header: {
                SectionHeader(RelayAccountText.title)
            }
            .pageRow()
        }
    }
}

/// The web's `relayAccount` and `otherAccountHint`, with this app's names for
/// where the connecting is done.
enum RelayAccountText {
    static let title = "Вече имате профил в Agrent?"
    static let body = "Влязохте с Apple със скрит имейл, затова Ви създадохме нов, празен профил. Ако вече имате "
        + "профил, не продължавайте тук. Изберете «Изход», влезте в стария си профил, отворете "
        + "„Профил“ → „\(SignInMethodsText.title)“ и изберете „Свържете Apple“. Тогава Apple ще отваря него, "
        + "а този празен профил ще бъде затворен."

    /// Beside Apple's button, before the second account exists.
    static let beforeApple = "Вече имате профил? Влезте в него и свържете Apple от „Профил“, за да не създадете втори."

    /// Where a person with no farm lands, whichever way they came in.
    static let noFarmHint = "Вече имате профил в Agrent, но с друг имейл или друг вход? Не създавайте нов. Излезте, "
        + "влезте в стария си профил, отворете „Профил“ → „\(SignInMethodsText.title)“ и свържете Apple или Google "
        + "оттам. Това важи и за вход с Apple със скрит имейл."
}
