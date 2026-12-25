import SwiftUI
import WebKit

/// A page of the farm that only the website has — «Аренда», the contracts,
/// the silos — in a sheet, signed in as this person (#910).
///
/// With a draft, the page's own form opens filled with what the assistant was
/// told, for the person to check and save there.
struct FarmWebPage: View {
    let title: String
    @State private var model: FarmWebModel
    @Environment(\.dismiss) private var dismiss

    init(title: String, page: String, draft: JSONValue? = nil) {
        self.title = title
        _model = State(wrappedValue: FarmWebModel(page: page, draft: draft))
    }

    var body: some View {
        NavigationStack {
            content
                .safeAreaInset(edge: .top, spacing: 0) {
                    if let notice = model.notice {
                        Text(notice)
                            .font(.footnote)
                            .foregroundStyle(Palette.secondaryText)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 8)
                            .solidBar(hairline: .bottom)
                    }
                }
                .pageBackground()
                .inlineTitle(title)
                .toolbar {
                    // In the bar, not at the lower left as on other sheets:
                    // the page's own «Запази» is down there.
                    ToolbarItem(placement: .cancellationAction) {
                        Button(FarmWebText.close) { dismiss() }
                            .accessibilityInputLabels(A11y.spokenNames(FarmWebText.close, "Close"))
                    }
                    if model.canGoBack, model.phase == .shown {
                        ToolbarItem(placement: .primaryAction) {
                            Button(FarmWebText.back, systemImage: "chevron.backward", action: model.goBack)
                                .accessibilityInputLabels(A11y.spokenNames(FarmWebText.back, "Back"))
                        }
                    }
                }
        }
        // A form half filled is not thrown away by a swipe meant for the page.
        .interactiveDismissDisabled()
        .task { await model.open() }
        .onChange(of: model.notice) { _, notice in
            if let notice { AccessibilityNotification.Announcement(notice).post() }
        }
    }

    @ViewBuilder
    private var content: some View {
        switch model.phase {
        case .failed(let message):
            ErrorState(message: message) { await model.open() }
        case .loading, .shown:
            WebPageView(webView: model.webView)
                .ignoresSafeArea(edges: .bottom)
                .opacity(model.phase == .shown ? 1 : 0)
                .overlay {
                    if model.phase == .loading { ProgressView(FarmWebText.opening) }
                }
        }
    }
}

/// UIKit because SwiftUI has no web view before iOS 26, and this app supports 17.
private struct WebPageView: UIViewRepresentable {
    let webView: WKWebView

    func makeUIView(context: Context) -> WKWebView { webView }
    func updateUIView(_ webView: WKWebView, context: Context) {}
}
