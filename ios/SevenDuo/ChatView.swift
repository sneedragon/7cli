import AVKit
import SwiftUI

struct ChatView: View {
    @Environment(\.ink) private var ink
    @Environment(\.openURL) private var openURL
    @Bindable var session: Session
    let edge: StatusEdge?
    @AppStorage("layout") private var preference = Mode.auto
    @AppStorage("chatStyle") private var style = ChatStyle.standard
    @AppStorage("showTimestamps") private var timestamps = true
    @State private var bottom = true
    @State private var lastSeenID: String?
    @State private var openingSearch = false
    @State private var guideChoice: CommandTip?
    @FocusState private var searching: Bool
    @State private var terminalControlsHeight: CGFloat = 57
    @State private var focusedMessage: String?
    @FocusState private var typing: Bool
    @Environment(\.scenePhase) private var phase
    @State private var keyboardTop: CGFloat?
    @State private var clean = false
    @State private var confirmCloseLayer = false
    @State private var editingReplies = false
    @State private var outerSettings = false
    @State private var coverSelection: OuterMode?
    @State private var viewing: Media?
    @State private var photo: ChatPhoto?
    private var sharingPhoto: Bool { photo != nil }
    @State private var mentions: [String] = []
    @State private var mentionChoice: String?
    @State private var hiddenSince: String?
    @State private var alertCount = 0
    @AppStorage("layer.alerts") private var alerts = true
    @AppStorage("layer.replies") private var replies = "gm\nlol\nomw\njoin me"
    @AppStorage("layer.ticker") private var ticker = true
    @AppStorage("layer.pad") private var pad = false
    @AppStorage("layer.vitals") private var vitals = true
    @State private var layerInput = LayerInput()
    @State private var run = LayerRun()
    @AppStorage("layer.controller") private var autoPad = true
    @State private var layerPanel: LayerPanel?
    @AppStorage("layer.miniChat") private var mini = true
    @State private var keypadHidden = false
    @AppStorage("layer.flex") private var layerFlex = false
    @AppStorage("layer.sideShare") private var sideShare: Double?
    @AppStorage("layer.flexShare") private var flexShare: Double?
    @GestureState private var dragging: CGSize = .zero

    var body: some View {
        let needsTimers = phase == .active && (session.layerOpen && ticker || session.outerPage.showsTimers)
        let selection = outerSettings ? coverSelection ?? session.outerSelection : .off
        let needsLayer = phase == .active && session.layerOpen &&
            (session.outerMode.showsLayerHUD || selection.showsLayerHUD)
        let preview = session.outerPage(for: selection)
        let needsPicture = phase == .active && (session.outerPage == .profile || preview == .profile ||
            session.outerPage == .layer || preview == .layer)
        let speakers = phase == .active ? session.outerSpeakers(preview: preview) : []
        GeometryReader { proxy in
            let key = LayerProfile.key(proxy.size, division: proxy.activeFold, flex: layerFlex)
            let profile = Binding(get: { session.layerProfiles[key] ?? LayerProfile() },
                                  set: { session.layerProfiles[key] = $0 })
            stage(proxy, profile: profile, key: key)
                .background {
                    if #available(iOS 27.1, *), OuterMode.supported, session.outerMode != .off,
                       phase == .active, session.handle != nil {
                        OuterTerminal(session: session, divided: proxy.activeFold != nil).allowsHitTesting(false)
                    }
                }
        }
        .alert(item: $session.outerRequest) { choice in
            Alert(title: Text("Show /outer \(choice.rawValue) on the Duo cover?"),
                  message: Text("\(choice.detail) People facing you can see the cover. The rear camera runs without a visible feed while unfolded and active. No recording or uploads. Tap Outer again to stop."),
                  primaryButton: .default(Text("Enable camera and cover")) { session.outerMode = choice },
                  secondaryButton: .cancel())
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillChangeFrameNotification)) { note in
            if let frame = note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect {
                let screen = note.object as? UIScreen
                keyboardTop = frame.isEmpty || (screen?.bounds.intersection(frame).isEmpty == true) ? nil : frame.minY
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in
            keyboardTop = nil
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.userDidTakeScreenshotNotification)) { _ in
            clean = false
        }
        .task(id: clean) {
            guard clean else { return }
            try? await Task.sleep(for: .seconds(15))
            if !Task.isCancelled { clean = false }
        }
        .onChange(of: session.layerOpen, initial: true) { _, open in
            viewing = nil
            clean = false
            layerPanel = nil
            confirmCloseLayer = false
            mentions.removeAll()
            hiddenSince = open ? session.messages.last?.id : nil
            if open { typing = false; searching = false }
        }
        .task(id: needsTimers) {
            if needsTimers { await session.refreshCooldowns() }
        }
        .task(id: needsPicture ? session.handle : nil) {
            guard needsPicture, !session.demo else { return }
            while !Task.isCancelled {
                await session.loadOuterPicture()
                try? await Task.sleep(for: .seconds(120))
            }
        }
        .task(id: Set(speakers)) {
            if !speakers.isEmpty { await session.loadOuterFaces(speakers) }
        }
        .task(id: needsLayer) {
            guard needsLayer else { session.layerSnapshot = nil; return }
            while !Task.isCancelled {
                let fields = await layerInput.readCoverHUD()
                guard !Task.isCancelled, session.layerOpen else { return }
                session.layerSnapshot = LayerSnapshot(fields, elapsed: run.seconds(), previous: session.layerSnapshot)
                try? await Task.sleep(for: .seconds(1))
            }
        }
        .onChange(of: session.messages) { old, current in
            guard session.layerOpen else { return }
            mentions.removeAll { id in
                guard let message = session.visibleMessage(id) else { return true }
                return !session.isMention(message)
            }
            guard let last = old.last?.id else { hiddenSince = current.last?.id; return }
            guard last != current.last?.id else { return }
            let incoming = session.layerMessages(after: last).filter { session.isMention($0) }.map(\.id)
            guard !incoming.isEmpty else { return }
            mentions.append(contentsOf: incoming)
            if alerts && phase == .active { alertCount += 1 }
        }
        .onChange(of: session.muted) { _, _ in mentions.removeAll { session.visibleMessage($0) == nil } }
        .onChange(of: viewing) { old, current in
            if session.layerOpen && old?.isVideo == true && current == nil { layerInput.retryRadio() }
        }
        .sensoryFeedback(.impact(weight: .light), trigger: alertCount)
        .sheet(isPresented: $editingReplies) { ReplyEditor(saved: $replies) }
        .sheet(item: $session.layerTool, onDismiss: {
            if session.layerOpen { layerInput.restoreControllerFocus() }
        }) { tool in
            LayerToolSheet(tool: tool, session: session, input: layerInput)
        }
        .sheet(isPresented: $outerSettings, onDismiss: {
            coverSelection = nil
            if session.layerOpen { layerInput.restoreControllerFocus() }
        }) {
            OuterSettings(session: session, selection: $coverSelection)
        }
        .onChange(of: sharingPhoto) { _, active in
            if session.layerOpen && !active {
                layerInput.restoreControllerFocus()
                layerInput.retryRadio()
            }
            if !active { Task { await session.refresh() } }
        }
        .confirmationDialog("Close Layer 777?", isPresented: $confirmCloseLayer, titleVisibility: .visible) {
            Button("Close Layer 777", role: .destructive) { session.layerOpen = false }
            Button("Keep playing", role: .cancel) {}
        }
    }

    private func stage(_ proxy: GeometryProxy, profile: Binding<LayerProfile>, key: String) -> some View {
        let size = proxy.size
        let config = profile.wrappedValue
        let layout = LayerLayout(size, division: proxy.activeFold, flex: layerFlex,
                                 sideShare: sideShare, flexShare: flexShare, drag: dragging, swapped: config.swapped)
        let bounds = CGRect(origin: .zero, size: size)
        let overlay = config.display == .overlay
        let split = config.display == .split && !layout.chat.isEmpty
        let hidden = session.layerOpen && (clean || (!split && !overlay))
        let chat = session.layerOpen && !hidden
            ? layout.chatFrame(in: size, overlay: overlay, keyboardTop: keyboardTop) : bounds
        let game = split && !clean ? layout.game : bounds
        let hud = Binding(get: { (split ? profile.wrappedValue.splitHUD : profile.wrappedValue.fullHUD) ?? LayerHUD() },
                          set: { if split { profile.wrappedValue.splitHUD = $0 } else { profile.wrappedValue.fullHUD = $0 } })
        let covered = hidden || (layerPanel != nil && overlay)
        return ZStack(alignment: .topLeading) {
            if session.layerOpen, let id = session.client.account?.layerStoreID {
                LayerPane(storeID: id, input: layerInput)
                    .modifier(LayerControls(autoPad: $autoPad, mode: $layerPanel, hud: hud, mini: $mini,
                                            layout: LayerHUD.title(key, split: split), run: run, input: layerInput, session: session))
                    .id(id)
                    .frame(width: game.width, height: game.height)
                    .contentShape(Rectangle())
                    .clipped()
                    .offset(x: game.minX, y: game.minY)
            }
            terminal(profile, key: key, showPad: pad && !(autoPad && run.controller) && !covered && phase == .active && keyboardTop == nil)
                .frame(width: chat.width, height: chat.height)
                .background(ink.bg.opacity(session.layerOpen && overlay ? 0.78 : 1))
                .contentShape(Rectangle())
                .clipped()
                .modifier(ChatDropTarget(enabled: !covered && !session.demo && !sharingPhoto && viewing == nil,
                                         receive: openPhoto))
                .offset(x: chat.minX, y: chat.minY)
                .opacity(covered ? 0 : 1)
                .allowsHitTesting(!covered && viewing == nil)
                .accessibilityHidden(covered || viewing != nil)
                .onChange(of: typing || searching || sharingPhoto, initial: true) { _, editing in
                    layerInput.chatEditing = editing
                    if session.layerOpen && !clean && !editing { layerInput.restoreControllerFocus() }
                }
                .onChange(of: run.controller) { _, connected in
                    if session.layerOpen && connected && viewing == nil { layerInput.restoreControllerFocus() }
                }
                .onChange(of: hidden, initial: true) { _, hide in
                    if hide {
                        photo = nil
                        viewing = nil
                        hiddenSince = session.messages.last?.id
                        if !clean && !typing && !searching { layerInput.restoreControllerFocus() }
                        typing = false
                        searching = false
                    }
                }
            if session.layerOpen {
                if clean {
                    Color.clear.contentShape(Rectangle()).onTapGesture { clean = false }
                        .accessibilityLabel("Restore chat").accessibilityAddTraits(.isButton)
                } else if hidden && layerPanel == nil {
                    let visible = CGSize(width: size.width, height: min(size.height, keyboardTop ?? size.height))
                    let hide = LayerProfile.bubbleCenter(CGPoint(x: 1, y: 1), in: visible, division: proxy.activeFold)
                    let area = keyboardTop == nil ? size : CGSize(width: size.width, height: max(64, hide.y - 24))
                    if mini && phase == .active && keyboardTop == nil {
                        LayerMiniChat(session: session)
                            .frame(maxWidth: max(0, min(340, area.width - 24)), alignment: .leading)
                            .padding(.horizontal, 12)
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: config.bubble.y > 0.5 ? .topLeading : .bottomLeading)
                            .padding(.vertical, min(90, area.height * 0.18))
                            .allowsHitTesting(false)
                    }
                    LayerBubble(profile: profile, size: area, division: proxy.activeFold, unread: session.layerMessages(after: hiddenSince).count,
                                mentions: mentions.count, vitals: vitals, run: run, receive: openPhoto) {
                        layerMenu(profile, key: key)
                    }
                    if keyboardTop != nil {
                        HideKeyboardButton().background(ink.bar, in: Circle())
                            .position(hide)
                    }
                } else if split && !layout.divider.isEmpty && keyboardTop == nil {
                    divider(layout)
                }
            }
            if let viewing, let link = viewing.link {
                ChatViewer(client: session.client, item: viewing, link: link, pane: chat,
                           full: proxy.activeFold == nil ? bounds : chat, edge: edge) {
                    self.viewing = nil
                    if session.layerOpen { layerInput.restoreControllerFocus() }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .coordinateSpace(name: "layerSplit")
    }

    private func divider(_ layout: LayerLayout) -> some View {
        let bar = layout.divider
        let stacked = layout.stacked
        let value = stacked ? $flexShare : $sideShare
        let drag = DragGesture(minimumDistance: 2, coordinateSpace: .named("layerSplit"))
            .updating($dragging) { move, delta, _ in delta = move.translation }
            .onEnded { value.wrappedValue = layout.adjustedShare(by: $0.translation) }
        return ink.bar.frame(width: bar.width, height: bar.height)
            .overlay {
                Capsule().fill(ink.accent)
                    .frame(width: stacked ? 58 : 4, height: stacked ? 4 : 58)
                    .frame(width: bar.width, height: bar.height)
                    .contentShape(Rectangle())
                    .gesture(drag)
                    .onTapGesture(count: 2) { value.wrappedValue = nil }
                    .accessibilityElement()
                    .accessibilityLabel("Layer 777 size")
                    .accessibilityValue(Double(layout.share).formatted(.percent.precision(.fractionLength(0))))
                    .accessibilityAdjustableAction { direction in
                        value.wrappedValue = layout.steppedShare(direction == .increment ? 0.05 : -0.05)
                    }
            }
            .position(x: bar.midX, y: bar.midY)
    }

    private func terminal(_ profile: Binding<LayerProfile>, key: String, showPad: Bool) -> some View {
        GeometryReader { proxy in
            let panes = session.layerOpen
                ? Panels(proxy.size, division: nil, preference: .terminal)
                : proxy.panels(preference: preference)
            let terminal = panes.mode == .terminal
            let matches = session.displayedMessages
            let controls = terminal ? panes.first : panes.second
            ZStack(alignment: .topLeading) {
                VStack(spacing: 0) {
                    Group {
                        if openingSearch || searching || !session.query.isEmpty {
                            searchBar(count: matches.count)
                        } else {
                            toolbar(panes.mode, width: panes.first.width - (edge?.width ?? 0), profile: profile, key: key)
                        }
                    }
                    .padding(edge?.leading == true ? .leading : .trailing, edge?.width ?? 0)
                    .background(ink.bar)
                    history(matches, wide: panes.first.width >= 545, status: terminal ? edge : nil)
                    if terminal { Color.clear.frame(height: terminalControlsHeight) }
                }
                .frame(width: panes.first.width, height: panes.first.height)
                .clipped()
                .offset(x: panes.first.minX, y: panes.first.minY)

                // Keep the same TextField and focus as the keyboard covers a fold.
                VStack(spacing: 0) {
                    if panes.mode == .book && controls.height >= 188 && !sharingPhoto {
                        TitleBar(label: "/who")
                        roster
                        if panes.second.height > 430, let target = session.reply ?? matches.last {
                            VStack(alignment: .leading, spacing: 9) {
                                Text(session.reply == nil ? "latest" : "replying to").foregroundStyle(ink.dim)
                                speaker(target.handle) + Text(": ") + Text(verbatim: target.summary)
                                HStack(spacing: 0) {
                                    ForEach(Reaction.choices, id: \.self) { emoji in
                                        Button(emoji) { Task { await session.react(emoji, to: target) } }
                                            .font(.title2).frame(maxWidth: .infinity, minHeight: 44)
                                    }
                                }
                            }.lineLimit(2).font(.footnote.monospaced()).padding(12).background(ink.bar)
                        }
                    }
                    if let photo, let id = session.client.account?.layerStoreID {
                        if !terminal { Spacer(minLength: 0) }
                        ChatAttachments(storeID: id, photo: photo) { self.photo = nil }
                            .fixedSize(horizontal: false, vertical: true)
                    } else {
                        if session.layerOpen {
                            let playing = showPad && !typing && !searching && controls.height >= 330 && controls.width >= 216
                            if controls.height >= (playing ? 464 : 268) && !typing && !searching { quickBar }
                            if ticker && controls.height >= (playing ? 420 : 244) && !typing { cooldownLine }
                            if playing { LayerPad(input: layerInput) }
                        } else if terminal ? controls.width > 535 && controls.height > 430 : controls.height >= 188 {
                            shortcuts
                        }
                        let hasKeypad = panes.mode == .flex && controls.height > 292 && !typing && !searching
                        composer(hasKeypad: hasKeypad, compact: controls.width < 320)
                        if hasKeypad && !keypadHidden {
                            Keypad(session: session).padding(.horizontal, 7).padding(.vertical, 5)
                        }
                    }
                }
                .frame(width: controls.width)
                .onGeometryChange(for: CGFloat.self) { terminal ? $0.size.height : 0 } action: { height in
                    if height > 0 { terminalControlsHeight = height }
                }
                .frame(height: controls.height, alignment: terminal ? .bottom : .top)
                .clipped()
                .offset(x: controls.minX, y: controls.minY)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(alignment: .bottom) {
                if panes.mode == .terminal && panes.first.maxY == proxy.size.height {
                    ink.bar.frame(height: proxy.safeAreaInsets.bottom)
                        .offset(y: proxy.safeAreaInsets.bottom)
                }
            }
        }
        .fullScreenCover(item: $session.room) { room in Browser(url: room.id).ignoresSafeArea() }
        .fullScreenCover(item: $session.arcade, onDismiss: {
            if session.layerOpen { layerInput.restoreControllerFocus() }
        }) { game in
            ArcadeView(game: game, session: session)
        }
        .sheet(isPresented: $session.showBeetle, onDismiss: {
            if session.layerOpen { layerInput.restoreControllerFocus() }
        }) { BeetleView(session: session) }
        .sheet(isPresented: $session.showTheme) {
            StylePicker(session: session, style: $style, timestamps: $timestamps)
        }
        .fullScreenCover(isPresented: $session.showHelp, onDismiss: {
            // Present the selected screen only after the guide has closed.
            session.helpQuery = ""
            defer { guideChoice = nil }
            guard let tip = guideChoice, session.handle != nil else { return }
            if tip.opens { choose(tip.id) }
            else { session.insertCommand(tip.input); typing = true }
        }) {
            CommandGuide(session: session) { tip in
                guideChoice = tip
                session.showHelp = false
            }
        }
        .sheet(isPresented: $session.showWho) {
            VStack { TitleBar(label: "/who · recent speakers"); roster }
                .padding(.top).background(ink.bg).presentationDetents([.medium, .large])
        }
        .sheet(isPresented: $session.showMentions, onDismiss: {
            defer { mentionChoice = nil }
            guard let id = mentionChoice, session.visibleMessage(id) != nil else { return }
            searching = false
            session.query = ""
            jumpToMention(id)
        }) {
            mentionList
        }
        .confirmationDialog("Sign out of 777 and clear the Layer login on this phone?", isPresented: $session.confirmLogout, titleVisibility: .visible) {
            Button("Sign out", role: .destructive) { Task { await session.logout() } }
        }
    }

    private func toolbar(_ mode: Mode, width: CGFloat, profile: Binding<LayerProfile>, key: String) -> some View {
        let showOuter = OuterMode.supported && width >= (session.layerOpen ? 280 : 310)
        let showSettings = showOuter && width >= (session.layerOpen ? 328 : 358)
        let remaining = width - (showOuter ? 60 : 0) - (showSettings ? 48 : 0)
        let showSearch = !session.layerOpen && remaining >= 320
        return HStack(spacing: 4) {
            if session.layerOpen {
                if !mentions.isEmpty {
                    Button { session.showMentions = true } label: {
                        Text("[@\(mentions.count)]").frame(minWidth: 44, minHeight: 44)
                    }.accessibilityLabel("\(mentions.count) new mentions. Show mentions and replies.")
                } else {
                    Text("/global").bold().foregroundStyle(ink.scheme == .light ? .white : ink.accent)
                }
                Spacer(minLength: 0)
            } else {
                WindowName(title: remaining > 610 ? "7CLI  /  remilia.net" : "7CLI")
                if remaining > 450 { Text("/global").foregroundStyle(ink.scheme == .light ? .white : ink.dim) }
                Spacer(minLength: 0)
                if remaining >= 360 || session.status != nil || session.demo {
                    Text(session.demo ? "[preview]" : (session.status == nil ? "[\(mode.rawValue.lowercased())]" : "[retrying]"))
                        .foregroundStyle(ink.scheme == .light ? .white : (session.demo || session.status != nil ? ink.alert : ink.accent))
                }
                if showSearch {
                    Button { openingSearch = true } label: {
                        Image(systemName: "magnifyingglass").frame(width: 44, height: 44)
                    }.accessibilityLabel("Search loaded chat")
                }
                Button { choose(session.demo ? "/games" : "/play") } label: {
                    Image(systemName: "gamecontroller.fill").foregroundStyle(ink.scheme == .light ? .white : ink.link).frame(width: 44, height: 44)
                }.accessibilityLabel(session.demo ? "Offline games" : "Play Layer 777")
            }
            if showOuter {
                let enabled = session.outerMode != .off
                Button { session.toggleOuter() } label: {
                    Text("Outer").font(.subheadline.monospaced().bold())
                        .frame(width: 56, height: 30)
                        .foregroundStyle(enabled ? ink.bg : ink.scheme == .light ? .white : ink.accent)
                        .background(enabled ? ink.accent : Color.clear, in: .rect(cornerRadius: 6))
                        .frame(height: 44).contentShape(Rectangle())
                }
                .accessibilityLabel("Outer display")
                .accessibilityValue(session.outerMode.rawValue)
                .accessibilityHint(enabled ? "Stop camera and cover" : "Review camera access and enable the cover")
                if showSettings {
                    Button { outerSettings = true } label: {
                        Image(systemName: "gearshape").frame(width: 44, height: 44)
                    }.accessibilityLabel("Outer settings")
                }
            }
            Button { choose("/cd") } label: {
                Image(systemName: "ant.fill").foregroundStyle(ink.scheme == .light ? .white : ink.accent).frame(width: 44, height: 44)
            }
            .accessibilityLabel("BeetleGame")
            .accessibilityHint("Open claims, cooldowns, inventory and BeetleBoy Advance")
            .disabled(session.game.busy)
            if session.layerOpen {
                Button { profile.wrappedValue.display = .bubble } label: {
                    Image(systemName: "xmark").frame(width: 44, height: 44)
                }.accessibilityLabel("Hide chat").accessibilityHint("Keep playing and show the chat bubble")
            }
            Menu {
                if session.layerOpen { layerMenu(profile, key: key) }
                else {
                    if !showOuter { outerShortcut }
                    layerTools
                }
                if !showSearch {
                    Button("Search chat", systemImage: "magnifyingglass") { openingSearch = true }
                }
                Button("Themes & chat style", systemImage: "paintpalette") { session.showTheme = true }
                if !session.layerOpen { outerSettingsButton }
                Button("Command guide", systemImage: "terminal") { session.showHelp = true }
                Button("Mentions and replies", systemImage: "at") { session.showMentions = true }
                Button("Recent speakers", systemImage: "person.2") { session.showWho = true }
                if !session.layerOpen {
                    Picker("Layout", selection: $preference) {
                        ForEach(Mode.allCases, id: \.self) { mode in Text(mode.rawValue).tag(mode) }
                    }.pickerStyle(.menu)
                }
                if session.demo {
                    Button("Exit preview", systemImage: "arrow.left") { Task { await session.logout() } }
                } else {
                    Toggle("Show 7CLI tag on 777", isOn: $session.sharing)
                    Button("Sign out", role: .destructive) { session.confirmLogout = true }
                }
            } label: {
                Image(systemName: "ellipsis").foregroundStyle(ink.scheme == .light ? .white : ink.text).frame(width: 44, height: 44).contentShape(Rectangle())
            }.accessibilityLabel("Commands and layout")
        }
        .lineLimit(1).minimumScaleFactor(0.75)
        .font(.system(.subheadline, design: .monospaced))
        .foregroundStyle(ink.scheme == .light ? .white : ink.text)
        .padding(.leading, 14).padding(.trailing, 3).background { WindowBar() }
    }

    @ViewBuilder private var outerSettingsButton: some View {
        if OuterMode.supported {
            Button("Outer settings", systemImage: "gearshape") { outerSettings = true }
        }
    }

    @ViewBuilder private var outerShortcut: some View {
        if OuterMode.supported {
            Button(session.outerMode == .off ? "Turn on Outer" : "Turn off Outer", systemImage: "rectangle.portrait") {
                session.toggleOuter()
            }
        }
    }

    @ViewBuilder private var layerTools: some View {
        Button("Layer updates", systemImage: "newspaper") { choose("/patches") }
        Button("Live typing", systemImage: "text.bubble") { choose("/typing") }
    }

    @ViewBuilder private func layerMenu(_ profile: Binding<LayerProfile>, key: String) -> some View {
        Section("Layer 777") {
            outerShortcut
            outerSettingsButton
            Button("Retry radio", systemImage: "radio") { layerInput.retryRadio(report: true) }
                .disabled(!layerInput.gamePage)
            layerTools
            Button("Layer controls", systemImage: "slider.horizontal.3") {
                typing = false
                searching = false
                layerPanel = .controls
            }.disabled(!layerInput.gamePage)
            Button("Move HUD", systemImage: "arrow.up.and.down.and.arrow.left.and.right") {
                typing = false
                searching = false
                layerPanel = .move
            }.disabled(!layerInput.gamePage)
            Toggle("Gamepad", systemImage: "gamecontroller", isOn: $pad)
            if key == "open" || key == "flex" {
                Button("Game first · 75%", systemImage: "gamecontroller") {
                    layerFlex = false
                    sideShare = 0.75
                    session.layerProfiles["open", default: LayerProfile()].display = .split
                }
                Button(layerFlex ? "Side by side" : "Flex split", systemImage: "rectangle.split.1x2") {
                    layerFlex.toggle()
                    session.layerProfiles[layerFlex ? "flex" : "open", default: LayerProfile()].display = .split
                }
            }
            if key != "cover" {
                Button("Show split", systemImage: "rectangle.split.2x1") { profile.wrappedValue.display = .split }
            }
            Button("Chat overlay", systemImage: "rectangle.on.rectangle") { profile.wrappedValue.display = .overlay }
            Button("Floating bubble", systemImage: "bubble.left") { profile.wrappedValue.display = .bubble }
            Button("Swap sides", systemImage: "arrow.left.arrow.right") { profile.wrappedValue.swapped.toggle() }
            Button("Screenshot mode", systemImage: "camera") {
                typing = false
                searching = false
                UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
                layerPanel = nil
                clean = true
            }
        }
        Menu("Play settings", systemImage: "slider.horizontal.3") {
            Button("Edit quick replies", systemImage: "pencil") { editingReplies = true }
            Toggle("Mix with alerts", isOn: $layerInput.mixAudio)
            Toggle("Background audio", isOn: $layerInput.backgroundAudio)
            Toggle("Battery & heat", isOn: $vitals)
            Toggle("Mention haptics", isOn: $alerts)
            Toggle("Beetle cooldowns", isOn: $ticker)
            Button("Reset layout", systemImage: "arrow.counterclockwise") {
                profile.wrappedValue = LayerProfile()
                if key == "open" { sideShare = nil }
                if key == "flex" { flexShare = nil }
            }
        }
        Button("Close Layer 777", systemImage: "xmark", role: .destructive) { confirmCloseLayer = true }
    }

    private func send(_ quick: String? = nil) {
        Task {
            await session.submit(quickReply: quick) {
                if session.layerOpen && session.draft.isEmpty { typing = false }
            }
        }
    }

    private var quickBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 4) {
                ForEach(Array(replies.split(separator: "\n").enumerated()), id: \.offset) { _, reply in
                    Button { send(String(reply)) } label: {
                        Text(verbatim: "↵ " + String(reply)).lineLimit(1).padding(.horizontal, 9)
                            .frame(minWidth: 44, minHeight: 44).background(ink.bar)
                    }.disabled(session.working || session.hasParkedDraft)
                    .accessibilityLabel("Send \(reply)")
                }
                Button { editingReplies = true } label: {
                    Image(systemName: "pencil").frame(width: 44, height: 44)
                }.accessibilityLabel("Edit quick replies")
            }.padding(.horizontal, 6)
        }.font(.footnote.monospaced()).foregroundStyle(ink.link)
        .frame(height: 44).background(ink.bg)
    }

    private var cooldownLine: some View {
        TimelineView(.periodic(from: .now, by: 1)) { tick in
            Button { Task { await session.beetle() } } label: {
                Text(session.game.ticker(now: tick.date)).font(.caption.monospaced())
                    .lineLimit(1).minimumScaleFactor(0.8).foregroundStyle(ink.dim)
                    .frame(maxWidth: .infinity, minHeight: 24).background(ink.bg)
            }.accessibilityHint("Open BeetleGame")
        }
    }

    private func searchBar(count: Int) -> some View {
        HStack(spacing: 8) {
            if searching { HideKeyboardButton() } else { Text("/find").foregroundStyle(ink.accent) }
            TextField("text or ~user", text: $session.query)
                .autocorrectionDisabled().textInputAutocapitalization(.never)
                .focused($searching).submitLabel(.search)
                .onSubmit { searching = false }
                .onAppear {
                    if openingSearch { searching = true; openingSearch = false }
                }
            Text("\(count)").foregroundStyle(ink.dim).accessibilityLabel("\(count) matches")
            Button { searching = false; session.query = "" } label: {
                Image(systemName: "xmark").frame(width: 44, height: 44)
            }.accessibilityLabel("Close search")
        }
        .font(.system(.subheadline, design: .monospaced))
        .padding(.leading, 14).padding(.trailing, 3)
    }

    private var mentionList: some View {
        let messages = session.recentMentions
        return VStack(spacing: 0) {
            HStack {
                Text("/mentions").bold()
                Spacer()
                Button("[close]") { session.showMentions = false }.frame(minHeight: 44)
            }.padding(.horizontal).background(ink.bar)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    if messages.isEmpty {
                        Text("No mentions or replies in loaded chat.").foregroundStyle(ink.dim).padding()
                    }
                    ForEach(messages) { message in
                        Button {
                            mentionChoice = message.id
                            session.showMentions = false
                        } label: {
                            VStack(alignment: .leading, spacing: 5) {
                                HStack {
                                    speaker(message.handle).bold()
                                    Spacer()
                                    Text(timestamp(message)).font(.caption).foregroundStyle(ink.dim)
                                }
                                Text(verbatim: message.summary).fixedSize(horizontal: false, vertical: true)
                            }
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                            .padding(12).contentShape(Rectangle())
                        }.buttonStyle(.plain).accessibilityHint("Show in chat")
                        Divider()
                    }
                    if session.cursor != nil {
                        Button("Load older chat") { Task { await session.refresh(older: true) } }
                            .frame(minHeight: 44).padding(.horizontal)
                    }
                }
            }
        }
        .font(.system(.subheadline, design: .monospaced)).foregroundStyle(ink.text)
        .padding(.top).background(ink.bg).presentationDetents([.medium, .large])
        .onAppear { mentions.removeAll() }
    }

    private func history(_ filtered: [Message], wide: Bool, status: StatusEdge?) -> some View {
        ScrollViewReader { scroll in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    if session.cursor != nil {
                        Button(session.query.isEmpty ? "↑ /older" : "↑ Search older") { Task { await session.refresh(older: true) } }.padding(12)
                    }
                    if filtered.isEmpty {
                        Text(session.query.isEmpty ? "waiting for chat…" : "no matches in loaded chat")
                            .foregroundStyle(ink.dim).padding()
                    }
                    ForEach(filtered) { message in
                        row(message, wide: wide, status: status)
                            .id(message.id)
                    }
                    Color.clear.frame(height: 4).id("end")
                }.padding(.vertical, 8)
            }
            .overlay(alignment: .top) {
                LinearGradient(colors: [ink.bg, ink.bg.opacity(0)], startPoint: .top, endPoint: .bottom)
                    .frame(height: 9).allowsHitTesting(false)
            }
            .defaultScrollAnchor(.bottom, for: .initialOffset)
            .defaultScrollAnchor(.bottom, for: .alignment)
            .onScrollGeometryChange(for: Bool.self) { geometry in
                geometry.visibleRect.maxY >= geometry.contentSize.height - 12
            } action: { _, atEnd in
                if bottom && !atEnd { lastSeenID = session.messages.last?.id }
                bottom = atEnd
            }
            .onScrollGeometryChange(for: CGSize.self) { $0.containerSize } action: { _, _ in
                if bottom && focusedMessage == nil { scroll.scrollTo("end", anchor: .bottom) }
            }
            .onChange(of: filtered.last?.id) { old, _ in
                if focusedMessage == nil && (bottom || old == nil) { scroll.scrollTo("end", anchor: .bottom) }
            }
            .task(id: focusedMessage) {
                guard let id = focusedMessage else { return }
                scroll.scrollTo(id, anchor: .center)
                try? await Task.sleep(for: .seconds(1.5))
                if !Task.isCancelled { focusedMessage = nil }
            }
            .overlay(alignment: .bottomTrailing) {
                if !bottom {
                    let count = Message.newCount(in: filtered, after: lastSeenID)
                    HStack(spacing: 4) {
                        if let id = session.nextMention(in: filtered.suffix(count)) {
                            Button { jumpToMention(id) } label: {
                                Text("@").bold().frame(width: 44, height: 44).background(ink.bar)
                            }.accessibilityLabel("Jump to next mention or reply")
                        }
                        Button { scroll.scrollTo("end", anchor: .bottom) } label: {
                            Text(count > 0 ? "↓ \(count) new" : "↓ latest")
                                .padding(.horizontal, 10).frame(minHeight: 44).background(ink.bar)
                        }
                    }.font(.system(.footnote, design: .monospaced)).padding(6)
                }
            }
            .scrollDismissesKeyboard(.interactively)
        }
    }

    private func jumpToMention(_ id: String) {
        mentions.removeAll { $0 == id }
        if let lastSeenID, Message.ordered(lastSeenID, id) { self.lastSeenID = id }
        focusedMessage = id
    }

    private func reveal(_ id: String) {
        searching = false
        session.query = ""
        focusedMessage = id
    }

    private func speaker(_ handle: String, badges: Bool = true) -> Text {
        let own = handle == session.handle
        var prefix = Text("")
        for tag in session.activity(handle).prefix(badges ? 2 : 0) {
            if let name = tag.tag {
                prefix = prefix + Text("[\(String(name.prefix(8)))] ").foregroundColor(ink.scheme == .light ? ink.link : Color(hex: tag.colour ?? "64df83"))
            }
        }
        return prefix + Text("~\(handle)").foregroundColor(own ? ink.accent : ink.name(handle))
    }

    private func row(_ message: Message, wide: Bool, status: StatusEdge?) -> some View {
        let parent = message.reply.flatMap { session.visibleMessage($0) }
        let compact = session.layerOpen && !wide
        return HStack(alignment: .top, spacing: 9) {
            if timestamps && !compact && status == nil && (wide || message.date != nil) {
                Text(timestamp(message)).font(.system(.caption, design: .monospaced))
                    .foregroundStyle(ink.dim).padding(.top, 2)
            }
            VStack(alignment: .leading, spacing: 4) {
                Group {
                    speaker(message.handle).bold() + Text(": ") + Text(message.line)
                }
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
                .onTapGesture { session.reply = message }
                .simultaneousGesture(DragGesture(minimumDistance: 24).onEnded { move in
                    guard Message.isReplySwipe(move.translation) else { return }
                    session.reply = message
                    searching = false
                    typing = true
                })
                if let id = message.reply {
                    Button(parent.map { "↩ ~\($0.handle)  \($0.summary)" } ?? "↩ #\(id)") {
                        reveal(id)
                    }.disabled(parent == nil).lineLimit(1).foregroundStyle(ink.dim).font(.caption.monospaced())
                }
                ForEach(message.media.indices, id: \.self) { index in
                    let item = message.media[index]
                    if let link = item.link {
                        ChatAttachment(client: session.client, item: item, link: link, compact: compact) {
                            typing = false
                            searching = false
                            layerInput.release()
                            viewing = item
                        }.id(item.preview)
                    }
                }
                if !message.reactions.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 9) {
                            ForEach(message.reactions, id: \.emoji) { reaction in
                                Button("\(reaction.emoji) \(reaction.count)") {
                                    Task { await session.react(reaction.emoji, to: message) }
                                }
                                .font(.footnote.monospaced()).padding(.vertical, 5).padding(.horizontal, 6)
                                .foregroundStyle(session.reacted(reaction.emoji, to: message) ? ink.accent : ink.text)
                                .background(ink.bar)
                            }
                        }
                    }.fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 13)
        .padding(status?.leading == true ? .leading : .trailing, status?.width ?? 0)
        .overlay(alignment: status?.leading == true ? .topLeading : .topTrailing) {
            if timestamps, let status {
                Text(timestamp(message)).font(.system(.caption, design: .monospaced))
                    .foregroundStyle(ink.dim).lineLimit(1).minimumScaleFactor(0.7)
                    .frame(width: status.width).padding(.top, 2)
                    .visualEffect { view, geometry in
                        view.opacity(geometry.frame(in: .named("terminal")).minY < status.bottom ? 0 : 1)
                    }
            }
        }
        .padding(.vertical, compact ? 4 : style.spacing(wide: wide))
        .font(compact && style == .standard ? ChatStyle.compact.font : style.font)
        .background(focusedMessage == message.id ? ink.accent.opacity(0.18) : session.reply?.id == message.id ? ink.bar : Color.clear)
        .contentShape(Rectangle())
        .contextMenu {
            if status != nil || (compact && timestamps) { Text(timestamp(message)) }
            if !session.query.isEmpty {
                Button("Show in chat", systemImage: "text.alignleft") { reveal(message.id) }
            }
            ForEach(session.activity(message.handle), id: \.self) { game in
                invite(game, for: message.handle, compact: false)
            }
            Button("Reply", systemImage: "arrowshape.turn.up.left") { session.reply = message }
            if message.handle != session.handle?.lowercased() {
                Button("Mute ~\(message.handle)", systemImage: "speaker.slash") { session.setMuted(message.handle, true) }
            }
            Button("Trophy shelf", systemImage: "trophy") { session.showShelf(message.handle) }
            Button("Copy", systemImage: "doc.on.doc") {
                UIPasteboard.general.string = message.text.isEmpty ? message.media.first?.link?.absoluteString : message.text
            }
            ForEach(Reaction.choices, id: \.self) { emoji in
                Button(emoji) { Task { await session.react(emoji, to: message) } }
            }
        }
    }

    private func timestamp(_ message: Message) -> String {
        if let date = message.date {
            return date.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute())
        }
        return session.demo ? "10:\(40 + (Int(message.id) ?? 0) / 3)" : "--:--"
    }

    @discardableResult private func openPhoto(_ drop: [NSItemProvider] = []) -> Bool {
        guard !session.demo, !sharingPhoto else { return false }
        do {
            try session.client.prepareLayer()
            typing = false
            searching = false
            photo = ChatPhoto(drop: drop)
            return true
        } catch {
            session.error = error.localizedDescription
            return false
        }
    }

    private func composer(hasKeypad: Bool, compact: Bool) -> some View {
        VStack(spacing: 0) {
            Rectangle().fill(ink.rule).frame(height: 1)
            if let warning = session.error ?? session.status {
                Button {
                    if session.error != nil { session.error = nil } else { Task { await session.refresh() } }
                } label: {
                    Text(warning + (session.error == nil ? " ↻" : " ×"))
                        .foregroundStyle(ink.alert).font(.footnote.monospaced()).lineLimit(2).padding(7)
                }
            }
            if session.hasParkedDraft {
                Button("↩ Return to draft") { session.draft = "" }
                    .font(.footnote.monospaced()).padding(7).disabled(session.working)
            } else if let target = session.reply {
                Button("↩ ~\(target.handle)  \(target.summary)  ×") { session.reply = nil }
                    .lineLimit(1).font(.footnote.monospaced()).padding(7)
            }
            HStack(spacing: compact ? 0 : 4) {
                Button { session.showHelp = true } label: {
                    Text(session.layerOpen || compact ? ">" : "~\(session.handle ?? "")>").bold().foregroundStyle(ink.accent)
                        .lineLimit(1).truncationMode(.middle).frame(minHeight: 44)
                }.accessibilityLabel("Show slash commands")
                TextField("message or /help", text: $session.draft, prompt: Text(session.layerOpen ? "message" : "message or /help").foregroundColor(ink.dim))
                    .frame(minWidth: compact ? 52 : 74, maxWidth: .infinity)
                    .autocorrectionDisabled().textInputAutocapitalization(.never).focused($typing)
                    .submitLabel(.send).onSubmit { typing = true; send() }
                if !session.demo {
                    Button { openPhoto() } label: {
                        Image(systemName: "photo.badge.plus").foregroundStyle(ink.accent)
                            .frame(width: 44, height: 44)
                    }.accessibilityLabel("Attach photo or sticker in Global Chat")
                }
                if typing || (keyboardTop != nil && !searching) {
                    HideKeyboardButton()
                } else if hasKeypad {
                    Button { keypadHidden.toggle() } label: {
                        Image(systemName: keypadHidden ? "keyboard" : "keyboard.chevron.compact.down")
                            .frame(width: 44, height: 44)
                    }.accessibilityLabel(keypadHidden ? "Show keypad" : "Hide keypad")
                }
                Button { send() } label: {
                    Image(systemName: session.working ? "ellipsis" : "return")
                        .font(.headline.bold()).foregroundStyle(ink.bg)
                        .frame(width: 44, height: 40).background(ink.accent)
                }.accessibilityLabel("Send").disabled(session.working)
            }.padding(.leading, 13).padding(.trailing, 8).padding(.vertical, 6)
        }.background(ink.bar)
    }

    private var shortcuts: some View {
        let commands = (session.demo ? ["/games", "/r"] : ["/play", "/r", "/games", "/bba", "/patches", "/typing"])
            + ["/help", "/mentions", "/react", "/cd", "/daily", "/draw", "/who", "/find", "/roll", "/flip", "/older", "/claim", "/hunt", "/ubc", "/junk", "/trophy", "/theme"]
        return ViewThatFits(in: .horizontal) {
            shortcutRow(commands, count: 8)
            shortcutRow(commands, count: 4)
            shortcutRow(commands, count: 2)
            shortcutRow(commands, count: 0)
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 9).padding(.vertical, 6)
        .font(.system(.subheadline, design: .monospaced))
    }

    private func shortcutRow(_ keys: [String], count: Int) -> some View {
        HStack(spacing: 8) {
            ForEach(keys.prefix(count), id: \.self) { cmd in
                Button { choose(cmd) } label: {
                    Text(cmd).foregroundStyle(ink.scheme == .light ? ink.accent : ink.link)
                        .padding(.horizontal, 11).frame(minHeight: 44).background(ink.bar)
                        .overlay(Rectangle().strokeBorder(ink.scheme == .light ? ink.rule : .clear))
                }
            }
            if count < keys.count {
                Menu {
                    ForEach(keys.dropFirst(count), id: \.self) { cmd in
                        Button(cmd) { choose(cmd) }
                    }
                } label: {
                    Image(systemName: "ellipsis").frame(width: 44, height: 44).background(ink.bar)
                        .overlay(Rectangle().strokeBorder(ink.scheme == .light ? ink.rule : .clear))
                }.accessibilityLabel("More shortcuts")
            }
        }.fixedSize(horizontal: true, vertical: false)
    }

    private func choose(_ command: String) {
        session.showHelp = false
        switch command {
        case "/patches", "/typing":
            typing = false
            searching = false
            session.layerTool = LayerTool(rawValue: command)
        case "/play", "/games", "/glow", "/daily", "/draw", "/layer", "/bba":
            typing = false
            if let game = Arcade(command: command) { session.openGame(game) }
        case "/find":
            if session.query.isEmpty { openingSearch = true } else { searching = true }
        case "/cd", "/inventory": Task { await session.beetle() }
        case "/theme": session.showTheme = true
        case "/who", "/muted": session.showWho = true
        case "/mentions": session.showMentions = true
        case "/help": session.showHelp = true
        case "/older": Task { await session.refresh(older: true) }
        case "/logout": session.confirmLogout = true
        default:
            session.insertCommand(command)
        }
    }

    @ViewBuilder private func invite(_ game: Tag, for handle: String, compact: Bool) -> some View {
        if let url = game.joinURL {
            let title = "Join \(game.tag ?? url.host ?? "game")"
            Button {
                guard session.activity(handle).contains(where: { $0.joinURL == url }) else {
                    session.error = "Invite expired. Pull down in /who to refresh."
                    return
                }
                openURL(url)
            } label: {
                Text(verbatim: compact ? "[join]" : title)
                    .frame(minWidth: 44, minHeight: 44).foregroundStyle(ink.link)
            }
            .accessibilityLabel("\(title) with \(handle)")
            .accessibilityHint("Opens \(url.host ?? "the game")")
        }
    }

    private var roster: some View {
        TimelineView(.periodic(from: .now, by: 30)) { tick in
            roster(at: tick.date)
        }
    }

    private func roster(at now: Date) -> some View {
        let speakers = session.roster(at: now)
        return ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(session.muted.sorted(), id: \.self) { handle in
                    Button("Unmute ~\(handle)") { session.setMuted(handle, false) }
                        .frame(minHeight: 44).foregroundStyle(ink.dim)
                }
                ForEach(speakers, id: \.self) { handle in
                    Button {
                        session.reply = session.messages.last { $0.handle == handle }
                        session.showWho = false
                    } label: {
                        HStack {
                            speaker(handle, badges: false).bold()
                            Spacer()
                            Image(systemName: "arrowshape.turn.up.left").foregroundStyle(ink.dim)
                        }.frame(minHeight: 44).contentShape(Rectangle())
                    }.accessibilityLabel("Reply to \(handle)")
                    ForEach(session.activity(handle, at: now), id: \.self) { game in
                        HStack(spacing: 6) {
                            VStack(alignment: .leading, spacing: 3) {
                                let badge = String((game.tag ?? game.joinURL?.host ?? "777").prefix(16))
                                let colour = ink.scheme == .light ? ink.link : Color(hex: game.colour ?? "64df83")
                                (Text(verbatim: "[\(badge)]").foregroundColor(colour)
                                 + Text(verbatim: " " + (game.doing ?? "")))
                                    .lineLimit(2)
                                let details = game.details(at: now)
                                if !details.isEmpty {
                                    Text(verbatim: details).foregroundStyle(ink.dim)
                                }
                            }.frame(maxWidth: .infinity, alignment: .leading)
                            invite(game, for: handle, compact: true).fixedSize()
                        }.font(.footnote.monospaced()).padding(.bottom, 6)
                    }
                    Divider()
                }
            }.font(.system(.subheadline, design: .monospaced)).padding(.horizontal, 14)
        }
        .refreshable { await session.refreshTags() }
    }
}

private struct ChatAttachment: View {
    @Environment(\.ink) private var ink
    let client: Client
    let item: Media
    let link: URL
    let compact: Bool
    let open: () -> Void
    @State private var image: CGImage?

    var body: some View {
        Button(action: open) {
            if let image {
                Image(decorative: image, scale: 1).resizable().scaledToFit()
                    .clipShape(RoundedRectangle(cornerRadius: 6))
                    .overlay {
                        if item.isVideo {
                            Image(systemName: "play.circle.fill").font(.title).foregroundStyle(.white, .black.opacity(0.7))
                        }
                    }
            } else {
                Label(link.host() ?? "", systemImage: item.isVideo ? "play.circle" : "photo")
                    .lineLimit(1).truncationMode(.middle).foregroundStyle(ink.link).frame(minHeight: 44)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Open \(item.label) from \(link.host() ?? "")")
        .frame(maxWidth: 160, alignment: .leading)
        .frame(height: item.preview == nil ? nil : compact ? 88 : 116, alignment: .leading)
        .task {
            if image == nil { image = try? await client.chatImage(item) }
        }
    }
}

private struct ChatViewer: View {
    @Environment(\.ink) private var ink
    @Environment(\.scenePhase) private var phase
    let client: Client
    let item: Media
    let link: URL
    let pane: CGRect
    let full: CGRect
    let edge: StatusEdge?
    let close: () -> Void
    @State private var expanded = false
    @State private var player: AVPlayer?
    @State private var image: CGImage?
    @State private var failed = false
    @State private var zoom: CGFloat = 1
    @GestureState private var pinch: CGFloat = 1

    var body: some View {
        let rect = expanded ? full : pane
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                Text(item.label).foregroundStyle(ink.accent)
                Spacer()
                if pane != full {
                    Button { expanded.toggle() } label: {
                        Image(systemName: expanded ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right")
                            .frame(width: 44, height: 44)
                    }.accessibilityLabel(expanded ? "Return to chat pane" : "Expand media")
                }
                Button(action: close) {
                    Image(systemName: "xmark").frame(width: 44, height: 44)
                }.accessibilityLabel("Close media")
            }
            .font(.subheadline.monospaced().bold()).padding(.leading, 12)
            .padding(edge?.leading == true ? .leading : .trailing, edge?.width ?? 0)
            .background(ink.bar)
            ZStack {
                Color.black
                if failed {
                    VStack(spacing: 12) {
                        Text("Media unavailable").foregroundStyle(.white)
                        Link("Open in browser ↗", destination: link).foregroundStyle(.cyan)
                    }.font(.footnote.monospaced())
                } else if let player, let video = player.currentItem {
                    VideoPlayer(player: player)
                        .onReceive(video.publisher(for: \.status)) { if $0 == .failed { failed = true } }
                } else if let image {
                    GeometryReader { area in
                        let scale = min(5, max(1, zoom * pinch))
                        ScrollView([.horizontal, .vertical]) {
                            Image(decorative: image, scale: 1).resizable().scaledToFit()
                                .frame(width: area.size.width * scale, height: area.size.height * scale)
                                .accessibilityLabel("Chat photo")
                        }
                        .defaultScrollAnchor(.center).scrollIndicators(.hidden)
                        .onTapGesture(count: 2) { zoom = zoom == 1 ? 2 : 1 }
                        .simultaneousGesture(MagnifyGesture()
                            .updating($pinch) { value, state, _ in state = value.magnification }
                            .onEnded { zoom = min(5, max(1, zoom * $0.magnification)) })
                    }
                } else {
                    ProgressView().tint(.white)
                }
            }
        }
        .frame(width: rect.width, height: rect.height).contentShape(Rectangle()).clipped()
        .offset(x: rect.minX, y: rect.minY)
        .accessibilityAction(.escape, close)
        .task {
            if item.isVideo {
                do {
                    let source = try await client.videoSource(item)
                    let video = AVPlayer(url: source)
                    player = video
                    video.play()
                } catch { failed = true }
            } else {
                image = try? await client.chatImage(item, original: true)
                failed = image == nil
            }
        }
        .onChange(of: phase) { _, next in if next == .background { player?.pause() } }
        .onDisappear {
            player?.pause()
            if let source = (player?.currentItem?.asset as? AVURLAsset)?.url, source.isFileURL {
                try? FileManager.default.removeItem(at: source)
            }
            player = nil
        }
    }
}

struct CommandGuide: View {
    @Environment(\.ink) private var ink
    @Bindable var session: Session
    let choose: (CommandTip) -> Void
    @State private var selection: String?
    @FocusState private var searching: Bool

    var body: some View {
        let groups = CommandTip.matching(session.helpQuery)
        return VStack(spacing: 0) {
            HStack {
                WindowName(title: "7CLI  /  Command guide")
                Spacer()
                Button { session.showHelp = false } label: {
                    Text("[close]").frame(minHeight: 46).foregroundStyle(ink.scheme == .light ? .white : ink.link)
                }.accessibilityLabel("Close guide")
            }.padding(.horizontal).background { WindowBar() }
            HStack {
                Image(systemName: "magnifyingglass").foregroundStyle(ink.dim)
                TextField("Search commands or games", text: $session.helpQuery, prompt: Text("Search commands or games").foregroundColor(ink.dim))
                    .autocorrectionDisabled().textInputAutocapitalization(.never).submitLabel(.search).focused($searching)
                if searching { HideKeyboardButton() }
                if !session.helpQuery.isEmpty {
                    Button { session.helpQuery = "" } label: {
                        Image(systemName: "xmark.circle.fill").frame(width: 44, height: 44)
                    }.accessibilityLabel("Clear guide search")
                }
            }
            .padding(.leading, 12).frame(minHeight: 44)
            .background(ink.scheme == .light ? .white : ink.bg)
            .overlay(Rectangle().strokeBorder(ink.rule).allowsHitTesting(false))
            .padding(.horizontal, 12).padding(.vertical, 8).background(ink.bar)
            GeometryReader { proxy in
                let wide = proxy.size.width >= 540
                let current = groups.flatMap(\.tips).first { $0.id == selection } ?? groups.first?.tips.first
                if wide, let current {
                    HStack(spacing: 0) {
                        list(groups, selected: current.id)
                            .frame(width: min(290, proxy.size.width * 0.4)).background(ink.bar)
                        Rectangle().fill(ink.rule).frame(width: 1)
                        ScrollView {
                            VStack(alignment: .leading, spacing: 18) {
                                Text(current.id).font(.title.monospaced().bold()).foregroundStyle(ink.accent)
                                Rectangle().fill(ink.rule).frame(height: 1)
                                Text(current.detail)
                                if current.id == "/flip" || current.id == "/roll" {
                                    CommandPreview(input: current.input)
                                } else if !current.example.isEmpty {
                                    Text(current.example).foregroundStyle(ink.palette[2])
                                        .padding(12).frame(maxWidth: .infinity, alignment: .leading)
                                        .background(ink.bar)
                                }
                                Button { choose(current) } label: {
                                    Text(current.opens ? "Open " + current.id + " ↗" : "Insert " + current.input).bold()
                                        .frame(maxWidth: .infinity, minHeight: 48)
                                        .foregroundStyle(ink.bg).background(ink.accent)
                                }.disabled(session.working)
                                if !current.opens {
                                    Text("Edit in the prompt before you press Send.")
                                        .font(.footnote.monospaced()).foregroundStyle(ink.dim)
                                }
                            }.padding(22).frame(maxWidth: 550, alignment: .leading)
                        }.id(current.id).frame(maxWidth: .infinity)
                    }
                } else {
                    VStack(spacing: 0) {
                        list(groups, selected: nil)
                        Text("Insert fills your prompt. Press Send to run it.")
                            .font(.footnote.monospaced()).foregroundStyle(ink.dim)
                            .padding(12).frame(maxWidth: .infinity).background(ink.bar)
                    }
                }
            }
        }
        .font(.subheadline.monospaced()).foregroundStyle(ink.text)
        .background(ink.bg.ignoresSafeArea()).tint(ink.accent)
    }

    private func list(_ groups: [CommandTip.Section], selected: String?) -> some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                if groups.isEmpty {
                    Text("No matches. Try coin, games or cooldowns.").padding(.vertical)
                    Button("Show all commands") { session.helpQuery = "" }.frame(minHeight: 44)
                }
                ForEach(groups, id: \.title) { group in
                    Text(group.title)
                        .font(ink.scheme == .light ? .custom("TimesNewRomanPSMT", size: 19, relativeTo: .headline) : .headline.monospaced())
                        .tracking(1).foregroundStyle(ink.text).padding(.top, 16).padding(.bottom, 7)
                    ForEach(group.tips) { tip in
                        Button {
                            if selected == nil { choose(tip) }
                            else { selection = tip.id; searching = false }
                        } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                HStack {
                                    Text(tip.id).bold().foregroundStyle(selected == tip.id ? ink.bg : ink.accent)
                                    Spacer()
                                    if selected == nil {
                                        Text(tip.opens ? "Open ↗" : "Insert").font(.footnote).foregroundStyle(ink.link)
                                    } else if selected == tip.id {
                                        Text("›").foregroundStyle(ink.bg)
                                    }
                                }
                                if selected == nil {
                                    Text(tip.detail).foregroundStyle(ink.text)
                                    if !tip.example.isEmpty {
                                        Text(tip.example).font(.footnote.monospaced()).foregroundStyle(ink.palette[2])
                                    }
                                }
                            }.multilineTextAlignment(.leading).padding(.vertical, 13)
                                .padding(.horizontal, selected == nil ? 0 : 8)
                                .background(selected == tip.id ? ink.accent : .clear).contentShape(Rectangle())
                        }.buttonStyle(.plain).disabled(session.working)
                            .accessibilityAddTraits(selected == tip.id ? .isSelected : [])
                        Rectangle().fill(ink.rule).frame(height: 1)
                    }
                }
                Credits().frame(maxWidth: .infinity).padding(.vertical, 24)
            }.padding(.horizontal)
        }.scrollDismissesKeyboard(.immediately).id(session.helpQuery)
    }
}

private struct CommandPreview: View {
    @Environment(\.ink) private var ink
    let input: String
    @State private var result = ""

    var body: some View {
        let terminal = ink.scheme == .light ? TerminalTheme.classic.ink : ink
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("~you> ").foregroundStyle(terminal.accent).bold() + Text(input).foregroundStyle(terminal.text)
                Spacer()
                Text("[local]").foregroundStyle(terminal.dim).font(.caption.monospaced())
            }
            .padding([.horizontal, .top], 14)
            Text(result.isEmpty ? "▉" : result).foregroundStyle(terminal.palette[2])
                .padding(.horizontal, 14).padding(.vertical, 12)
                .accessibilityLabel(result.isEmpty ? "Ready to preview" : result)
            Button {
                result = (try? outgoingText(input)) ?? ""
            } label: {
                Label(input == "/flip" ? "Flip a coin" : "Roll a die", systemImage: "arrow.clockwise")
                    .frame(maxWidth: .infinity, minHeight: 44).foregroundStyle(terminal.link)
                    .background(terminal.rule)
            }
        }.background(terminal.bar)
        Text("Private preview. Sending runs it again.").font(.footnote.monospaced()).foregroundStyle(ink.dim)
    }
}

private struct LayerPad: View {
    @Environment(\.ink) private var ink
    let input: LayerInput
    @GestureState private var moving = false
    @GestureState private var usingTool = false

    private func steer(_ keys: Set<LayerKey>) {
        let previous = input.held.subtracting([.use])
        for key in previous.subtracting(keys) { input.press(key, false) }
        for key in keys.subtracting(previous) { input.press(key, true) }
    }

    private func arrow(_ key: LayerKey, _ symbol: String) -> some View {
        Image(systemName: symbol).frame(width: 44, height: 44)
            .foregroundStyle(input.held.contains(key) ? ink.bg : ink.accent)
            .background(input.held.contains(key) ? ink.accent : ink.bg)
            .accessibilityAddTraits(.isButton)
            .accessibilityLabel(String(key.rawValue.dropFirst(5)))
            .accessibilityAction { input.tap(key) }
    }

    var body: some View {
        HStack(spacing: 8) {
            ZStack {
                arrow(.left, "arrow.left").offset(x: -44)
                arrow(.right, "arrow.right").offset(x: 44)
                arrow(.up, "arrow.up").offset(y: -44)
                arrow(.down, "arrow.down").offset(y: 44)
                Circle().fill(ink.dim).frame(width: 8, height: 8).accessibilityHidden(true)
            }
            .frame(width: 132, height: 132).contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0)
                .updating($moving) { _, held, _ in held = true }
                .onChanged { touch in
                    steer(LayerKey.directions(at: CGSize(width: touch.location.x - 66, height: touch.location.y - 66)))
                }
                .onEnded { _ in steer([]) })
            .onChange(of: moving) { _, active in if !active { steer([]) } }
            VStack(spacing: 0) {
                Text("[use]").bold().frame(maxWidth: .infinity, minHeight: 44)
                    .foregroundStyle(usingTool ? ink.bg : ink.accent)
                    .background(usingTool ? ink.accent : ink.bg)
                    .contentShape(Rectangle())
                    .gesture(DragGesture(minimumDistance: 0)
                        .updating($usingTool) { _, held, _ in held = true }
                        .onChanged { _ in input.press(.use, true) }
                        .onEnded { _ in input.press(.use, false) })
                    .onChange(of: usingTool) { _, active in if !active { input.press(.use, false) } }
                    .accessibilityAddTraits(.isButton).accessibilityLabel("Use")
                    .accessibilityAction { input.tap(.use) }
                Button { input.tap(.bag) } label: { Text("[bag]").frame(maxWidth: .infinity, minHeight: 44) }
                Button { input.tap(.map) } label: { Text("[map]").frame(maxWidth: .infinity, minHeight: 44) }
            }.frame(maxWidth: 112).foregroundStyle(ink.link)
        }
        .font(.system(.subheadline, design: .monospaced)).lineLimit(1).minimumScaleFactor(0.75)
        .padding(6).frame(maxWidth: .infinity).background(ink.bar)
        .onDisappear { input.release() }
    }
}

private struct ReplyEditor: View {
    @Binding var saved: String
    @Environment(\.dismiss) private var dismiss
    @State private var draft = ""

    var body: some View {
        let lines = draft.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        let valid = lines.count <= 8 && lines.allSatisfy { $0.count <= 60 && !$0.hasPrefix("/") }
        NavigationStack {
            Form {
                Section {
                    TextEditor(text: $draft).font(.body.monospaced()).frame(minHeight: 170)
                        .autocorrectionDisabled().textInputAutocapitalization(.never)
                } footer: {
                    Text("One per line, up to 8 replies of 60 characters each. No slash commands. Tapping a button sends it immediately to global chat.")
                        .foregroundStyle(valid ? Color.secondary : Color.red)
                }
            }
            .navigationTitle("Quick replies").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { saved = lines.joined(separator: "\n"); dismiss() }.disabled(!valid)
                }
            }
        }.onAppear { draft = saved }
    }
}

private struct LayerBubble<Actions: View>: View {
    @Environment(\.ink) private var ink
    @Binding var profile: LayerProfile
    let size: CGSize
    let division: CGRect?
    let unread: Int
    let mentions: Int
    let vitals: Bool
    let run: LayerRun
    let receive: ([NSItemProvider]) -> Bool
    @ViewBuilder let actions: () -> Actions
    @GestureState private var drag = CGSize.zero

    var body: some View {
        var moving = profile
        moving.moveBubble(by: drag, in: size)
        let shape = RoundedRectangle(cornerRadius: vitals ? 15 : 23, style: .continuous)
        return Button { profile.display = .overlay } label: {
            VStack(spacing: 2) {
                HStack(spacing: 4) {
                    Image(systemName: "bubble.left.fill")
                    Text(unread > 99 ? "99+" : "\(unread)")
                    if mentions > 0 { Text("@\(min(99, mentions))").bold().foregroundStyle(ink.alert) }
                }
                .font(.caption.monospaced()).foregroundStyle(ink.accent)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Show chat, \(unread) unread, \(mentions) mentions")
                if vitals { run.readout }
            }
            .lineLimit(1).minimumScaleFactor(0.7)
            .frame(width: 68, height: 40)
            .frame(width: 78, height: 46)
            .background(ink.bar, in: shape)
            .overlay(shape.strokeBorder(ink.accent, lineWidth: 1))
            .accessibilityElement(children: .combine)
        }
        .accessibilityHint("Hold for Layer controls or drop a screenshot to preview it in chat")
        .contextMenu { actions() }
        .highPriorityGesture(DragGesture(minimumDistance: 8, coordinateSpace: .named("layerSplit"))
            .updating($drag) { value, delta, _ in delta = value.translation }
            .onEnded { profile.moveBubble(by: $0.translation, in: size) })
        .modifier(ChatDropTarget(enabled: true) { providers in
            guard receive(providers) else { return false }
            profile.display = .overlay
            return true
        })
        .position(LayerProfile.bubbleCenter(moving.bubble, in: size, division: division))
    }
}

private struct HideKeyboardButton: View {
    var body: some View {
        Button {
            UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        } label: {
            Image(systemName: "keyboard.chevron.compact.down").frame(width: 44, height: 44)
        }.accessibilityLabel("Hide keyboard")
    }
}

private struct Keypad: View {
    @Environment(\.ink) private var ink
    let session: Session
    @State private var caps = false
    @State private var symbols = false

    var body: some View {
        let rows = symbols ? ["1234567890", "-_+=:;()@", "!?.,#&*'\""] : ["qwertyuiop", "asdfghjkl", "zxcvbnm"]
        VStack(spacing: 6) {
            ForEach(rows, id: \.self) { line in
                HStack(spacing: 5) {
                    if line == rows.last { key("⇧", label: "Shift") { caps.toggle() } }
                    ForEach(line.map(String.init), id: \.self) { letter in
                        let input = caps ? letter.uppercased() : letter
                        key(input) { session.draft += input; caps = false }
                    }
                    if line == rows.last {
                        key("⌫", label: "Delete") { if !session.draft.isEmpty { session.draft.removeLast() } }
                    }
                }.padding(.horizontal, line == rows[1] ? 18 : 0)
            }
            HStack(spacing: 5) {
                key(symbols ? "abc" : "123") { symbols.toggle() }
                key("/") { session.draft += "/" }
                key("~") { session.draft += "~" }
                key("space") { session.draft += " " }.frame(minWidth: 115)
                key(".") { session.draft += "." }
                key("↵", label: "Send") { Task { await session.submit() } }
            }
        }
    }

    private func key(_ value: String, label: String? = nil, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(value).lineLimit(1).minimumScaleFactor(0.65).foregroundStyle(ink.text)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(RoundedRectangle(cornerRadius: 5).fill(ink.bar))
        }.accessibilityLabel(label ?? value)
    }
}

private enum ChatStyle: String, CaseIterable {
    case compact, standard, large

    var font: Font {
        switch self {
        case .compact: .footnote.monospaced()
        case .standard: .subheadline.monospaced()
        case .large: .body.monospaced()
        }
    }

    func spacing(wide: Bool) -> CGFloat {
        switch self {
        case .compact: 3
        case .standard: wide ? 9 : 7
        case .large: 11
        }
    }
}

private struct StylePicker: View {
    @Bindable var session: Session
    @Binding var style: ChatStyle
    @Binding var timestamps: Bool
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let ink = session.theme.ink
        VStack(spacing: 0) {
            HStack {
                Text("7CLI /theme").bold()
                Spacer()
                Button("Done") { dismiss() }.frame(minHeight: 48)
            }.padding(.horizontal).background(ink.bar)
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    VStack(alignment: .leading, spacing: style.spacing(wide: false) * 2) {
                        HStack(spacing: 8) {
                            if timestamps { Text("12:07").foregroundStyle(ink.dim) }
                            Text("~iris").foregroundStyle(ink.link).bold()
                            Text("one more game?")
                        }
                        Text("~you> /play ▉").foregroundStyle(ink.accent)
                    }
                    .font(style.font).frame(maxWidth: .infinity, minHeight: 78, alignment: .leading)
                    .padding(.horizontal, 12).background(ink.bar, in: RoundedRectangle(cornerRadius: 9))
                    Text("COLOR").font(.caption).tracking(2).foregroundStyle(ink.dim)
                    ForEach(TerminalTheme.allCases, id: \.self) { choice in
                        let sample = choice.ink
                        Button {
                            session.theme = choice
                        } label: {
                            HStack(spacing: 10) {
                                Text("~>").bold().foregroundStyle(sample.accent)
                                Text(choice.title).foregroundStyle(sample.text)
                                Spacer()
                                ForEach([sample.accent, sample.link, sample.alert], id: \.self) { color in
                                    Circle().fill(color).frame(width: 12, height: 12)
                                }
                                Image(systemName: session.theme == choice ? "checkmark.circle.fill" : "circle")
                                    .foregroundStyle(session.theme == choice ? sample.accent : sample.dim)
                            }
                            .padding(.horizontal, 12).frame(minHeight: 46).background(sample.bar)
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                        }.buttonStyle(.plain).accessibilityLabel(choice.title)
                            .accessibilityAddTraits(session.theme == choice ? .isSelected : [])
                    }
                    Text("CHAT SIZE").font(.caption).tracking(2).foregroundStyle(ink.dim)
                    Picker("Chat size", selection: $style) {
                        ForEach(ChatStyle.allCases, id: \.self) { value in
                            Text(value.rawValue.capitalized).tag(value)
                        }
                    }.pickerStyle(.segmented)
                    Toggle("Timestamps", isOn: $timestamps).frame(minHeight: 44)
                }.frame(maxWidth: 510).padding()
            }
        }.font(.subheadline.monospaced()).foregroundStyle(ink.text).tint(ink.accent)
            .background(ink.bg.ignoresSafeArea()).preferredColorScheme(ink.scheme)
    }
}
