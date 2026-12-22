import SwiftUI

/// The web's `dashboard.publicProfilePrompt` words (agri-saas #2782).
enum ProfilePromptText {
    static let title = "Публикувайте стопанството си"
    static let body = "Публична страница с името, културите и областта на стопанството позволява на купувачи и "
        + "партньори да Ви намерят и да споделят връзката във Viber или с QR код."
    static let membersOnly = "Докато не я публикувате, стопанството е видимо само за членовете му. "
        + "ЕИК, адресът и полетата Ви не се публикуват."
    static let open = "Към публичния профил"
    static let notNow = "Не сега"
}

/// «Публикувайте стопанството си» at the top of «Дом» (owner ruling
/// 2026-12-20, agri-saas #2782): every new farm is asked ONCE whether to
/// publish its page.
///
/// Drawn only when the SERVER says this person should be asked
/// (`FarmBrandAPI.shouldPrompt`), so it holds no rule of its own: a second
/// copy is how a card and the web would come to disagree about whether a
/// farm already answered.
///
/// Two ways out, both ending the ask:
///
/// - «Към публичния профил» opens the editor, where the farm picks its
///   address and agrees to the consent text. Publishing there is what ends
///   the card; the card publishes nothing, because the consent is shown in
///   full only in the editor.
/// - «Не сега» is kept by the server for the whole farm, so no device asks
///   again (NOT FIRED from development: it is the farm's answer).
///
/// A list row, as `PushInviteRow` is, for the same reason: chrome above the
/// list costs pull-to-refresh.
struct PublicProfilePromptRow: View {
    /// Called as the editor is pushed, so «Дом» knows to ask again on return.
    let opened: () -> Void
    let notNow: () -> Void
    /// Read here, inside the stack: `RoutedStack` sets it on its content, and
    /// «Дом»'s own body sits outside that.
    @Environment(\.pushRoute) private var pushRoute

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Image(systemName: "globe")
                .foregroundStyle(Palette.Gold.text)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 10) {
                Text(ProfilePromptText.title)
                    .font(.headline)
                    .accessibilityAddTraits(.isHeader)
                Text(ProfilePromptText.body)
                    .fixedSize(horizontal: false, vertical: true)
                Text(ProfilePromptText.membersOnly)
                    .font(.footnote)
                    .foregroundStyle(Palette.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
                AdaptiveRow {
                    Button(ProfilePromptText.open) {
                        opened()
                        pushRoute(.publicProfileEditor)
                    }
                        .prominentButton()
                        .accessibilityInputLabels(A11y.spokenNames(ProfilePromptText.open, "Публичен профил",
                                                                   "Public profile"))
                    Button(ProfilePromptText.notNow, action: notNow)
                        .accessibilityInputLabels(A11y.spokenNames(ProfilePromptText.notNow, "Not now"))
                }
            }
            Spacer(minLength: 0)
        }
        // Each button its own target inside the row.
        .buttonStyle(.borderless)
        .padding(.vertical, 4)
        .accessibilityElement(children: .contain)
    }
}
