import AVFAudio
import SwiftUI
import WebKit

let layerOrigin = "https://remilia.sevensevenseven.net"

// Navigate to the Chat tab. Only the player can toggle draft sharing.
let layerTypingScript = #"""
    if (location.origin !== origin || !['/', '/index.html'].includes(location.pathname) ||
        document.hidden || !document.querySelector('#game canvas')) return false;
    const tab = '.win.settings:not([hidden]) .sets .tabs button[data-tab="chat"]';
    const all = 'body > .qp:not([hidden]) > button.all';
    if (!document.querySelector(tab)) {
        if (!document.querySelector(all)) {
            document.querySelector('.hud-topbar > .purse:not([hidden]) > button.gear')?.click();
        }
        document.querySelector(all)?.click();
    }
    for (let i = 0; i < 10 && !document.querySelector(tab); i++) {
        await new Promise(resolve => setTimeout(resolve, 80));
    }
    const chat = document.querySelector(tab);
    if (!chat || document.hidden) return false;
    chat.click();
    const labels = chat.closest('.sets').querySelectorAll('.body label.row:not([hidden]) .lbl');
    const target = Array.from(labels).find(node => node.textContent.includes('Live typing on the fan hub'));
    target?.scrollIntoView({block:'center'});
    return !!target;
    """#

// Only numeric fields from Layer's visible HUD cross the WebKit boundary.
let layerCoverScript = #"""
    if (location.origin !== origin || !['/', '/index.html'].includes(location.pathname) || document.hidden) return null;
    function visible(node) {
        return node?.getClientRects().length && node.checkVisibility({opacityProperty:true, visibilityProperty:true});
    }
    // Layer can put transparent effects canvases ahead of the game canvas.
    // Check each visible control, not its layout wrapper or a particular canvas.
    if (!document.querySelector('#game canvas')) return null;
    const hud = document.querySelector('.hud-topbar .purse:not([hidden])');
    if (!hud) return {playing:'1'};
    const fields = {};
    const lv = hud.querySelector('.lv');
    const count = hud.querySelector('.count-on:not(.where)');
    if (visible(lv)) {
        const level = lv.textContent.trim().match(/^\D{0,15}(\d{1,6})\D{0,15}$/);
        const bar = lv.querySelector(':scope > i')?.style.getPropertyValue('--k').trim();
        if (level) fields.level = level[1];
        if (/^\d{1,3}(\.\d+)?%$/.test(bar)) fields.progress = bar.slice(0, -1);
    }
    if (visible(count)) {
        const online = count.textContent.trim().match(/^\D{0,15}(\d{1,6})\D{0,15}$/);
        if (online) fields.online = online[1];
    }
    const bugs = document.querySelector('.hud-topbar .hud-world .nearby .nb-key .nb-ct');
    if (visible(bugs) && /^\d{1,3}$/.test(bugs.textContent.trim())) fields.bugs = bugs.textContent.trim();
    const tide = document.querySelector('.bag.album .al-title > span.al-count');
    if (visible(tide)) {
        const match = tide.textContent.trim().match(/^(?:Low tide · (\d{1,3})m left|High tide · low in (\d{1,3})m)$/);
        if (match) fields.tide = match[1] || '-' + match[2];
    }
    const card = document.querySelector('body > .catch.show:not([hidden])');
    const weight = card?.querySelector(':scope > small');
    const rig = document.querySelector('body > .fightrig:not([hidden]) > span[data-part]');
    const depth = document.querySelector('body > .spindock .spinhud .sd-dep');
    const derby = document.querySelector('.win.fishboard .fb-derby');
    if (visible(weight)) {
        const match = weight.textContent.match(/(?:^| · )(\d{1,5}(?:\.\d{1,2})?) (kg|g)(?: · |$)/);
        if (match) {
            fields.grams = String(Math.round(Number(match[1]) * (match[2] === 'kg' ? 1000 : 1)));
            const badge = card.querySelector('.tags .morph');
            if (visible(badge)) {
                const index = ['pearl','obsidian','gilded','static'].findIndex(name => badge.classList.contains('morph-' + name));
                if (index >= 0) fields.morph = String(index);
            }
        }
    } else if (visible(rig)) {
        fields.fight = rig.parentElement.querySelector('[data-part="line"].on') ? '2' : '1';
    } else if (visible(depth)) {
        const band = ['top','mid','bottom'].indexOf(depth.dataset.dep);
        if (band >= 0) {
            fields.depth = String(band);
            const flags = depth.parentElement.classList;
            if (flags.contains('is-warn')) fields.cadence = '2';
            else if (flags.contains('is-sweet')) fields.cadence = '1';
        }
    } else if (visible(derby)) {
        const bar = derby.querySelector('.fb-derby-fill')?.style.width.match(/^(\d{1,3})%$/);
        if (bar) {
            fields.derby = bar[1];
            if (visible(derby.querySelector('button.fb-derby-claim:enabled'))) fields.reward = '1';
        }
    }
    const event = document.querySelector('.events > button[data-k="gold"]');
    const timer = event?.querySelector(':scope > em');
    if (visible(timer)) {
        const time = timer.textContent.trim().match(/(?:^|\s)(\d{1,2}:[0-5]\d)$/);
        if (time) {
            fields.gold = time[1];
            fields.soon = event.classList.contains('soon') ? '1' : '0';
        }
    }
    return Object.keys(fields).length ? fields : {playing:'1'};
    """#

enum LayerRadio {
    static let script = """
        if (location.origin === '\(layerOrigin)') {
            let pending, tapUntil = 0;
            // Layer removes a failed embed. Keep only its recent error number for manual retries.
            let errorCode = 0, errorUntil = 0;
            window.addEventListener('message', event => {
                if (event.origin !== 'https://www.youtube-nocookie.com' && event.origin !== 'https://www.youtube.com') return;
                const frame = document.querySelector('#game > .yt iframe:not(.tail)');
                if (!frame || event.source !== frame.contentWindow || typeof event.data !== 'string') return;
                let data;
                try { data = JSON.parse(event.data); } catch { return; }
                const code = data?.event === 'onError' ? data.info : data?.info?.videoData?.errorCode;
                if (Number.isInteger(code) && code > 0 && code < 1000) {
                    errorCode = code;
                    errorUntil = performance.now() + 60000;
                } else if (data?.info?.playerState === 1 || (data?.event === 'onStateChange' && data.info === 1)) {
                    errorUntil = 0;
                }
            }, true);
            const lastError = () => performance.now() < errorUntil ? ' Last YouTube error ' + errorCode + '.' : '';
            // Keep the original frame in place. Moving it to a new container reloads the stream.
            const showPlayer = player => {
                if (player.matches(':popover-open')) return true;
                if (!player.showPopover || player.hasAttribute('popover')) return false;
                const style = document.createElement('style');
                style.textContent = `
                    #game > .yt:popover-open {
                        position:fixed!important; inset:0!important; margin:auto!important;
                        width:min(94vw, 125vh, 600px)!important; height:auto!important;
                        aspect-ratio:16/9; max-height:76vh; min-height:min(200px, 76vh);
                        padding:0; border:0; background:black; pointer-events:auto;
                    }
                    #game > .yt:popover-open::backdrop { background:#0008 }
                    #game > .yt:popover-open > .x { display:none!important }
                    #game > .yt:popover-open > iframe:not(.tail) {
                        position:absolute; inset:0; width:100%; height:100%; pointer-events:auto;
                    }`;
                const restore = () => {
                    player.removeEventListener('toggle', closed);
                    player.removeAttribute('popover');
                    style.remove();
                };
                const closed = () => { if (!player.matches(':popover-open')) restore(); };
                document.head.append(style);
                player.popover = 'auto';
                player.addEventListener('toggle', closed);
                try { player.showPopover(); } catch {}
                if (player.matches(':popover-open')) return true;
                restore();
                return false;
            };
            const retry = (show = false) => {
                if (document.hidden) return 'Return to Layer to retry.';
                const visible = el => el && !el.closest('[hidden], [aria-disabled="true"]') &&
                    el.checkVisibility({visibilityProperty:true, opacityProperty:true});
                const mp3 = show && [...document.querySelectorAll('.win.tv.mp3 .tv-body')].find(visible);
                const sound = mp3 && mp3.querySelector('.keys button[data-k=sound]');
                if (sound && !sound.classList.contains('on')) return 'MP3 is off. Tap the speaker (Listen) to hear it away from the club.';
                if (localStorage.getItem('l777_tv') === '0') return 'Club screen off. Pick Watch along on the screen.';
                const volume = Number(localStorage.getItem('l777_music') ?? 100);
                if (!(volume > 0 && volume <= 100)) return 'Music muted. Raise Music in Layer controls.';
                const mapOff = localStorage.getItem('l777_radio') === '0';
                const player = document.querySelector('#game > .yt:not([hidden])');
                // Layer draws its start button before a failed track can drop the player.
                // Re-selecting the already active channel redraws Now without switching tracks.
                if (show) {
                    const start = () => [...(mp3 || document).querySelectorAll(mp3 ? ':scope > button.main:enabled' :
                        '.win.tv :is(.tv-body, .radio-body) > button.main:enabled')].find(button =>
                        button.textContent.trim() === 'Tap to start audio' && visible(button) &&
                        !(mapOff && button.closest('.radio-body')));
                    let button = start();
                    if (!button && sound && !player && mp3.querySelector('.scr > ul > li > a')) {
                        const current = mp3.querySelector('.mp3-ch button.on[data-ch]:enabled');
                        const channel = localStorage.getItem('l777_mp3ch') === 'home' ? 'home' : 'cyberia';
                        if (visible(current) && current.dataset.ch === channel) {
                            current.click();
                            button = start();
                        }
                    }
                    if (button) {
                        button.click();
                        return 'Asked Layer to start audio. Tap Play if prompted.' + lastError();
                    }
                    if (mp3 && !player) {
                        if (!sound) return 'MP3 open. Select Now to see the current track.';
                        if (!mp3.querySelector('.scr > ul > li > a')) return 'MP3 open. No track listed on this channel.';
                        return 'MP3 open. No player for this track.' + (lastError() || ' Tap the arrow next to the song to check it.');
                    }
                }
                if (!mp3 && mapOff && document.querySelector('.win.tv.radio:not([hidden])')) return 'Map radio off. Open the radio and tap Turn on.';
                if (!player) return 'No player.' + (lastError() || ' Look for "Tap to start audio" in Layer.');
                // Layer's catch-up alone skips a running player. Its own volume handler also retunes the spatial mix.
                const slider = document.querySelector('.win.tv .row.watch input[type=range], .win.tv.radio .row input[type=range]');
                if (slider && !slider.disabled && slider.min === '0' && slider.max === '100' &&
                    slider.step === '5' && Number(slider.value) === volume) {
                    slider.dispatchEvent(new Event('input', {bubbles:true}));
                }
                document.dispatchEvent(new Event('visibilitychange'));
                if (!player.querySelector('iframe:not(.tail)')) return 'Player not loaded. If it stays on tuning in, reopen Layer.';
                if (show && showPlayer(player)) return 'Music ' + volume + '%. Tap Play in the player. Tap outside to close.';
                return 'Music ' + volume + '%. Retried. Tap the game if silent.';
            };
            globalThis.sevenRetryRadio = (show = false) => {
                tapUntil = performance.now() + 15000;
                return retry(show);
            };
            // An embedded player may become ready after Layer's first one-shot input listener.
            window.addEventListener('pointerdown', event => {
                if (!event.isTrusted || performance.now() >= tapUntil || !event.target.closest?.('#game')) return;
                tapUntil = 0;
                retry();
            }, true);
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
        }
        """
}

#if os(iOS)
@MainActor @Observable final class LayerInput {
    var notice: String?
    @ObservationIgnored weak var view: WKWebView?
    @ObservationIgnored var layerCSS = ""
    @ObservationIgnored var chatEditing = false
    var gamePage = false

    func openTypingSettings() async {
        guard let view, let url = view.url, LayerKey.allowsInput(url) else { return }
        let result = try? await view.callAsyncJavaScript(layerTypingScript, arguments: ["origin": layerOrigin],
                                                         in: nil, contentWorld: .defaultClient)
        guard self.view === view, view.url == url else { return }
        if result as? Bool != true { notice = "Look under All settings → Chat once you’re in the world." }
    }

    func reloadLayer() {
        guard let view, let url = view.url, LayerKey.allowsInput(url),
              ["/", "/index.html"].contains(url.path) else { return }
        release()
        view.reloadFromOrigin()
    }

    func readCoverHUD() async -> [String: String] {
        guard let view, let url = view.url, LayerKey.allowsInput(url) else { return [:] }
        let result = try? await view.callAsyncJavaScript(layerCoverScript, arguments: ["origin": layerOrigin],
                                                         in: nil, contentWorld: .defaultClient)
        guard self.view === view, view.url == url else { return [:] }
        return result as? [String: String] ?? [:]
    }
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

    func retryRadio(report: Bool = false) {
        guard let view, let url = view.url, LayerKey.allowsInput(url) else { return }
        view.evaluateJavaScript("globalThis.sevenRetryRadio?.(\(report))", in: nil, in: .defaultClient) { [weak self, weak view] result in
            guard report, let self, let view, self.view === view else { return }
            notice = (try? result.get() as? String) ?? "Radio unavailable. Finish joining Layer and retry."
        }
    }

    func installScripts(in controller: WKUserContentController) {
        // Apply the mix before Layer creates its first player, including after sign-in.
        controller.removeAllUserScripts()
        if mixAudio || backgroundAudio {
            controller.addUserScript(WKUserScript(source: audioScript, injectionTime: .atDocumentStart,
                                                  forMainFrameOnly: true, in: .defaultClient))
        }
        controller.addUserScript(WKUserScript(source: LayerRadio.script, injectionTime: .atDocumentEnd,
                                              forMainFrameOnly: true, in: .defaultClient))
        // Layer protects the canvas, but holds can also land on the surrounding controls.
        controller.addUserScript(WKUserScript(source: """
            if (location.origin === '\(layerOrigin)') {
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
#endif
