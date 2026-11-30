import SwiftUI
import WebKit

/// The platform's own sign-in page. Cookies are exported for yt-dlp when the sheet closes.
struct LoginSheet: View {
    let platform: Platform
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            WebView(url: CookieJar.loginURL(for: platform))
                .ignoresSafeArea(edges: .bottom)
                .navigationTitle("Sign In to \(platform.name)")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { dismiss() }
                    }
                }
        }
        .onDisappear {
            Task { try? await CookieJar.shared.export() }
        }
    }
}

private struct WebView: UIViewRepresentable {
    let url: URL

    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .default()
        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.allowsBackForwardNavigationGestures = true
        webView.load(URLRequest(url: url))
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {}
}
