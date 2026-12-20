import SwiftUI
import WebKit

/// ЕПОРД inside Agrent (#780, owner 2026-12-20: «Fill it inside Agrent»). A
/// `WKWebView` rather than Safari's view, because «Попълни» has to type into
/// the page, which Safari's view does not allow.
///
/// The farmer signs in to ЕПОРД themselves; Agrent never sees or keeps the
/// password — the session is ЕПОРД's cookie in the web view's store, on this
/// phone, cleared at sign-out from Agrent (`EpordWebView.forget`). «Попълни»
/// fills the open «Добавяне на мероприятие» and never presses «Запиши».
struct EpordWebView: View {
    /// The notice and the ФБ to fill; nil to open ЕПОРД plainly.
    let notice: EpordAPI.Notice?
    let block: EpordAPI.Block?

    @Environment(\.dismiss) private var dismiss
    @State private var web = EpordWeb()
    @State private var result: String?
    @State private var filling = false

    var body: some View {
        NavigationStack {
            EpordWebRepresentable(web: web)
                .ignoresSafeArea(edges: .bottom)
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    if let notice, let block { strip(notice, block) }
                }
                .inlineTitle(block.map { EpordWords.block($0.blockId) } ?? EpordWords.title)
                .floatingClose(lift: notice == nil ? 0 : 96) { dismiss() }
        }
        .closesForRoutes()
    }

    private func strip(_ notice: EpordAPI.Notice, _ block: EpordAPI.Block) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(result ?? EpordWords.fillHint)
                .font(.footnote)
                .foregroundStyle(Palette.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
            Button {
                Task {
                    filling = true
                    defer { filling = false }
                    result = await web.fill(EpordFill.script(notice: notice, block: block)).map(EpordWords.fillResult)
                        ?? EpordWords.fillResult(EpordFill.Result(filled: [], missing: [], formFound: false))
                }
            } label: {
                Text(EpordWords.fill).frame(maxWidth: .infinity)
            }
            .prominentButton()
            .disabled(filling)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .solidBar(hairline: .top)
    }

    /// Sign-out from Agrent: ЕПОРД's session on this phone goes too — the
    /// next person to sign in must not find the last one's ЕПОРД open.
    @MainActor
    static func forget() async {
        let store = WKWebsiteDataStore.default()
        let types = WKWebsiteDataStore.allWebsiteDataTypes()
        let records = await store.dataRecords(ofTypes: types)
        let epord = records.filter { $0.displayName.contains("bfsa.bg") }
        await store.removeData(ofTypes: types, for: epord)
    }
}

/// The web view, kept across SwiftUI updates.
@MainActor
final class EpordWeb {
    let view: WKWebView

    init() {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        view = WKWebView(frame: .zero, configuration: config)
        view.allowsBackForwardNavigationGestures = true
        // Stamped like every request the app builds (`ClientHeaderTests`).
        var request = URLRequest(url: Epord.url)
        ClientHeader.stamp(&request)
        view.load(request)
    }

    /// Runs `script` in ЕПОРД's page; its `Result`, or nil when it could not run.
    func fill(_ script: String) async -> EpordFill.Result? {
        guard let value = try? await view.callAsyncJavaScript("return await \(script);", contentWorld: .page),
              let json = value as? String,
              let result = try? JSONDecoder().decode(EpordFill.Result.self, from: Data(json.utf8)) else { return nil }
        return result
    }
}

private struct EpordWebRepresentable: UIViewRepresentable {
    let web: EpordWeb
    func makeUIView(context: Context) -> WKWebView { web.view }
    func updateUIView(_ view: WKWebView, context: Context) {}
}
