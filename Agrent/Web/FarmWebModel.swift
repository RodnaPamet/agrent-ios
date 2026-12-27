import Observation
import UIKit
import WebKit

/// One web page of the farm, signed in as this person, for as long as its
/// sheet is up (#910).
///
/// The store is a NON-PERSISTENT one of its own: the session's cookie and
/// whatever the page keeps live in memory and go with this object. Nothing is
/// left for the next page, the next person or the next launch.
@MainActor
@Observable
final class FarmWebModel: NSObject {
    enum Phase: Equatable {
        case loading
        case shown
        case failed(String)
    }

    private(set) var phase = Phase.loading
    /// A line under the bar, when the page asked for something it cannot have here.
    private(set) var notice: String?
    private(set) var canGoBack = false

    /// The page's address on the site, its farm included.
    let page: String
    /// The farm it was opened for, and the only one it may be on.
    private let farm: String?
    @ObservationIgnored let webView: WKWebView
    @ObservationIgnored private var watching: [NSKeyValueObservation] = []
    @ObservationIgnored private let openOutside: @MainActor (URL) -> Void

    init(page: String, draft: JSONValue?,
         openOutside: @escaping @MainActor (URL) -> Void = { UIApplication.shared.open($0) }) {
        self.page = page
        farm = FarmWebAddress.farm(in: page)
        self.openOutside = openOutside
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        configuration.userContentController.addUserScript(WKUserScript(
            source: FormStartScript.source(page: page, draft: draft),
            injectionTime: .atDocumentStart, forMainFrameOnly: true))
        webView = WKWebView(frame: .zero, configuration: configuration)
        super.init()
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.isOpaque = false
        webView.backgroundColor = .clear
        // The site changes its own page without a navigation, so the delegate
        // below never hears of it: the address is watched as well.
        watching = [
            webView.observe(\.url) { [weak self] _, _ in
                MainActor.assumeIsolated { self?.addressChanged() }
            },
            webView.observe(\.canGoBack) { [weak self] _, _ in
                MainActor.assumeIsolated { self?.canGoBack = self?.webView.canGoBack ?? false }
            },
        ]
    }

    /// Signs the page in and opens it. Called again by «Опитай пак».
    func open() async {
        phase = .loading
        notice = nil
        #if DEBUG
        // The seam answers `APIClient`, and a web view is not one: without
        // this a screenshot run would send its stub token to the real server.
        if UITestSeam.isActive {
            webView.loadHTMLString("<meta name=viewport content='width=device-width'><p>\(page)</p>", baseURL: nil)
            return
        }
        #endif
        do {
            guard let path = FarmWebAddress.signedIn(page) else { throw URLError(.badURL) }
            let request = try await APIClient.shared.webSessionRequest(for: path)
            webView.load(request)
        } catch {
            phase = .failed(UserMessage.text(for: error))
        }
    }

    func goBack() {
        notice = nil
        webView.goBack()
    }

    private func addressChanged() {
        guard let url = webView.url else { return }
        let step = FarmWebAddress.step(to: url, farm: farm)
        switch step {
        case .stay, .outside: break
        case .signedOut: signedOut()
        case .refused, .otherFarm:
            // Reached from inside the page, so it is already on its way.
            webView.stopLoading()
            let why = step == .otherFarm ? FarmWebText.otherFarm : FarmWebText.notHere
            notice = why
            if webView.canGoBack { webView.goBack() } else { phase = .failed(why) }
        }
    }

    private func signedOut() {
        webView.stopLoading()
        phase = .failed(FarmWebText.signedOut)
    }

    /// Whether the page may go there. What it may not is dealt with here.
    private func admits(_ url: URL, inMainFrame: Bool) -> Bool {
        let step = FarmWebAddress.step(to: url, farm: farm)
        switch step {
        case .stay:
            return true
        case .signedOut:
            if inMainFrame { signedOut() }
            return !inMainFrame
        case .refused, .otherFarm:
            if inMainFrame { notice = step == .otherFarm ? FarmWebText.otherFarm : FarmWebText.notHere }
            return false
        case .outside:
            // A frame of somebody else's inside our page is simply left out.
            if inMainFrame { openOutside(url) }
            return false
        }
    }
}

extension FarmWebModel: WKNavigationDelegate {
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
        guard let url = action.request.url else { return .cancel }
        if action.shouldPerformDownload {
            notice = FarmWebText.noDownloads
            return .cancel
        }
        // No target frame is a new window, which is asked about below.
        guard let frame = action.targetFrame else { return .allow }
        return admits(url, inMainFrame: frame.isMainFrame) ? .allow : .cancel
    }

    func webView(_ webView: WKWebView, decidePolicyFor response: WKNavigationResponse) async -> WKNavigationResponsePolicy {
        guard response.isForMainFrame else { return .allow }
        let http = response.response as? HTTPURLResponse
        if http?.url?.path() == FarmWebAddress.adopt {
            // It answers with a redirect; staying on it is a refusal.
            phase = .failed(FarmWebText.signedOut)
            return .cancel
        }
        let attached = http?.value(forHTTPHeaderField: "Content-Disposition")?.lowercased().hasPrefix("attachment") ?? false
        if attached || !response.canShowMIMEType {
            notice = FarmWebText.noDownloads
            return .cancel
        }
        return .allow
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation?) {
        if phase == .loading { phase = .shown }
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation?, withError error: any Error) {
        failed(error)
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation?, withError error: any Error) {
        failed(error)
    }

    /// The system ended the page's process: out of memory, usually in the
    /// background. An empty page says nothing, so this does.
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        phase = .failed(FarmWebText.stopped)
    }

    private func failed(_ error: any Error) {
        // Ours, not a failure: a step we did not allow, or a page replaced by
        // the next one before it arrived.
        let reason = error as NSError
        if reason.domain == NSURLErrorDomain && reason.code == NSURLErrorCancelled { return }
        if reason.domain == "WebKitErrorDomain" && reason.code == 102 { return }
        guard phase == .loading else { return }
        phase = .failed(UserMessage.text(for: error))
    }
}

extension FarmWebModel: WKUIDelegate {
    /// A link that asks for a new window: ours opens here, the rest outside.
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if let url = action.request.url, admits(url, inMainFrame: true) { webView.load(action.request) }
        return nil
    }
}

enum FarmWebText {
    static let close = "Затвори"
    static let back = "Назад"
    static let opening = "Отваря се…"
    static let notHere = "Тази страница не се отваря в приложението."
    static let otherFarm = "Тук се работи само в отвореното стопанство. Сменете го от приложението."
    static let signedOut = "Влизането изтече. Затворете страницата и я отворете отново."
    static let noDownloads = "Файловете не се изтеглят оттук. Изтеглете ги от app.agrent.bg в браузъра."
    static let stopped = "Страницата спря. Отворете я отново."
}
