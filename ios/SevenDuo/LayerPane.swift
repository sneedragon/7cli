import AVFAudio
import SwiftUI
import WebKit

let layerOrigin = "https://remilia.sevensevenseven.net"

@MainActor @Observable final class LayerInput {
    @ObservationIgnored weak var view: WKWebView?
    @ObservationIgnored var layerCSS = ""
    @ObservationIgnored var chatEditing = false
    var gamePage = false
    private(set) var held = Set<LayerKey>()
    var mixAudio = UserDefaults.standard.bool(forKey: "layer.mixAudio") {
        didSet {
            UserDefaults.standard.set(mixAudio, forKey: "layer.mixAudio")
            updateAudio()
        }
    }
    var backgroundAudio = UserDefaults.standard.bool(forKey: "layer.backgroundAudio") {
        didSet {
            UserDefaults.standard.set(backgroundAudio, forKey: "layer.backgroundAudio")
            updateAudio()
        }
    }

    private func updateAudio() {
        guard let view else { return }
        installScripts(in: view.configuration.userContentController)
        guard let url = view.url, LayerKey.allowsInput(url) else { return }
        view.evaluateJavaScript(audioScript, in: nil, in: .defaultClient, completionHandler: nil)
    }

    private var previousCategory: (AVAudioSession.Category, AVAudioSession.CategoryOptions)?

    func configurePlayback(active: Bool) throws {
        let audio = AVAudioSession.sharedInstance()
        if active && backgroundAudio {
            if previousCategory == nil { previousCategory = (audio.category, audio.categoryOptions) }
            try audio.setCategory(.playback, options: mixAudio ? [.mixWithOthers] : [])
        } else if let (category, options) = previousCategory {
            try audio.setCategory(category, options: options)
            previousCategory = nil
        }
    }

    private var audioScript: String {
        """
        if (location.origin === '\(layerOrigin)') {
            const audio = navigator.audioSession;
            if (audio && (audio.type === 'auto' || audio.type === window.sevenAudioType)) {
                audio.type = '\(backgroundAudio ? "playback" : mixAudio ? "ambient" : "auto")';
                window.sevenAudioType = audio.type;
            }
        }
        """
    }

    func retryRadio() {
        guard let view, let url = view.url, LayerKey.allowsInput(url) else { return }
        view.evaluateJavaScript("globalThis.sevenRetryRadio?.()", in: nil, in: .defaultClient, completionHandler: nil)
    }

    func installScripts(in controller: WKUserContentController) {
        // Apply the mix before Layer creates its first player, including after sign-in.
        controller.removeAllUserScripts()
        if mixAudio || backgroundAudio {
            controller.addUserScript(WKUserScript(source: audioScript, injectionTime: .atDocumentStart,
                                                  forMainFrameOnly: true, in: .defaultClient))
        }
        // Layer protects the canvas, but holds can also land on the surrounding controls.
        controller.addUserScript(WKUserScript(source: """
            if (location.origin === '\(layerOrigin)') {
                // Layer's own foreground handler catches up to the current track and respects its volume mix.
                globalThis.sevenRetryRadio = () => {
                    if (document.hidden || !document.querySelector('#game > .yt:not([hidden])') ||
                        Number(localStorage.getItem('l777_music') ?? 100) === 0) return;
                    document.dispatchEvent(new Event('visibilitychange'));
                };
                let pending;
                document.addEventListener('load', event => {
                    const frame = event.target;
                    if (!frame.matches?.('#game > .yt iframe') || !frame.src || frame.src === 'about:blank') return;
                    clearTimeout(pending);
                    pending = setTimeout(() => {
                        if (frame.isConnected) globalThis.sevenRetryRadio();
                    }, 1500);
                }, true);
                const audio = navigator.audioSession;
                let interrupted = false;
                audio?.addEventListener('statechange', () => {
                    if (audio.state === 'interrupted') interrupted = true;
                    if (interrupted && audio.state === 'active') {
                        interrupted = false;
                        globalThis.sevenRetryRadio();
                    }
                });
                const style = document.createElement('style');
                style.textContent = `
                    #game, .hud, .hud-world {
                        -webkit-user-select: none; user-select: none; -webkit-touch-callout: none;
                    }
                    :is(#game, .hud, .hud-world) :is(input, textarea, [contenteditable], .chat) {
                        -webkit-user-select: text; user-select: text; -webkit-touch-callout: default;
                    }
                `;
                document.head.append(style);
            }
            """, injectionTime: .atDocumentEnd, forMainFrameOnly: true, in: .defaultClient))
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

    func restoreControllerFocus() {
        // WebKit routes physical gamepads to the page that owns first responder.
        guard !chatEditing, let view, view.window?.isKeyWindow == true,
              let url = view.url, LayerKey.allowsInput(url) else { return }
        view.becomeFirstResponder()
    }
}

struct LayerReadout: View {
    @Environment(\.ink) private var ink
    let level: Float
    let charging: Bool
    let heat: ProcessInfo.ThermalState

    var thermal: (label: String, tint: Color) {
        let light = ink.scheme == .light
        return switch heat {
        case .nominal: ("OK", Color(hex: light ? "07663e" : "75edac"))
        case .fair: ("WARM", Color(hex: light ? "874300" : "ffda81"))
        case .serious: ("HOT", Color(hex: light ? "a03400" : "ff996a"))
        case .critical: ("CRITICAL", Color(hex: light ? "aa1030" : "ff758e"))
        @unknown default: ("—", ink.dim)
        }
    }

    var percent: Int? { (0...1).contains(level) ? Int((level * 100).rounded()) : nil }

    var body: some View {
        HStack(spacing: 3) {
            if charging { Image(systemName: "bolt.fill").foregroundStyle(ink.accent) }
            Text(percent.map { "\($0)%" } ?? "—")
                .foregroundStyle((0...0.2).contains(level) ? ink.alert : ink.text)
            Image(systemName: "thermometer.medium").foregroundStyle(thermal.tint)
            Text(heat == .critical ? "CRIT" : thermal.label).foregroundStyle(thermal.tint)
        }
        .font(.system(size: 10, weight: .semibold, design: .monospaced))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Battery \(percent.map { "\($0)%" } ?? "unavailable")\(charging ? ", charging" : ""), heat \(thermal.label)")
    }
}

struct LayerPane: View {
    @Environment(\.ink) private var ink
    let storeID: UUID
    let input: LayerInput?
    var chat: ChatUpload?
    private var game: Arcade { input == nil ? .bba : .layer }
    private var title: String { chat != nil ? "RemiliaNET" : game.title }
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
                    Text("\(title) couldn’t load.")
                    Button("Retry") { loginHost = nil; loading = true; failed = false }.frame(minHeight: 44)
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                LayerWeb(storeID: storeID, input: input, chat: chat, url: chat != nil ? ChatUpload.url : game.url!,
                         loading: $loading, failed: $failed, loginHost: $loginHost)
                    .overlay {
                        if loading {
                            ProgressView(title).font(.footnote.monospaced())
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
    let input: LayerInput?
    let chat: ChatUpload?
    let url: URL
    @Binding var loading: Bool
    @Binding var failed: Bool
    @Binding var loginHost: String?

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = WKWebsiteDataStore(forIdentifier: storeID)
        config.allowsInlineMediaPlayback = true
        if let input {
            // Layer's radio and screens load their players after the initiating tap.
            config.mediaTypesRequiringUserActionForPlayback = []
            input.installScripts(in: config.userContentController)
        } else if chat?.inline == true {
            config.userContentController.addUserScript(WKUserScript(source: ChatUpload.focusChat,
                injectionTime: .atDocumentEnd, forMainFrameOnly: true, in: .defaultClient))
        }
        let view = WKWebView(frame: .zero, configuration: config)
        chat?.view = view
        input?.view = view
        view.navigationDelegate = context.coordinator
        // The native pane already accounts for the keyboard and fold.
        view.scrollView.contentInsetAdjustmentBehavior = .never
        view.scrollView.bounces = false
        view.isOpaque = false
        view.underPageBackgroundColor = .clear
        view.load(URLRequest(url: url))
        return view
    }

    // Keep the same page when chat updates or the two panes resize.
    func updateUIView(_ view: WKWebView, context: Context) {}

    static func dismantleUIView(_ view: WKWebView, coordinator: Coordinator) {
        if let input = coordinator.pane.input, input.view === view { input.release(); input.view = nil }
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
            pane.input?.release()
            pane.input?.gamePage = webView.url.map(LayerKey.allowsInput) == true
            pane.loading = false
            let host = webView.url?.host
            pane.loginHost = host == pane.url.host ? nil : host
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            if let input = pane.input, input.view === webView {
                input.applyStyle()
                input.restoreControllerFocus()
            }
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
