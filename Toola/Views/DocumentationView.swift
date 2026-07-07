import SwiftUI
import WebKit

struct DocumentationView: View {
    @EnvironmentObject private var model: AppModel
    @StateObject private var webViewStore = DocumentationWebViewStore()

    var body: some View {
        DocumentationWebView(webView: webViewStore.webView)
            .navigationTitle("Toola JavaScript Guide")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                Button {
                    webViewStore.exportMarkdown { markdown in
                        model.exportDocumentationMarkdown(markdown: markdown)
                    }
                } label: {
                    Label("Export Markdown", systemImage: "square.and.arrow.up")
                }
                .accessibilityIdentifier("toola-export-documentation-markdown-button")
            }
    }
}

@MainActor
private final class DocumentationWebViewStore: ObservableObject {
    let webView: WKWebView

    init() {
        let configuration = WKWebViewConfiguration()
        configuration.defaultWebpagePreferences.allowsContentJavaScript = true
        webView = WKWebView(frame: .zero, configuration: configuration)
        webView.accessibilityIdentifier = "toola-documentation-webview"
        webView.scrollView.backgroundColor = .systemBackground
        loadGuide()
    }

    func exportMarkdown(completion: @escaping (String?) -> Void) {
        webView.evaluateJavaScript("window.__toolaGuideMarkdown && window.__toolaGuideMarkdown()") { result, _ in
            let markdown = (result as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
            completion(markdown?.isEmpty == false ? result as? String : nil)
        }
    }

    private func loadGuide() {
        if let url = Bundle.main.url(forResource: "ToolaJavaScriptGuide", withExtension: "html") {
            webView.loadFileURL(url, allowingReadAccessTo: url.deletingLastPathComponent())
            return
        }

        webView.loadHTMLString(
            "<html><body><h1>Toola JavaScript Guide</h1><p>Documentation is missing from the app bundle.</p></body></html>",
            baseURL: nil
        )
    }
}

private struct DocumentationWebView: UIViewRepresentable {
    let webView: WKWebView

    func makeUIView(context: Context) -> WKWebView {
        webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {}
}
