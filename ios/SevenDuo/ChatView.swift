import SwiftUI
import WebKit

struct ChatView: View {
    @Environment(\.ink) private var ink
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
    @State private var expanded = false
    @State private var keyboardVisible = false
    @State private var keypadHidden = false
    @AppStorage("layer.flex") private var layerFlex = false
    @AppStorage("layer.sideShare") private var sideShare: Double?
    @AppStorage("layer.flexShare") private var flexShare: Double?
    @GestureState private var dragging: CGPoint?
    @State private var layerData: WKWebsiteDataStore?

    var body: some View {
        GeometryReader { proxy in
            let layout = LayerLayout(proxy.size, division: proxy.activeFold, flex: layerFlex,
                                     sideShare: sideShare, flexShare: flexShare, drag: dragging)
            let bounds = CGRect(origin: .zero, size: proxy.size)
            let split = session.layerOpen && !expanded && !layout.chat.isEmpty
            let showChat = !session.layerOpen || split
            let chat = split ? layout.chat : bounds
            let game = expanded ? bounds : layout.game
            ZStack(alignment: .topLeading) {
                terminal
                    .frame(width: chat.width, height: chat.height)
                    .offset(x: chat.minX, y: chat.minY)
                    .opacity(showChat ? 1 : 0)
                    .allowsHitTesting(showChat)
                    .accessibilityHidden(!showChat)
                    .onChange(of: showChat) { _, visible in
                        if !visible { typing = false; searching = false }
                    }
                if session.layerOpen, let layerData {
                    LayerPane(data: layerData, canExpand: !layout.chat.isEmpty, expanded: $expanded) {
                        session.layerOpen = false
                    }
                    .frame(width: game.width, height: game.height)
                    .clipped()
                    .overlay(alignment: .bottomTrailing) {
                        if keyboardVisible && !showChat {
                            HideKeyboardButton().background(ink.bar, in: Circle()).padding(6)
                        }
                    }
                    .offset(x: game.minX, y: game.minY)
                    if split && !layout.divider.isEmpty { divider(layout) }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .coordinateSpace(name: "layerSplit")
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in
            keyboardVisible = true
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in
            keyboardVisible = false
        }
        .onChange(of: session.layerOpen, initial: true) { _, open in
            expanded = false
            if open {
                if layerData == nil { layerData = .nonPersistent() }
                typing = false
                searching = false
            }
        }
    }

    private func divider(_ layout: LayerLayout) -> some View {
        let bar = layout.divider
        let stacked = layout.stacked
        let value = stacked ? $flexShare : $sideShare
        let drag = DragGesture(minimumDistance: 2, coordinateSpace: .named("layerSplit"))
            .updating($dragging) { move, point, _ in point = move.location }
            .onEnded { value.wrappedValue = layout.adjustedShare(at: $0.location) }
        return ink.bar.frame(width: bar.width, height: bar.height)
            .overlay {
                Capsule().fill(ink.accent)
                    .frame(width: stacked ? 58 : 4, height: stacked ? 4 : 58)
                    .frame(width: stacked ? 88 : 44, height: stacked ? 44 : 88)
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

    private var terminal: some View {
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
                            toolbar(panes.mode, width: panes.first.width)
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
                    if panes.mode == .book && controls.height >= 188 {
                        TitleBar(label: "/who")
                        roster
                        if panes.second.height > 430, let target = session.reply ?? matches.last {
                            VStack(alignment: .leading, spacing: 9) {
                                Text(session.reply == nil ? "latest" : "replying to").foregroundStyle(ink.dim)
                                speaker(target.handle) + Text(": ") + Text(verbatim: target.text)
                                HStack(spacing: 0) {
                                    ForEach(Reaction.choices, id: \.self) { emoji in
                                        Button(emoji) { Task { await session.react(emoji, to: target) } }
                                            .font(.title2).frame(maxWidth: .infinity, minHeight: 44)
                                    }
                                }
                            }.lineLimit(2).font(.footnote.monospaced()).padding(12).background(ink.bar)
                        }
                    }
                    if terminal ? controls.width > 535 && controls.height > 430 : controls.height >= 188 {
                        shortcuts
                    }
                    let hasKeypad = panes.mode == .flex && controls.height > 292 && !typing && !searching
                    composer(hasKeypad: hasKeypad)
                    if hasKeypad && !keypadHidden {
                        Keypad(session: session).padding(.horizontal, 7).padding(.vertical, 5)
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
        .fullScreenCover(item: $session.arcade) { game in
            ArcadeView(game: game, session: session)
        }
        .sheet(isPresented: $session.showBeetle) { BeetleView(session: session) }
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
        .confirmationDialog("Sign out of 777 on this phone?", isPresented: $session.confirmLogout) {
            Button("Sign out", role: .destructive) { Task { await session.logout() } }
        }
    }

    private func toolbar(_ mode: Mode, width: CGFloat) -> some View {
        HStack(spacing: 8) {
            if session.layerOpen {
                Text("/global").bold().foregroundStyle(ink.scheme == .light ? .white : ink.accent)
                Spacer(minLength: 0)
                Button { expanded = true } label: {
                    Image(systemName: "arrow.up.left.and.arrow.down.right").frame(width: 44, height: 44)
                }.accessibilityLabel("Expand Layer 777")
                Button { session.layerOpen = false } label: {
                    Image(systemName: "xmark").frame(width: 44, height: 44)
                }.accessibilityLabel("Close Layer 777")
            } else {
                WindowName(title: width > 545 ? "7CLI  /  remilia.net" : "7CLI")
                if width > 385 { Text("/global").foregroundStyle(ink.scheme == .light ? .white : ink.dim) }
                Spacer()
                Text(session.demo ? "[preview]" : (session.status == nil ? "[\(mode.rawValue.lowercased())]" : "[retrying]"))
                    .foregroundStyle(ink.scheme == .light ? .white : (session.demo || session.status != nil ? ink.alert : ink.accent))
                Button { choose("/play") } label: {
                    Image(systemName: "gamecontroller.fill").foregroundStyle(ink.scheme == .light ? .white : ink.link).frame(width: 44, height: 44)
                }.accessibilityLabel("Play games")
                Button { openingSearch = true } label: {
                    Image(systemName: "magnifyingglass").foregroundStyle(ink.scheme == .light ? .white : ink.text).frame(width: 44, height: 44)
                }.accessibilityLabel("Search loaded chat")
            }
            Menu {
                if session.layerOpen {
                    Button("Search chat", systemImage: "magnifyingglass") { openingSearch = true }
                }
                Button("Themes & chat style", systemImage: "paintpalette") { session.showTheme = true }
                Button("Command guide", systemImage: "terminal") { session.showHelp = true }
                Button("BeetleGame", systemImage: "ant.fill") { Task { await session.beetle() } }
                Button("Recent speakers", systemImage: "person.2") { session.showWho = true }
                if session.layerOpen {
                    Toggle("Flex split", isOn: $layerFlex)
                    Button("Reset divider", systemImage: "arrow.counterclockwise") {
                        sideShare = nil
                        flexShare = nil
                    }
                } else {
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
                    Button(count > 0 ? "↓ \(count) new" : "↓ latest") { scroll.scrollTo("end", anchor: .bottom) }
                        .font(.system(.caption, design: .monospaced)).padding(10).background(ink.bar).padding(6)
                }
            }
            .scrollDismissesKeyboard(.interactively)
        }
    }

    private func reveal(_ id: String) {
        searching = false
        session.query = ""
        focusedMessage = id
    }

    private func speaker(_ handle: String) -> Text {
        let own = handle == session.handle
        var prefix = Text("")
        for tag in session.tags[handle, default: []].prefix(2) {
            if let name = tag.tag {
                prefix = prefix + Text("[\(String(name.prefix(8)))] ").foregroundColor(ink.scheme == .light ? ink.link : Color(hex: tag.colour ?? "64df83"))
            }
        }
        return prefix + Text("~\(handle)").foregroundColor(own ? ink.accent : ink.name(handle))
    }

    private func row(_ message: Message, wide: Bool, status: StatusEdge?) -> some View {
        let parent = message.reply.flatMap { session.visibleMessage($0) }
        return HStack(alignment: .top, spacing: 9) {
            if timestamps && status == nil && (wide || message.date != nil) {
                Text(timestamp(message)).font(.system(.caption, design: .monospaced))
                    .foregroundStyle(ink.dim).padding(.top, 2)
            }
            VStack(alignment: .leading, spacing: 4) {
                Group {
                    speaker(message.handle).bold() + Text(": ") + Text(verbatim: message.text)
                }
                .fixedSize(horizontal: false, vertical: true)
                if let id = message.reply {
                    Button(parent.map { "↩ ~\($0.handle)  \($0.text)" } ?? "↩ #\(id)") {
                        reveal(id)
                    }.disabled(parent == nil).lineLimit(1).foregroundStyle(ink.dim).font(.caption.monospaced())
                }
                ForEach(message.media.compactMap(\.link), id: \.self) { url in
                    Link("[file] \(url.host() ?? "") ↗", destination: url).lineLimit(1).foregroundStyle(ink.link)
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
        .padding(.vertical, style.spacing(wide: wide))
        .font(style.font)
        .background(focusedMessage == message.id ? ink.accent.opacity(0.18) : session.reply?.id == message.id ? ink.bar : ink.bg)
        .contentShape(Rectangle())
        .onTapGesture { session.reply = message }
        .contextMenu {
            if status != nil { Text(timestamp(message)) }
            if !session.query.isEmpty {
                Button("Show in chat", systemImage: "text.alignleft") { reveal(message.id) }
            }
            invites(message.handle)
            Button("Reply", systemImage: "arrowshape.turn.up.left") { session.reply = message }
            if message.handle != session.handle?.lowercased() {
                Button("Mute ~\(message.handle)", systemImage: "speaker.slash") { session.setMuted(message.handle, true) }
            }
            Button("Trophy shelf", systemImage: "trophy") { session.showShelf(message.handle) }
            Button("Copy", systemImage: "doc.on.doc") { UIPasteboard.general.string = message.text }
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

    private func composer(hasKeypad: Bool) -> some View {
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
                Button("↩ ~\(target.handle)  \(target.text)  ×") { session.reply = nil }
                    .lineLimit(1).font(.footnote.monospaced()).padding(7)
            }
            HStack(spacing: 8) {
                Button { session.showHelp = true } label: {
                    Text("~\(session.handle ?? "")>").bold().foregroundStyle(ink.accent)
                        .lineLimit(1).truncationMode(.middle).frame(minHeight: 44)
                }.accessibilityLabel("Show slash commands")
                TextField("message or /help", text: $session.draft, prompt: Text(session.layerOpen ? "message" : "message or /help").foregroundColor(ink.dim))
                    .frame(minWidth: 74, maxWidth: .infinity)
                    .autocorrectionDisabled().textInputAutocapitalization(.never).focused($typing)
                    .submitLabel(.send).onSubmit { typing = true; Task { await session.submit() } }
                if typing || (keyboardVisible && !searching) {
                    HideKeyboardButton()
                } else if hasKeypad {
                    Button { keypadHidden.toggle() } label: {
                        Image(systemName: keypadHidden ? "keyboard" : "keyboard.chevron.compact.down")
                            .frame(width: 44, height: 44)
                    }.accessibilityLabel(keypadHidden ? "Show keypad" : "Hide keypad")
                }
                Button { Task { await session.submit() } } label: {
                    Image(systemName: session.working ? "ellipsis" : "return")
                        .font(.headline.bold()).foregroundStyle(ink.bg)
                        .frame(width: 44, height: 40).background(ink.accent)
                }.accessibilityLabel("Send").disabled(session.working)
            }.padding(.leading, 13).padding(.trailing, 8).padding(.vertical, 6)
        }.background(ink.bar)
    }

    private var shortcuts: some View {
        let keys = ["/play", "/r"] + (session.demo ? [] : ["/layer"])
            + ["/help", "/react", "/cd", "/daily", "/draw", "/who", "/find", "/roll", "/flip", "/older", "/claim", "/hunt", "/ubc", "/junk", "/trophy", "/theme"]
        return ViewThatFits(in: .horizontal) {
            shortcutRow(keys, count: 8)
            shortcutRow(keys, count: 4)
            shortcutRow(keys, count: 2)
            shortcutRow(keys, count: 0)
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
        case "/play", "/glow", "/daily", "/draw", "/layer":
            typing = false
            session.openGame(Arcade(rawValue: String(command.dropFirst())) ?? .games)
        case "/find":
            if session.query.isEmpty { openingSearch = true } else { searching = true }
        case "/cd", "/inventory": Task { await session.beetle() }
        case "/theme": session.showTheme = true
        case "/who", "/muted": session.showWho = true
        case "/help": session.showHelp = true
        case "/older": Task { await session.refresh(older: true) }
        case "/logout": session.confirmLogout = true
        default:
            session.insertCommand(command)
        }
    }

    private func invites(_ handle: String) -> some View {
        ForEach(session.invites(handle), id: \.self) { game in
            if let url = game.joinURL {
                Link("Join \(game.tag ?? url.host ?? "game")", destination: url)
                    .frame(minHeight: 44)
                    .accessibilityHint("Opens \(url.host ?? "the game") for \(handle)")
            }
        }
    }

    private var roster: some View {
        let speakers = Set(session.visibleMessages.map(\.handle)).sorted()
        return ScrollView {
            VStack(alignment: .leading, spacing: 0) {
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
                            speaker(handle).bold()
                            Spacer()
                            Image(systemName: "arrowshape.turn.up.left").foregroundStyle(ink.dim)
                        }.frame(minHeight: 44).contentShape(Rectangle())
                    }.accessibilityLabel("Reply to \(handle)")
                    invites(handle)
                }
            }.font(.system(.subheadline, design: .monospaced)).padding(.horizontal, 14)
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
