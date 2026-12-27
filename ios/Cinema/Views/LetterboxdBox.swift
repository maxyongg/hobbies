import SwiftUI
import WebKit

/// Letterboxd's own ratings box for a film: the ratings chart and the average, live from
/// Letterboxd (2.0.3). It's the embed Letterboxd offers other sites and apps, shown as it comes
/// (https://embed.letterboxd.com/about/embed-our-ratings/): the title is hidden because the page
/// has it, the background is clear on a plain card, and the height leaves its logo whole.
/// Display only: the app never reads the rating out of it (Letterboxd's terms forbid that).
struct LetterboxdBox: View {
    let rating: Rating
    /// Set when the box didn't load (offline, or Letterboxd refused it), so the page can do without.
    @Binding var failed: Bool
    @Environment(\.colorScheme) private var scheme
    @State private var loaded = false

    /// The height in Letterboxd's own example for a box without a title.
    private let height: CGFloat = 100

    var body: some View {
        if !failed, let url = rating.letterboxdBox(light: scheme == .light) {
            EmbedView(url: url, height: height) { ok in
                if ok { loaded = true } else { failed = true }
            }
            .frame(height: height)
            .opacity(loaded ? 1 : 0)
            .overlay { if !loaded { ProgressView() } }
            .padding(14)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .task {
                // A phone that's offline gets no answer at all: don't leave an empty card.
                try? await Task.sleep(for: .seconds(15))
                if !Task.isCancelled, !loaded { failed = true }
            }
        }
    }
}

/// A web view holding one embed, as the iframe its site asks for. Taps open outside it.
private struct EmbedView: UIViewRepresentable {
    let url: URL
    let height: CGFloat
    /// Whether the embed's site answered with the box.
    let answered: (Bool) -> Void

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent() // no cookies kept between films
        let view = WKWebView(frame: .zero, configuration: configuration)
        view.navigationDelegate = context.coordinator
        view.isOpaque = false
        view.backgroundColor = .clear
        view.scrollView.backgroundColor = .clear
        view.scrollView.isScrollEnabled = false
        view.scrollView.contentInsetAdjustmentBehavior = .never
        return view
    }

    func updateUIView(_ view: WKWebView, context: Context) {
        let coordinator = context.coordinator
        coordinator.answered = answered
        guard coordinator.url != url else { return } // a new film, or Light/Dark changed
        coordinator.url = url
        let source = url.absoluteString.replacingOccurrences(of: "&", with: "&amp;")
        view.loadHTMLString("""
            <!doctype html><meta name="viewport" content="width=device-width, initial-scale=1">
            <style>html, body { margin: 0; background: transparent } iframe { display: block; border: 0; width: 100% }</style>
            <iframe src="\(source)" height="\(Int(height))" frameborder="0" scrolling="no"></iframe>
            """, baseURL: Catalog.site)
    }

    @MainActor
    final class Coordinator: NSObject, WKNavigationDelegate {
        var url: URL?
        var answered: (Bool) -> Void = { _ in }

        /// Links in the box (the film, Letterboxd) open like the app's other links.
        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
            if action.navigationType == .linkActivated {
                if let link = action.request.url { Browser.open(link) }
                return .cancel
            }
            return action.targetFrame == nil ? .cancel : .allow // no pop-ups
        }

        /// Only whether the box came, never what's in it.
        func webView(_ webView: WKWebView, decidePolicyFor response: WKNavigationResponse) async -> WKNavigationResponsePolicy {
            if let http = response.response as? HTTPURLResponse, http.url?.host() == url?.host() {
                answered(http.statusCode == 200)
            }
            return .allow
        }

        func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { answered(false) }
    }
}
