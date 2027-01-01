import GameController
import SwiftUI
import WebKit

enum LayerPanel { case controls, move }

struct LayerToolSheet: View {
    @Environment(\.ink) private var ink
    @Environment(\.dismiss) private var dismiss
    let tool: LayerTool
    let session: Session
    let input: LayerInput
    @State private var feed: LayerUpdates?
    @State private var failed = false
    @State private var retry = 0
    @State private var confirmReload = false
    @State private var webChat = false

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("7CLI  " + tool.rawValue).bold()
                Spacer()
                Button("Done") { dismiss() }.frame(minHeight: 44)
            }.padding(.horizontal).background(ink.bar)
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if tool == .typing { typing } else { patches }
                }.frame(maxWidth: .infinity, alignment: .leading).padding()
            }
        }
        .font(.subheadline.monospaced()).foregroundStyle(ink.text).tint(ink.accent)
        .background(ink.bg).presentationDetents(tool == .typing ? [.medium, .large] : [.large])
    }

    @ViewBuilder private var typing: some View {
        Text("Live typing on the fan hub").bold().foregroundStyle(ink.accent)
        Text("If you turn this on, people on 777 and in other games can see what you type in Layer’s global chat before you send it. Your 7CLI drafts stay private.")
        Text("Gear → All settings → Chat → Live typing on the fan hub").foregroundStyle(ink.dim)
        if !session.demo {
            if session.layerOpen {
                Button("Open Layer’s Chat settings") {
                    dismiss()
                    Task { await input.openTypingSettings() }
                }.disabled(!input.gamePage)
            } else {
                Button("Play Layer") { dismiss(); session.openGame(.layer) }
            }
            Button("View live chat on 777 ↗") { webChat = true }
                .sheet(isPresented: $webChat) { Browser(url: URL(string: "https://sevensevenseven.net/chat")!) }
        }
    }

    @ViewBuilder private var patches: some View {
        if session.demo {
            Text("Layer updates are unavailable in offline preview.")
        } else if let feed {
            Text("Layer \(feed.version) · \(feed.playing) playing").bold().foregroundStyle(ink.accent)
            if session.layerOpen && input.gamePage {
                Button("Reload Layer") { confirmReload = true }
                    .confirmationDialog("Reload Layer and reconnect to the world?", isPresented: $confirmReload, titleVisibility: .visible) {
                        Button("Reload Layer", role: .destructive) { input.reloadLayer(); dismiss() }
                    } message: { Text("Finish your current activity first.") }
            }
            ForEach(feed.updates.prefix(5), id: \.at) { patch in
                Divider().overlay(ink.rule)
                HStack {
                    Text("v" + patch.version).bold().foregroundStyle(ink.link)
                    Spacer()
                    Text(Date(timeIntervalSince1970: Double(patch.at) / 1000), style: .date).foregroundStyle(ink.dim)
                }
                Text(verbatim: patch.notes).lineSpacing(4)
            }
        } else if failed {
            Text("Couldn’t load updates from 777.")
            Button("Retry") { failed = false; retry += 1 }
        } else {
            ProgressView("Checking 777…").task(id: retry) {
                do { feed = try await session.client.layerUpdates() }
                catch { if !Task.isCancelled { failed = true } }
            }
        }
    }
}

extension LayerHUD {
    func style(controller: Bool, reduced: Bool) -> String {
        let scope = "body:has(#game canvas)"
        // Layer reserves unscaled map space but zooms both the chat panel and the HUD.
        let dock = "\(scope).chat-side:has(.win.chat.dock:not([hidden]))"
        let side = "calc(var(--side) / var(--ui-scale,1))"
        var rules = """
        \(dock){--seven-side:var(--side,0px)}
        \(dock).ui-scaled :is(.hud,.purse,.toasts){--seven-side:\(side)}
        \(dock).ui-scaled .win.chat.dock{width:\(side)}
        \(dock).ui-scaled .hud{right:\(side)}

        """
        if inset > 0 {
            rules += "\(scope)>.hud-topbar{top:calc(var(--gt,max(10px,env(safe-area-inset-top))) + \(min(inset,48))px)!important}\n"
        }
        if bar != .auto {
            let alignment = bar == .left ? "flex-start" : bar == .right ? "flex-end" : "center"
            rules += """
            \(scope) .hud > :is(.hud-console,.bar){align-self:\(alignment)!important}
            @media (orientation:landscape) {
              \(scope).m-phone:not(.m-hotbar) .hud .bar{right:\(bar == .right ? "max(8px,env(safe-area-inset-right))" : "auto")!important;
                left:\(bar == .left ? "max(8px,env(safe-area-inset-left))" : bar == .center ? "50%" : "auto")!important;
                translate:\(bar == .center ? "-50% 0" : "none")!important}
            }

            """
        }
        if notes != .auto {
            let left = notes == .right ? "auto" : "max(8px,env(safe-area-inset-left))"
            let right = notes == .left ? "auto" : "max(8px,env(safe-area-inset-right))"
            rules += """
            \(scope)>.toasts{left:\(left)!important;right:\(right)!important;
              align-items:\(notes == .left ? "flex-start" : notes == .right ? "flex-end" : "center")!important;
              max-width:\(notes == .center ? "none" : "65%")!important;
              top:calc(var(--gt,8px) + var(--purse,52px) + \(6 + min(48,max(0,inset)))px)!important;bottom:auto!important}

            """
        }
        if controller {
            rules += "\(scope)>.stick:has(>canvas.base),\(scope) .hud .tpad{display:none!important}\n"
        }
        if reduced {
            rules += """
            \(scope) #game>.haze,\(scope) #game>.glowcap,\(scope) #game>.wired:after{display:none!important}
            \(scope) :is(.hud,.purse,.toasts,.bag,.win,.qp) *{animation-duration:1ms!important;animation-iteration-count:1!important;transition-duration:0s!important;backdrop-filter:none!important}

            """
        }
        return rules + freePositions(scope)
    }
}

extension LayerInput {
    func hudFrames(in size: CGSize) async -> (controls: [String: CGRect], width: CGFloat) {
        guard let view, let url = view.url, LayerKey.allowsInput(url) else { return ([:], size.width) }
        let result = try? await view.callAsyncJavaScript("""
            if (location.origin !== origin || !document.querySelector('#game canvas')) return null;
            const frames = {}, narrow = matchMedia('(max-width:699px)').matches;
            for (const [name, selector] of Object.entries(groups)) {
                if (!narrow && name === 'Top row') continue;
                const node = document.querySelector('body' + selector);
                if (!node?.getClientRects().length || !node.checkVisibility({opacityProperty:true,visibilityProperty:true})) continue;
                if (name === 'Side bar' && getComputedStyle(node).position !== 'fixed') continue;
                let {x,y,width,height} = node.getBoundingClientRect();
                if (name === 'Status' && narrow && getComputedStyle(node).position !== 'fixed') {
                    const end = Array.from(node.children, c => c.getBoundingClientRect().right);
                    width = Math.min(width, Math.max(0,...end) - x + 8);
                }
                if (name === 'Stick') {
                    const base = node.querySelector('canvas.base').getBoundingClientRect();
                    x = base.x + base.width/2 - 68; y = base.y + base.height/2 - 64;
                    width = 136; height = 128;
                }
                if (name === 'Alerts' && getComputedStyle(node).translate === 'none') {
                    const style = getComputedStyle(node), zoom = parseFloat(style.zoom) || 1;
                    const w = Math.min(innerWidth * 0.65, 220 * zoom);
                    if (style.alignItems === 'center') x += (width-w)/2;
                    if (style.alignItems === 'flex-end') x += width-w;
                    width = w;
                    if (!height) { height = 36 * zoom; if (y > innerHeight/2) y -= height; }
                }
                if (width && height) frames[name] = [x/innerWidth,y/innerHeight,width/innerWidth,height/innerHeight];
            }
            const dock = document.querySelector('body.chat-side .win.chat.dock:not([hidden])');
            return {frames, width: dock?.getBoundingClientRect().left / innerWidth || 1};
            """, arguments: ["origin": layerOrigin, "groups": LayerHUD.targets], in: nil, contentWorld: .defaultClient)
        guard let data = result as? [String: Any], let frames = data["frames"] as? [String: [Double]],
              let fraction = data["width"] as? Double, fraction > 0, fraction <= 1 else { return ([:], size.width) }
        let controls: [String: CGRect] = frames.compactMapValues { r in
            guard r.count == 4, r.allSatisfy(\.isFinite), r[2] > 0, r[3] > 0 else { return nil }
            return CGRect(x: r[0] * size.width, y: r[1] * size.height,
                          width: min(1, r[2]) * size.width, height: min(1, r[3]) * size.height)
        }
        return (controls, fraction * size.width)
    }

    func applyStyle() {
        guard let view, let url = view.url, LayerKey.allowsInput(url) else { return }
        view.callAsyncJavaScript("""
            if (location.origin !== origin) return;
            let sheet = document.getElementById('seven-layer-ui');
            if (!css.includes('--seven-w')) {
                globalThis.sevenSizes?.disconnect();
                globalThis.sevenMount?.disconnect();
                delete globalThis.sevenSizes;
                delete globalThis.sevenMount;
            } else if (!globalThis.sevenSizes) {
                // A translated row traps fixed children. Offset rows by their measured size instead.
                const sizes = globalThis.sevenSizes = new ResizeObserver(entries => {
                    for (const {target, borderBoxSize: [box]} of entries) {
                        target.style.setProperty('--seven-w', box.inlineSize + 'px');
                        target.style.setProperty('--seven-h', box.blockSize + 'px');
                    }
                });
                function watch() {
                    sizes.disconnect();
                    for (const node of document.querySelectorAll(containers)) sizes.observe(node,{box:'border-box'});
                }
                watch();
                globalThis.sevenMount = new MutationObserver(watch);
                globalThis.sevenMount.observe(document.body, {childList:true});
            }
            if (!css) { sheet?.remove(); return; }
            if (!sheet) {
                sheet = document.createElement('style');
                sheet.id = 'seven-layer-ui';
                document.head.append(sheet);
            }
            sheet.textContent = css;
            """, arguments: ["css": layerCSS, "origin": layerOrigin, "containers": LayerHUD.containerSelector],
            in: nil, in: .defaultClient, completionHandler: nil)
    }

    // Use Layer's range controls so its own handlers update playback, camera and saved values.
    func sliders(_ name: String = "", value: Int = 0) async -> [Int]? {
        guard let view, let url = view.url, LayerKey.allowsInput(url) else { return nil }
        let result = try? await view.callAsyncJavaScript("""
            if (location.origin !== origin || !document.querySelector('#game canvas')) return null;
            const ranges = document.querySelectorAll('body > .qp .sl input[type=range]');
            if (ranges.length !== 2) return null;
            const [music, zoom] = ranges;
            if (music.min !== '0' || music.max !== '100' || zoom.min !== '60' || zoom.max !== '140'
                || music.step !== '5' || zoom.step !== '5') return null;
            function current(key, input) {
                const saved = Number(localStorage.getItem(key) ?? 100);
                return Number.isFinite(saved) && saved >= +input.min && saved <= +input.max ? saved : 100;
            }
            const root = document.documentElement;
            function uiSize() {
                const percent = Math.round(Number(root.style.getPropertyValue('--ui-scale')) * 100);
                return percent >= 60 && percent <= 120 ? percent : 0;
            }
            if (name === 'size') {
                if (!uiSize() || value < 60 || value > 120 || value % 5) return null;
                const slider = document.querySelector('.win.settings .sets .body input[type=range][min="60"][max="120"][step="5"]');
                if (slider && document.querySelector('.win.settings .tabs [data-tab=look].on')) {
                    slider.value = String(value);
                    slider.dispatchEvent(new Event('input', {bubbles:true}));
                } else {
                    // Layer detaches the Look tab when inactive. Mirror its preference only on explicit edits.
                    localStorage.setItem('bb_ui_scale', String(value));
                    root.style.setProperty('--ui-scale', String(value / 100));
                    document.body.classList.toggle('ui-scaled', value !== 100);
                }
            } else if (name) {
                const input = name === 'music' ? music : name === 'zoom' ? zoom : null;
                if (!input || value < +input.min || value > +input.max || value % 5) return null;
                input.value = String(value);
                input.dispatchEvent(new Event('input', {bubbles:true}));
            }
            return [current('l777_music', music), current('bb_zoom', zoom), uiSize()];
            """, arguments: ["origin": layerOrigin, "name": name, "value": value],
            in: nil, contentWorld: .defaultClient)
        guard let values = result as? [Int], values.count == 3 else { return nil }
        return values
    }
}

@MainActor @Observable final class LayerRun {
    var level: Float = -1
    var charging = false
    var heat = ProcessInfo.processInfo.thermalState
    var controller = false
    var initialLevel: Float?
    private var ownsMonitoring = false
    private var started: TimeInterval?
    private var elapsed: TimeInterval = 0

    func seconds(at now: TimeInterval = ProcessInfo.processInfo.systemUptime) -> Int {
        Int(elapsed + (started.map { max(0, now - $0) } ?? 0))
    }

    func active(_ active: Bool, at now: TimeInterval = ProcessInfo.processInfo.systemUptime) {
        if active {
            if started == nil { started = now }
        } else if let started {
            elapsed += max(0, now - started)
            self.started = nil
        }
    }

    func begin() {
        elapsed = 0
        started = nil
        initialLevel = nil
        ownsMonitoring = !UIDevice.current.isBatteryMonitoringEnabled
        if ownsMonitoring { UIDevice.current.isBatteryMonitoringEnabled = true }
        refresh()
    }

    func refresh() {
        level = UIDevice.current.batteryLevel
        if initialLevel == nil && level >= 0 { initialLevel = level }
        charging = UIDevice.current.batteryState == .charging
        heat = ProcessInfo.processInfo.thermalState
        controller = GCController.controllers().contains { $0.extendedGamepad != nil }
    }

    func end() {
        if ownsMonitoring { UIDevice.current.isBatteryMonitoringEnabled = false }
        ownsMonitoring = false
    }

    var hot: Bool { heat == .serious || heat == .critical }
    var readout: LayerReadout { LayerReadout(level: level, charging: charging, heat: heat) }
}


struct LayerControls: ViewModifier {
    @Environment(\.ink) private var ink
    @Environment(\.scenePhase) private var phase
    @Binding var autoPad: Bool
    @AppStorage("layer.effects") private var effects = "Auto"
    @Binding var mode: LayerPanel?
    @State private var moves: [String: CGPoint] = [:]
    @Binding var hud: LayerHUD
    @Binding var mini: Bool
    let layout: String
    let run: LayerRun
    let input: LayerInput
    let session: Session
    @State private var tab = "Play"
    @State private var top = false
    @State private var ranges: [Int]?
    @State private var failed = false

    private var reduced: Bool { effects == "Low" || (effects == "Auto" && run.hot) }
    private var preview: LayerHUD {
        var preview = hud
        if mode == .move && !moves.isEmpty {
            preview.positions = (hud.positions ?? [:]).merging(moves) { _, new in new }
        }
        return preview
    }

    private var css: String {
        preview.style(controller: autoPad && run.controller, reduced: reduced)
    }

    func body(content: Content) -> some View {
        content
            .onAppear { run.begin(); run.active(phase == .active) }
            .onChange(of: [input.gamePage, input.backgroundAudio, input.mixAudio], initial: true) { _, _ in
                do { try input.configurePlayback(active: input.gamePage) }
                catch { session.error = "Couldn't update Layer audio. Check Play settings." }
            }
            .onDisappear {
                run.end()
                do { try input.configurePlayback(active: false) }
                catch { session.error = "Couldn't restore audio settings." }
            }
            .onChange(of: phase) { _, next in
                run.active(next == .active)
                if next == .background && input.gamePage && !input.backgroundAudio {
                    input.view?.pauseAllMediaPlayback(completionHandler: nil)
                }
                if next == .active {
                    run.refresh()
                    if input.gamePage && !input.chatEditing { input.retryRadio() }
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: UIDevice.batteryLevelDidChangeNotification)) { _ in run.refresh() }
            .onReceive(NotificationCenter.default.publisher(for: UIDevice.batteryStateDidChangeNotification)) { _ in run.refresh() }
            .onReceive(NotificationCenter.default.publisher(for: ProcessInfo.thermalStateDidChangeNotification)) { _ in run.refresh() }
            .onReceive(NotificationCenter.default.publisher(for: .GCControllerDidConnect)) { _ in run.refresh() }
            .onReceive(NotificationCenter.default.publisher(for: .GCControllerDidDisconnect)) { _ in run.refresh() }
            .onChange(of: css, initial: true) { _, value in
                input.layerCSS = value
                input.applyStyle()
            }
            .overlay {
                if mode == .move {
                    LayerHUDEditor(input: input, moves: $moves) { save in
                        if save && !moves.isEmpty { hud = preview }
                        mode = nil
                    }
                } else if mode == .controls {
                    GeometryReader { proxy in
                        panel
                            .frame(maxWidth: max(0, min(362, proxy.size.width - 16)))
                            .frame(height: min(350, max(0, proxy.size.height - 16)))
                            .background(ink.bg.opacity(0.97), in: RoundedRectangle(cornerRadius: 14))
                            .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(ink.rule))
                            .padding(8)
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: top ? .top : .bottom)
                    }
                    .task { await readControls() }
                    .accessibilityAction(.escape) { mode = nil }
                }
            }
            .overlay(alignment: .top) {
                if let notice = input.notice {
                    Text(notice).font(.footnote.monospaced()).foregroundStyle(ink.text)
                        .padding(10).background(ink.bar, in: RoundedRectangle(cornerRadius: 10))
                        .padding().allowsHitTesting(false)
                        .task(id: notice) {
                            try? await Task.sleep(for: .seconds(5))
                            if !Task.isCancelled { input.notice = nil }
                        }
                }
            }
            .onChange(of: input.gamePage) { _, onGame in
                if !onGame { mode = nil; input.notice = nil }
            }
            .onChange(of: layout) { _, _ in
                if mode == .move { mode = nil }
            }
            .onChange(of: mode) { _, next in
                if next != .move { moves.removeAll() }
                if next == nil { input.restoreControllerFocus() }
            }
    }

    private func readControls() async {
        failed = false
        ranges = nil
        let result = await input.sliders()
        if !Task.isCancelled { ranges = result; failed = result == nil }
    }

    private var panel: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                Text("/layer").bold().foregroundStyle(ink.accent)
                Text(layout).foregroundStyle(ink.dim).lineLimit(1).minimumScaleFactor(0.7)
                Spacer(minLength: 0)
                Button { top.toggle() } label: {
                    Image(systemName: top ? "arrow.down.to.line" : "arrow.up.to.line").frame(width: 44, height: 44)
                }.accessibilityLabel("Move panel \(top ? "down" : "up")")
                Button { mode = nil } label: {
                    Image(systemName: "xmark").frame(width: 44, height: 44)
                }.accessibilityLabel("Close Layer controls")
            }
            .padding(.leading, 14).padding(.trailing, 4)
            Picker("Layer controls", selection: $tab) {
                ForEach(["Play", "HUD", "Stats"], id: \.self) { Text($0) }
            }.pickerStyle(.segmented).padding(.horizontal, 12)
            ScrollView {
                VStack(spacing: 12) {
                    switch tab {
                    case "HUD": hudControls
                    case "Stats": dashboard
                    default: quick
                    }
                }.padding(14)
            }
        }
        .font(.system(.subheadline, design: .monospaced))
        .foregroundStyle(ink.text)
        .tint(ink.accent)
        .buttonStyle(.plain)
    }

    private func slider(_ title: String, _ value: Int, _ bounds: ClosedRange<Int>,
                        _ step: Int, set: @escaping (Int) -> Void) -> some View {
        HStack {
            Text(title).frame(minWidth: 62, alignment: .leading)
            Slider(value: Binding(get: { Double(value) }, set: { set(Int($0.rounded())) }),
                   in: Double(bounds.lowerBound)...Double(bounds.upperBound), step: Double(step))
                .accessibilityLabel(title).accessibilityValue(String(value))
            Text("\(value)").foregroundStyle(ink.accent).frame(minWidth: 32, alignment: .trailing)
        }
    }

    @ViewBuilder private var quick: some View {
        if let values = ranges {
            if values[2] != 0 {
                slider("UI %", values[2], 60...120, 5) { change(2, $0) }
            }
            slider("Zoom %", values[1], 60...140, 5) { change(1, $0) }
            slider("Music", values[0], 0...100, 5) { change(0, $0) }
        } else if failed {
            Button("Join Layer, then tap to retry controls") { Task { await readControls() } }
                .foregroundStyle(ink.alert)
        } else {
            ProgressView()
        }
        Toggle("Mini chat", isOn: $mini)
        Toggle("Controller mode", isOn: $autoPad)
        Text(!autoPad ? "Touch controls stay available." : run.controller ? "Controller connected" : "Connect a controller to hide touch controls.")
            .font(.caption.monospaced()).foregroundStyle(ink.dim)
    }

    private func change(_ index: Int, _ value: Int) {
        guard let previous = ranges?[index], previous != value else { return }
        ranges?[index] = value
        Task {
            let response = await input.sliders(["music", "zoom", "size"][index], value: value)
            if ranges?[index] == value && response?[index] != value {
                ranges = nil
                failed = true
            }
        }
    }

    private func dock(_ label: String, _ selection: Binding<LayerHUD.Dock>) -> some View {
        HStack {
            Text(label)
            Spacer()
            Picker(label, selection: selection) {
                ForEach(LayerHUD.Dock.allCases, id: \.self) { Text($0.rawValue.capitalized).tag($0) }
            }.labelsHidden().pickerStyle(.menu)
        }
    }

    @ViewBuilder private var hudControls: some View {
        Button("Move HUD", systemImage: "arrow.up.and.down.and.arrow.left.and.right") { mode = .move }
            .foregroundStyle(ink.accent).frame(minHeight: 44)
        ForEach(["Hotbar", "Alerts"], id: \.self) { name in
            if hud.positions?[name] != nil {
                Button("Return \(name) to dock") { hud.positions?[name] = nil }
            } else {
                dock(name, name == "Hotbar" ? $hud.bar : $hud.notes)
            }
        }
        slider("Top gap", hud.inset, 0...48, 4) { hud.inset = $0 }
        Button("Reset HUD") { hud = LayerHUD() }.foregroundStyle(ink.accent)
    }

    @ViewBuilder private var dashboard: some View {
        TimelineView(.periodic(from: .now, by: 1)) { tick in
            let elapsed = run.seconds()
            VStack(spacing: 12) {
                LabeledContent("Active play", value: String(format: "%d:%02d:%02d", elapsed / 3600, elapsed / 60 % 60, elapsed % 60))
                LabeledContent("Battery & heat") { run.readout }
                if let initial = run.initialLevel, run.level >= 0 {
                    let delta = Int((run.level * 100).rounded()) - Int((initial * 100).rounded())
                    LabeledContent("Battery change", value: String(format: "%+d%%", delta))
                }
                if let sample = session.chatSample, session.status == nil, tick.date.timeIntervalSince(sample.date) < 15 {
                    LabeledContent("Chat response", value: "\(sample.milliseconds) ms")
                } else {
                    LabeledContent("Chat response", value: session.status == nil ? "Waiting" : "Retrying")
                }
            }
        }
        Picker("Effects", selection: $effects) {
            ForEach(["Full", "Auto", "Low"], id: \.self) { Text($0) }
        }.pickerStyle(.segmented)
        Text(reduced ? "Reduced effects active" : "Auto reduces effects when iOS reports HOT or CRITICAL.")
            .font(.caption.monospaced()).foregroundStyle(ink.dim)
    }
}

struct LayerMiniChat: View {
    @Environment(\.ink) private var ink
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let session: Session
    @State private var ids: [String] = []

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            ForEach(ids.compactMap { session.visibleMessage($0) }) { message in
                HStack(spacing: 5) {
                    Text(verbatim: "~" + message.handle).foregroundStyle(ink.accent).bold()
                    Text(verbatim: message.summary).foregroundStyle(ink.text)
                }
                .font(.caption.monospaced()).lineLimit(1)
                .padding(.horizontal, 8).padding(.vertical, 4)
                .background(ink.bar.opacity(0.92), in: RoundedRectangle(cornerRadius: 6))
            }
        }
        .onChange(of: session.messages.last?.id) { old, _ in
            guard let old else { return }
            let new = session.layerMessages(after: old).map(\.id)
            if !new.isEmpty { ids = Array((ids + new).suffix(3)) }
        }
        .task(id: ids) {
            guard !ids.isEmpty else { return }
            try? await Task.sleep(for: .seconds(6))
            if !Task.isCancelled { withAnimation(reduceMotion ? nil : .easeOut(duration: 0.35)) { ids = [] } }
        }
    }
}

private struct LayerHUDEditor: View {
    @Environment(\.ink) private var ink
    let input: LayerInput
    @Binding var moves: [String: CGPoint]
    let finish: (Bool) -> Void
    @State private var frames: [String: CGRect]?
    @State private var playWidth: CGFloat?
    @State private var start: (finger: CGPoint, frame: CGRect)?
    @State private var buttons = false
    @State private var refresh = 0
    @State private var focus: String?
    @State private var top = true

    private func title(_ name: String) -> String {
        // Keep the original keys for saved HUD positions.
        switch name {
        case "Buttons": "Touch pad"
        case "Players": "Nearby bugs"
        default: name
        }
    }

    private func names(buttons: Bool) -> [String] {
        (frames ?? [:]).keys.filter { (LayerHUD.buttons[$0] != nil) == buttons }.sorted()
    }

    private func select(_ name: String) {
        buttons = LayerHUD.buttons[name] != nil
        focus = name
    }

    var body: some View {
        GeometryReader { pane in
            let playSize = CGSize(width: min(playWidth ?? pane.size.width, pane.size.width), height: pane.size.height)
            ZStack(alignment: top ? .top : .bottom) {
                Color.black.opacity(0.25).contentShape(Rectangle())
                    .onTapGesture(coordinateSpace: .local) { point in
                        guard let focus, let box = frames?[focus] else { return }
                        moves[focus] = LayerHUD.centered(box, at: point, in: playSize)
                        refresh += 1
                    }
                if let frames {
                    ForEach(names(buttons: buttons).filter { (focus == nil && $0 != "Top row") || focus == $0 }, id: \.self) { name in
                        if let box = frames[name] { handle(name, box, in: playSize) }
                    }
                    if frames.isEmpty {
                        Text("Join Layer first, then try Move HUD again.")
                            .padding().background(ink.bg, in: RoundedRectangle(cornerRadius: 12))
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                } else {
                    ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                HStack(spacing: 10) {
                    Button("Cancel") { finish(false) }
                    Menu {
                        Button("Groups") { buttons = false; focus = nil; refresh += 1 }
                        Button("Buttons") { buttons = true; focus = nil; refresh += 1 }
                        Section("Select, then tap to place") {
                            ForEach(names(buttons: false), id: \.self) { name in
                                Button(title(name)) { select(name) }
                            }
                            Menu("Individual buttons") {
                                ForEach(names(buttons: true), id: \.self) { name in
                                    Button(name) { select(name) }
                                }
                            }
                        }
                    } label: {
                        Label(focus.map(title) ?? (buttons ? "Buttons" : "Groups"), systemImage: "chevron.down")
                            .lineLimit(1).minimumScaleFactor(0.7)
                    }
                    .accessibilityLabel("Choose HUD controls")
                    Button { top.toggle() } label: {
                        Image(systemName: top ? "arrow.down.to.line" : "arrow.up.to.line")
                            .frame(width: 44, height: 44)
                    }.accessibilityLabel("Move toolbar \(top ? "down" : "up")")
                    Button("Done") { finish(true) }.bold().foregroundStyle(ink.accent)
                }
                .buttonStyle(.plain).padding(.horizontal, 16)
                .background(ink.bg, in: Capsule())
                .overlay(Capsule().strokeBorder(ink.rule))
                .padding(8)
            }
            .onChange(of: pane.size) { _, _ in refresh += 1 }
            .task(id: refresh) {
                // Removing a button from a flex row reflows its neighbours.
                if refresh > 0 { try? await Task.sleep(for: .milliseconds(100)) }
                guard !Task.isCancelled else { return }
                let measured = await input.hudFrames(in: pane.size)
                if !Task.isCancelled {
                    frames = measured.controls
                    playWidth = measured.width
                    if let focus, measured.controls[focus] == nil { self.focus = nil }
                }
            }
        }
        .font(.system(.subheadline, design: .monospaced))
        .foregroundStyle(ink.text)
        .accessibilityAction(.escape) { finish(false) }
    }

    private func handle(_ name: String, _ box: CGRect, in size: CGSize) -> some View {
        let p = moves[name] ?? LayerHUD.position(box, in: size)
        let frame = CGRect(x: (size.width - box.width) * p.x, y: (size.height - box.height) * p.y,
                           width: box.width, height: box.height)
        func move(_ from: CGRect, _ delta: CGSize) {
            moves[name] = LayerHUD.position(from, in: size, by: delta)
        }
        return RoundedRectangle(cornerRadius: 10)
            .fill(ink.accent.opacity(0.12))
            .strokeBorder(ink.accent, lineWidth: 2)
            .frame(width: frame.width, height: frame.height)
            .overlay {
                if !buttons {
                    Text(title(name)).bold().font(.caption.monospaced()).lineLimit(1).minimumScaleFactor(0.6)
                        .padding(.horizontal, 6).padding(.vertical, 3).background(ink.bg, in: Capsule())
                }
            }
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 2, coordinateSpace: .global)
                .onChanged { value in
                    if start?.finger != value.startLocation { start = (value.startLocation, frame) }
                    move(start?.frame ?? frame, value.translation)
                }
                .onEnded { _ in start = nil; refresh += 1 })
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(title(name))
            .accessibilityAction(named: "Move left") { move(frame, CGSize(width: -12, height: 0)) }
            .accessibilityAction(named: "Move right") { move(frame, CGSize(width: 12, height: 0)) }
            .accessibilityAction(named: "Move up") { move(frame, CGSize(width: 0, height: -12)) }
            .accessibilityAction(named: "Move down") { move(frame, CGSize(width: 0, height: 12)) }
            .position(x: frame.midX, y: frame.midY)
    }
}
