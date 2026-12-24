import SwiftUI
import WebKit

struct LayerPane: View {
    @Environment(\.ink) private var ink
    let data: WKWebsiteDataStore
    let canExpand: Bool
    @Binding var expanded: Bool
    let close: () -> Void
    @State private var loading = true
    @State private var failed = false
    @State private var loginHost: String?

    var body: some View {
        ZStack(alignment: .topTrailing) {
            if failed {
                VStack(spacing: 12) {
                    Text("Layer 777 couldn’t load.")
                    Button("Retry") { loginHost = nil; loading = true; failed = false }.frame(minHeight: 44)
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                LayerWeb(data: data, loading: $loading, failed: $failed, loginHost: $loginHost)
                    .overlay {
                        if loading {
                            ProgressView("Layer 777").font(.footnote.monospaced())
                                .frame(maxWidth: .infinity, maxHeight: .infinity).background(ink.bg)
                        }
                    }
            }
            if let loginHost, !failed {
                Label(loginHost, systemImage: "globe")
                    .font(.caption.monospaced()).padding(6)
                    .background(ink.bar, in: Capsule()).padding(6)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .allowsHitTesting(false)
            }
            if expanded || !canExpand {
                Button {
                    if canExpand { expanded = false } else { close() }
                } label: {
                    Image(systemName: canExpand ? "rectangle.split.2x1" : "xmark")
                        .foregroundStyle(ink.text).padding(7).background(ink.bar, in: Circle())
                        .frame(width: 44, height: 44)
                }.padding(.trailing, 44)
                .accessibilityLabel(canExpand ? "Show chat beside Layer 777" : "Close Layer 777")
            }
        }
        .background(ink.bg)
    }
}

private struct LayerWeb: UIViewRepresentable {
    let data: WKWebsiteDataStore
    @Binding var loading: Bool
    @Binding var failed: Bool
    @Binding var loginHost: String?

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = data
        config.allowsInlineMediaPlayback = true
        let view = WKWebView(frame: .zero, configuration: config)
        view.navigationDelegate = context.coordinator
        // The native pane already accounts for the keyboard and fold.
        view.scrollView.contentInsetAdjustmentBehavior = .never
        view.scrollView.bounces = false
        view.isOpaque = false
        view.underPageBackgroundColor = .clear
        view.load(URLRequest(url: Arcade.layer.url!))
        return view
    }

    // Keep the same page when chat updates or the two panes resize.
    func updateUIView(_ view: WKWebView, context: Context) {}

    @MainActor final class Coordinator: NSObject, WKNavigationDelegate {
        let pane: LayerWeb
        init(_ pane: LayerWeb) { self.pane = pane }

        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
            if action.targetFrame?.isMainFrame == false { return .allow }
            guard let url = action.request.url, url.scheme == "https" else { return .cancel }
            if action.targetFrame != nil && Arcade.allowsLayerNavigation(url) { return .allow }
            if action.navigationType == .linkActivated { await UIApplication.shared.open(url) }
            else if action.targetFrame != nil { pane.failed = true }
            return .cancel
        }

        func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
            pane.loading = false
            let host = webView.url?.host
            pane.loginHost = host == Arcade.layer.url?.host ? nil : host
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            if (error as? URLError)?.code != .cancelled { pane.failed = true }
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            if (error as? URLError)?.code != .cancelled { pane.failed = true }
        }

        func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { pane.failed = true }
    }
}
