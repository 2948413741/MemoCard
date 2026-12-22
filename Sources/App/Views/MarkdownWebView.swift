import SwiftUI
import WebKit

/// 100% offline Markdown + LaTeX (KaTeX) + syntax-highlighted code renderer backed by bundled WKWebView assets.
struct MarkdownWebView: View {
    let markdown: String
    var fontSize: Double = 16
    var minHeight: CGFloat = 44

    @Environment(\.colorScheme) private var colorScheme
    @State private var measuredHeight: CGFloat = 60

    var body: some View {
        MarkdownWebViewRepresentable(
            markdown: markdown,
            isDark: colorScheme == .dark,
            fontSize: fontSize,
            measuredHeight: $measuredHeight
        )
        .frame(minHeight: max(minHeight, measuredHeight), maxHeight: max(minHeight, measuredHeight))
    }
}

private struct MarkdownWebViewRepresentable: UIViewRepresentable {
    let markdown: String
    let isDark: Bool
    let fontSize: Double
    @Binding var measuredHeight: CGFloat

    func makeCoordinator() -> Coordinator {
        Coordinator(measuredHeight: $measuredHeight)
    }

    func makeUIView(context: Context) -> WKWebView {
        let controller = WKUserContentController()
        controller.add(context.coordinator, name: "heightChanged")

        let config = WKWebViewConfiguration()
        config.userContentController = controller
        config.suppressesIncrementalRendering = false

        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = context.coordinator
        webView.isOpaque = false
        webView.backgroundColor = .clear
        webView.scrollView.backgroundColor = .clear
        webView.scrollView.isScrollEnabled = false
        webView.scrollView.bounces = false

        context.coordinator.webView = webView
        context.coordinator.pendingPayload = (markdown, isDark, fontSize)

        if let htmlURL = Bundle.main.url(forResource: "renderer", withExtension: "html", subdirectory: "WebRenderer")
            ?? Bundle.main.url(forResource: "renderer", withExtension: "html") {
            let readAccessURL = htmlURL.deletingLastPathComponent()
            webView.loadFileURL(htmlURL, allowingReadAccessTo: readAccessURL)
        } else {
            // Ultra-safe plain HTML fallback if renderer resources were ever omitted.
            let escaped = markdown
                .replacingOccurrences(of: "&", with: "&amp;")
                .replacingOccurrences(of: "<", with: "&lt;")
                .replacingOccurrences(of: ">", with: "&gt;")
            let fallback = "<html><body style='font-family:-apple-system;white-space:pre-wrap;'>\(escaped)</body></html>"
            webView.loadHTMLString(fallback, baseURL: nil)
        }

        return webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {
        let payload = (markdown, isDark, fontSize)
        if context.coordinator.lastRenderedPayload?.0 == payload.0,
           context.coordinator.lastRenderedPayload?.1 == payload.1,
           context.coordinator.lastRenderedPayload?.2 == payload.2 {
            return
        }
        context.coordinator.pendingPayload = payload
        if context.coordinator.isLoaded {
            context.coordinator.renderCurrentPayload()
        }
    }

    static func dismantleUIView(_ uiView: WKWebView, coordinator: Coordinator) {
        uiView.configuration.userContentController.removeScriptMessageHandler(forName: "heightChanged")
    }

    final class Coordinator: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
        @Binding var measuredHeight: CGFloat
        weak var webView: WKWebView?
        var isLoaded = false
        var pendingPayload: (String, Bool, Double)?
        var lastRenderedPayload: (String, Bool, Double)?

        init(measuredHeight: Binding<CGFloat>) {
            _measuredHeight = measuredHeight
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            isLoaded = true
            renderCurrentPayload()
        }

        func webView(
            _ webView: WKWebView,
            decidePolicyFor navigationAction: WKNavigationAction,
            decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
        ) {
            if navigationAction.navigationType == .linkActivated,
               let url = navigationAction.request.url,
               ["http", "https"].contains(url.scheme?.lowercased() ?? "") {
                UIApplication.shared.open(url)
                decisionHandler(.cancel)
                return
            }
            decisionHandler(.allow)
        }

        func renderCurrentPayload() {
            guard let webView, let payload = pendingPayload else { return }
            lastRenderedPayload = payload
            let (markdown, isDark, fontSize) = payload
            guard let jsonData = try? JSONSerialization.data(withJSONObject: [markdown]),
                  let jsonArray = String(data: jsonData, encoding: .utf8) else {
                return
            }
            let js = "window.renderMarkdown && window.renderMarkdown((\(jsonArray))[0], \(isDark ? "true" : "false"), \(fontSize));"
            webView.evaluateJavaScript(js, completionHandler: nil)
        }

        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            guard message.name == "heightChanged" else { return }
            let rawHeight: Double?
            if let num = message.body as? Double {
                rawHeight = num
            } else if let num = message.body as? Int {
                rawHeight = Double(num)
            } else {
                rawHeight = nil
            }
            guard let rawHeight, rawHeight.isFinite, rawHeight > 0 else { return }
            let clamped = CGFloat(min(max(rawHeight, 32), 12000))
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                if abs(self.measuredHeight - clamped) > 1 {
                    self.measuredHeight = clamped
                }
            }
        }
    }
}
