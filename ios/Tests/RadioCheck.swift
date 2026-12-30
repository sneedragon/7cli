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
        }
        print("Layer radio retry, volume, mute, hidden, missing player, origin, player hit testing and dismissal passed")
    }
}
