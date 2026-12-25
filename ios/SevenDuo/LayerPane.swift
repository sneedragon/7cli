import SwiftUI
import WebKit

private let layerOrigin = "https://remilia.sevensevenseven.net"

@MainActor @Observable final class LayerInput {
    @ObservationIgnored weak var view: WKWebView?
    private(set) var held = Set<LayerKey>()
    var mixAudio = UserDefaults.standard.bool(forKey: "layer.mixAudio") {
        didSet {
            UserDefaults.standard.set(mixAudio, forKey: "layer.mixAudio")
            applyAudioMix()
        }
    }

    func applyAudioMix() {
        guard let view, let url = view.url, LayerKey.allowsInput(url) else { return }
        // Let WebKit mix alerts without forcing playback or overriding the game's volume.
        view.callAsyncJavaScript("""
            if (location.origin !== originURL) return;
            const audio = navigator.audioSession;
            if (!audio) return;
            if (mix && audio.type === 'auto') {
                audio.type = 'ambient';
                window.layerMixEnabled = true;
            } else if (!mix && window.layerMixEnabled && audio.type === 'ambient') {
                audio.type = 'auto';
                window.layerMixEnabled = false;
            }
            """, arguments: ["mix": mixAudio, "originURL": layerOrigin],
            in: nil, in: .defaultClient, completionHandler: nil)
    }

    func press(_ key: LayerKey, _ down: Bool) {
        guard held.contains(key) != down else { return }
        if down { held.insert(key) } else { held.remove(key) }
        guard let view, let url = view.url, LayerKey.allowsInput(url) else { return }
        // Check the document again in case navigation raced the native origin check.
        view.callAsyncJavaScript("""
            if (location.origin !== originURL || !document.querySelector('#game canvas')) return;
            const field = document.activeElement;
            if (down && (document.hidden || field?.isContentEditable ||
                         field?.matches('input, textarea, select'))) return;
            const number = {ArrowLeft:37, ArrowUp:38, ArrowRight:39, ArrowDown:40, e:69, b:66, m:77}[key];
            if (!number) return;
            const code = key.length === 1 ? 'Key' + key.toUpperCase() : key;
            const event = new KeyboardEvent(down ? 'keydown' : 'keyup',
                {key, code, bubbles:true, cancelable:true, keyCode:number, which:number});
            // Phaser also reads the legacy numeric codes, which WebKit can initialize to zero.
            if (!event.keyCode) Object.defineProperty(event, 'keyCode', {value:number});
            if (!event.which) Object.defineProperty(event, 'which', {value:number});
            document.dispatchEvent(event);
            """, arguments: ["key": key.rawValue, "down": down, "originURL": layerOrigin],
            in: nil, in: .page, completionHandler: nil)
    }

    func tap(_ key: LayerKey) {
        press(key, true)
        press(key, false)
    }

    func release() {
        for key in held { press(key, false) }
    }
}

struct LayerPane: View {
    @Environment(\.ink) private var ink
    let storeID: UUID
    let input: LayerInput
    @State private var loading = true
    @State private var failed = false
    @State private var loginHost: String?

    static func forget(_ id: UUID) {
        Task {
            // Clear credentials even when a closing web view still owns the store.
            do {
                let store = WKWebsiteDataStore(forIdentifier: id)
                await store.removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), modifiedSince: .distantPast)
            }
            await Task.yield()
            try? await WKWebsiteDataStore.remove(forIdentifier: id)
        }
    }

    var body: some View {
        ZStack(alignment: .topTrailing) {
            if failed {
                VStack(spacing: 12) {
                    Text("Layer 777 couldn’t load.")
                    Button("Retry") { loginHost = nil; loading = true; failed = false }.frame(minHeight: 44)
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                LayerWeb(storeID: storeID, input: input, loading: $loading, failed: $failed, loginHost: $loginHost)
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
        }
        .background(ink.bg)
    }
}

private struct LayerWeb: UIViewRepresentable {
    let storeID: UUID
    let input: LayerInput
    @Binding var loading: Bool
    @Binding var failed: Bool
    @Binding var loginHost: String?

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = WKWebsiteDataStore(forIdentifier: storeID)
        config.allowsInlineMediaPlayback = true
        // Layer's radio and screens load their players after the initiating tap.
        config.mediaTypesRequiringUserActionForPlayback = []
        // Layer protects the canvas, but holds can also land on the surrounding controls.
        config.userContentController.addUserScript(WKUserScript(source: """
            if (location.origin === '\(layerOrigin)') {
                const style = document.createElement('style');
                style.textContent = `
                    #game, .hud, .hud-world {
                        -webkit-user-select: none; user-select: none; -webkit-touch-callout: none;
                    }
                    :is(#game, .hud, .hud-world) :is(input, textarea, [contenteditable], .chat) {
                        -webkit-user-select: text; user-select: text; -webkit-touch-callout: default;
                    }`;
                document.head.append(style);
            }
            """, injectionTime: .atDocumentEnd, forMainFrameOnly: true, in: .defaultClient))
        let view = WKWebView(frame: .zero, configuration: config)
        input.view = view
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

    static func dismantleUIView(_ view: WKWebView, coordinator: Coordinator) {
        let input = coordinator.pane.input
        if input.view === view { input.release(); input.view = nil }
    }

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
            pane.input.release()
            pane.loading = false
            let host = webView.url?.host
            pane.loginHost = host == Arcade.layer.url?.host ? nil : host
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            if pane.input.mixAudio { pane.input.applyAudioMix() }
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
