import SwiftUI

/// The privacy notice, the terms and the contact page, from «Профил»
/// (agrent-ios #853). App Store 1.2 asks an app with user-generated content
/// for published contact information, and 5.1.1(i) for a privacy policy that
/// is easy to find in the app. Before this, the notice was reachable only from
/// «Изтриване на профила» and the supplier enquiry sheet, and the contact page
/// not at all.
///
/// All three are the web's public pages, opened in Safari: they are written
/// for people who are not signed in, and the contact page is the DSA single
/// point of contact (agri-saas `/dsa-contact`), which must be the same page
/// for everyone.
struct PolicyLinks: View {
    var body: some View {
        Section {
            ForEach(PolicyPage.allCases) { page in
                Link(destination: page.url) {
                    Label(page.title, systemImage: page.icon)
                }
                .accessibilityInputLabels(page.spokenNames)
            }
        }
    }
}

/// One of the web's public pages, as `PolicyLinks` lists them.
enum PolicyPage: String, CaseIterable, Identifiable, Sendable {
    case privacy = "/privacy"
    case terms = "/terms"
    case contact = "/dsa-contact"

    var id: String { rawValue }

    var url: URL { Config.baseURL.appending(path: rawValue) }

    var title: String {
        switch self {
        case .privacy: "Политика за поверителност"
        case .terms: "Общи условия"
        case .contact: "Контакт"
        }
    }

    var icon: String {
        switch self {
        case .privacy: "hand.raised.square"
        case .terms: "doc.text"
        case .contact: "envelope"
        }
    }

    /// Cyrillic first, as every Voice Control name in the app.
    var spokenNames: [String] {
        switch self {
        case .privacy: A11y.spokenNames(title, "Поверителност", "Privacy policy")
        case .terms: A11y.spokenNames(title, "Условия", "Terms")
        case .contact: A11y.spokenNames(title, "Контакти", "Contact")
        }
    }
}
