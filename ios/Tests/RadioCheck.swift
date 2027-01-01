import AppKit
import WebKit

@main struct RadioCheck {
    @MainActor static func main() async throws {
        NSApplication.shared.setActivationPolicy(.prohibited)
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        let view = WKWebView(frame: CGRect(x: 0, y: 0, width: 400, height: 300), configuration: config)
        for origin in ["https://example.org", layerOrigin] {
            view.loadHTMLString("""
                <!doctype html><style>
                    #game {isolation:isolate; overflow:clip}
                    #game>.yt {position:absolute; z-index:0}
                    #game canvas {position:fixed; inset:0; width:100%; height:100%; z-index:1}
                </style>
                <div id="game"><div class="yt" style="left:-800px;width:60px;height:40px"><iframe></iframe></div><canvas></canvas></div>
                <div class="win tv radio"><div class="row"><input type="range" min="0" max="100" step="5" value="70"></div></div>
                """, baseURL: URL(string: origin)!)
            while view.isLoading { try await Task.sleep(for: .milliseconds(20)) }
            func cover(_ setup: String = "") async throws -> [String: String] {
                let value = try await view.callAsyncJavaScript(setup + "\n" + layerCoverScript,
                    arguments: ["origin": layerOrigin], in: nil, contentWorld: .defaultClient)
                return value as? [String: String] ?? [:]
            }
            let result = try await cover("""
                Object.defineProperty(document, 'hidden', {value:false, configurable:true});
                document.body.insertAdjacentHTML('beforeend',
                    '<div class="hud-topbar"><div class="purse hud-pod">' +
                    '<span class="starkey">★ 888</span><span class="where count-on">Room 123</span>' +
                    '<button class="count-on">12 online</button><button class="lv">Lv 14<i style="--k:63.2%"></i></button>' +
                    '</div></div><div class="events"><button data-k="gold"><em>0:57</em></button></div>');
                """)
            _ = try await view.evaluateJavaScript("""
                document.querySelector('.purse').insertAdjacentHTML('beforeend','<button class="gear"></button>');
                document.body.insertAdjacentHTML('beforeend',
                    '<div class="qp" hidden><button class="all"></button></div>' +
                    '<div class="win settings" hidden><div class="sets"><div class="tabs"><button data-tab="chat"></button></div>' +
                    '<div class="body"><label class="row"><span class="lbl">Live typing on the fan hub</span>' +
                    '<input type="checkbox"></label></div></div></div>');
                document.querySelector('.gear').onclick = () => document.querySelector('.qp').hidden = false;
                document.querySelector('.all').onclick = () => {
                    document.querySelector('.settings').hidden = false;
                    document.querySelector('.qp').hidden = true;
                };
                document.querySelector('.tabs button').onclick = () => document.body.dataset.chat = 'open';
                void 0
                """)
            for _ in 0..<2 {
                let opened = try await view.callAsyncJavaScript(layerTypingScript, arguments: ["origin":layerOrigin],
                                                                in: nil, contentWorld: .defaultClient)
                precondition(opened as? Bool == (origin == layerOrigin))
                let chat = try await view.evaluateJavaScript("document.body.dataset.chat === 'open'")
                let shared = try await view.evaluateJavaScript("document.querySelector('.settings input').checked")
                precondition(chat as? Bool == (origin == layerOrigin) && shared as? Bool == false)
            }
            _ = try await view.evaluateJavaScript("document.querySelector('.settings').remove(); document.querySelector('.qp').remove()")
            if origin == layerOrigin {
                precondition(result == ["level":"14", "progress":"63.2", "online":"12", "gold":"0:57", "soon":"0"])
                let radar = try await cover("""
                    document.querySelector('.hud-topbar').insertAdjacentHTML('beforeend',
                        '<div class="hud-world"><div class="nearby"><button class="nb-key"><span class="nb-ct">6</span></button></div></div>');
                    """)
                precondition(radar["bugs"] == "6")
                let hiddenRadar = try await cover("document.querySelector('.nearby').hidden = true;")
                precondition(hiddenRadar == result)
                let spin = try await cover("""
                    document.body.insertAdjacentHTML('beforeend',
                        '<div class="bag album"><div class="al-title"><small class="al-count">8 found</small>' +
                        '<span class="al-count">High tide · low in 35m</span></div></div>' +
                        '<div class="spindock"><div class="spinhud is-sweet"><span class="sd-dep" data-dep="mid">MID</span></div></div>');
                    """)
                precondition(spin["tide"] == "-35" && spin["depth"] == "1" && spin["cadence"] == "1")
                let hooked = try await cover("""
                    document.querySelector('.spindock').hidden = true;
                    document.querySelector('.album span').textContent = 'Low tide · 5m left';
                    document.body.insertAdjacentHTML('beforeend','<div class="fightrig"><span class="on" data-part="line">gear</span></div>');
                    """)
                precondition(hooked["tide"] == "5" && hooked["fight"] == "2" && hooked["depth"] == nil)
                let catchCard = try await cover("""
                    document.querySelector('.album').hidden = true;
                    document.querySelector('.fightrig').hidden = true;
                    document.body.insertAdjacentHTML('beforeend',
                        '<div class="catch show"><b>private</b><small>Tin · 2.34 kg · sells ×1.20</small>' +
                        '<div class="tags"><span class="morph morph-gilded">private</span></div></div>');
                    """)
                precondition(catchCard == result.merging(["grams":"2340", "morph":"2"]) { _, new in new })
                let board = try await cover("""
                    document.querySelector('.catch').hidden = true;
                    document.body.insertAdjacentHTML('beforeend',
                        '<div class="win fishboard"><div class="fb-derby"><div class="fb-derby-fill" style="width:64%"></div>' +
                        '<button class="fb-derby-claim">Claim</button></div></div>');
                    """)
                precondition(board["derby"] == "64" && board["reward"] == "1")
                let clear = try await cover("document.querySelector('.fishboard').hidden = true;")
                precondition(clear == result)
                let withEffects = try await cover("""
                    document.getElementById('game').insertAdjacentHTML('afterbegin',
                        '<div class="pass"><canvas style="opacity:0"></canvas></div>');
                    """)
                precondition(withEffects == result, "An invisible effects canvas must not blank the Layer page")
                let nested = try await cover("""
                    const status = document.querySelector('.purse');
                    status.style.display = 'contents';
                    status.querySelector('.lv').outerHTML = '<div><button class="lv">LV 15<i style="--k:2%"></i></button></div>';
                    """)
                precondition(nested["level"] == "15" && nested["progress"] == "2")
                _ = try await view.evaluateJavaScript("document.querySelector('.pass').remove()")
                let soon = try await cover("""
                    document.querySelector('.events button').className = 'soon';
                    document.querySelector('.events em').textContent = 'starts in 1:03';
                    document.querySelector('.lv').hidden = true;
                    """)
                precondition(soon == ["online":"12", "gold":"1:03", "soon":"1"])
                let gone = try await cover("document.querySelector('.purse').hidden = true;")
                precondition(gone == ["playing":"1"], "Only play time is available with the HUD hidden")
                let restoredHUD = try await cover("""
                    document.querySelector('.purse').hidden = false;
                    document.querySelector('.lv').hidden = false;
                    """)
                precondition(restoredHUD["level"] == "15")
                let hiddenGame = try await cover("Object.defineProperty(document, 'hidden', {value:true, configurable:true});")
                precondition(hiddenGame.isEmpty)
            } else {
                precondition(result.isEmpty)
            }
            _ = try await view.evaluateJavaScript("document.querySelector('.hud-topbar').remove(); document.querySelector('.events').remove()")
            _ = try await view.evaluateJavaScript("""
                Object.defineProperty(document, 'hidden', {value:false, configurable:true});
                window.tunes = 0; window.syncs = 0;
                document.querySelector('input').oninput = () => tunes++;
                document.addEventListener('visibilitychange', () => syncs++);
                localStorage.setItem('l777_music','70');
                """ + LayerRadio.script)
            func retry(_ action: String = "") async throws -> String {
                try await view.evaluateJavaScript(action + "; [window.sevenRetryRadio?.(),tunes,syncs,localStorage.l777_music].join('|')") as! String
            }
            let first = try await retry()
            if origin != layerOrigin {
                precondition(first == "|0|0|70")
                continue
            }
            precondition(first.hasSuffix("|1|1|70") && first.contains("70%"))
            let muted = try await retry("localStorage.l777_music='0'")
            precondition(muted.hasSuffix("|1|1|0") && muted.contains("muted"))
            let off = try await retry("localStorage.l777_music='55'; localStorage.l777_tv='0'")
            precondition(off.contains("Watch along") && off.hasSuffix("|1|1|55"))
            let radioOff = try await retry("localStorage.l777_tv='1';localStorage.l777_radio='0'")
            precondition(radioOff.contains("Turn on") && radioOff.hasSuffix("|1|1|55"))
            let absent = try await retry("localStorage.l777_radio='1';document.querySelector('.yt').hidden=true")
            precondition(absent.contains("No player") && absent.hasSuffix("|1|1|55"))
            let hidden = try await retry("Object.defineProperty(document,'hidden',{value:true});document.querySelector('.yt').hidden=false")
            precondition(hidden.hasSuffix("|1|1|55"))
            let presented = try await view.evaluateJavaScript("""
                Object.defineProperty(document, 'hidden', {value:false});
                const player = document.querySelector('.yt'), frame = player.querySelector('iframe');
                const original = frame.contentDocument;
                const hit = () => document.elementFromPoint(innerWidth/2, innerHeight/2);
                document.querySelector('.radio').classList.remove('radio');
                localStorage.l777_radio='0';
                sevenRetryRadio();
                const covered = hit() === document.querySelector('canvas') && !player.hasAttribute('popover');
                const prompt = sevenRetryRadio(true);
                covered && prompt.includes('Tap Play') && hit() === frame && frame.contentDocument === original;
                """) as! Bool
            precondition(presented)
            _ = try await view.evaluateJavaScript("player.hidePopover()")
            try await Task.sleep(for: .milliseconds(100))
            let restored = try await view.evaluateJavaScript("""
                !player.hasAttribute('popover') && player.style.left === '-800px' &&
                    frame.contentDocument === original && hit() === document.querySelector('canvas')
                """) as! Bool
            precondition(restored)
            for kind in ["mp3", "club", "radio"] {
                let restarted = try await view.evaluateJavaScript("""
                    (() => {
                        const panel = document.querySelector('.win.tv');
                        panel.className = 'win tv \(kind)';
                        panel.innerHTML = `<div class="\(kind == "radio" ? "radio" : "tv")-body">
                            <button class="main">Play now</button>
                            <button class="main" hidden>Tap to start audio</button>
                            <button class="main" disabled>Tap to start audio</button>
                            <button class="main">Tap to start audio</button>
                            <div class="row"><button class="main">Add to queue</button></div>
                        </div>`;
                        const start = panel.querySelector('button:last-of-type');
                        let attempts = 0, wrong = 0;
                        panel.onclick = e => {
                            if (e.target !== start) { wrong++; return; }
                            attempts++;
                            player.hidden = false;
                            start.remove();
                        };
                        player.hidden = true;
                        localStorage.l777_radio = '1';
                        localStorage.l777_music = '0';
                        sevenRetryRadio(true);
                        localStorage.l777_music = '55';
                        localStorage.l777_tv = '0';
                        sevenRetryRadio(true);
                        localStorage.l777_tv = '1';
                        panel.hidden = true;
                        sevenRetryRadio(true);
                        panel.hidden = false;
                        localStorage.l777_radio = '0';
                        if (panel.classList.contains('radio')) {
                            sevenRetryRadio(true);
                            localStorage.l777_radio = '1';
                        }
                        sevenRetryRadio();
                        if (attempts || wrong || !player.hidden) return false;
                        sevenRetryRadio(true);
                        return attempts === 1 && !wrong && !player.hidden && localStorage.l777_music === '55';
                    })()
                    """) as! Bool
                precondition(restarted, "Missing player recovery failed for \(kind)")
            }
            let mp3 = try await view.evaluateJavaScript("""
                (() => {
                    const panel = document.querySelector('.win.tv');
                    panel.className = 'win tv mp3';
                    panel.innerHTML = `<div class="tv-body">
                        <div class="mp3-ch"><button class="on" data-ch="cyberia">Cyberia</button>
                            <button data-ch="home">Home</button></div>
                        <div class="scr"><ul><li><a href="#track">↗</a></li></ul></div>
                        <div class="row keys"><button data-k="sound">Listen</button></div>
                        <div class="row"><button class="main">Play now</button></div>
                    </div>`;
                    const sound = panel.querySelector('[data-k=sound]');
                    const redraw = panel.querySelector('[data-ch=cyberia]');
                    const start = document.createElement('button');
                    start.className = 'main';
                    start.textContent = 'Tap to start audio';
                    const actions = [];
                    panel.onclick = e => {
                        actions.push(e.target.textContent);
                        if (e.target === redraw) panel.firstChild.append(start);
                        if (e.target === start) { player.hidden = false; start.remove(); }
                    };
                    player.hidden = true;
                    localStorage.l777_mp3ch = 'cyberia';
                    if (!sevenRetryRadio(true).includes('Listen')) return false;
                    sound.classList.add('on');
                    sevenRetryRadio();
                    if (actions.length) return false;
                    sevenRetryRadio(true);
                    if (player.hidden || actions.join('|') !== 'Cyberia|Tap to start audio') return false;
                    player.hidden = true;
                    localStorage.l777_mp3ch = 'home';
                    const message = sevenRetryRadio(true);
                    if (actions.length !== 2 || !message.includes('MP3') || !message.includes('track')) return false;
                    const yt = 'https://www.youtube-nocookie.com';
                    const report = (origin, source, event, info) =>
                        window.dispatchEvent(new MessageEvent('message', {origin, source, data:JSON.stringify({event,info})}));
                    report(yt, window, 'onError', 150);
                    report('https://example.org', frame.contentWindow, 'onError', 150);
                    if (sevenRetryRadio(true).includes('150')) return false;
                    player.hidden = false;
                    report(yt, frame.contentWindow, 'onError', 150);
                    frame.remove();
                    player.hidden = true;
                    if (!sevenRetryRadio(true).includes('150')) return false;
                    player.prepend(frame);
                    report(yt, frame.contentWindow, 'onStateChange', 1);
                    return !sevenRetryRadio(true).includes('150') && actions.length === 2;
                })()
                """) as! Bool
            precondition(mp3, "Recover the current MP3 track without changing channels")
        }
        print("Layer cover HUD, MP3, club and radio restart, volume, mute, hidden, origin, player hit testing and dismissal passed")
    }
}
