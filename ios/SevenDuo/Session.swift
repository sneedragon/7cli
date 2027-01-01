import Foundation
import CoreGraphics
import Observation

@MainActor @Observable
final class Session {
    let client: Client
    private let preferences: UserDefaults
    var handle: String?
    private(set) var muted = Set<String>()
    var visibleMessages: [Message] { muted.isEmpty ? messages : messages.filter { !muted.contains($0.handle) } }
    var displayedMessages: [Message] {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !term.isEmpty else { return visibleMessages }
        return visibleMessages.filter {
            $0.text.localizedCaseInsensitiveContains(term) ||
            ("~" + $0.handle).localizedCaseInsensitiveContains(term)
        }
    }

    private var interruptedDraft: (user: String, text: String, shortcut: String?, target: Message?)?
    private var historyLimit = 500
    private var pendingOlder = false
    private var pendingRefresh = false
    var login: Login?
    var starting = false
    var demo = false
    var sharing = false {
        didSet {
            if let handle, !demo {
                preferences.set(sharing, forKey: "presence." + handle.lowercased())
            }
        }
    }
    private var byID: [String: Message] = [:]
    private(set) var messages: [Message] = [] {
        didSet {
            byID = Dictionary(uniqueKeysWithValues: messages.map { ($0.id, $0) })
            if let selected = reply, let current = byID[selected.id], selected != current { reply = current }
        }
    }

    func visibleMessage(_ id: String) -> Message? {
        guard let message = byID[id], !muted.contains(message.handle) else { return nil }
        return message
    }

    func isMention(_ message: Message) -> Bool {
        guard let me = handle?.lowercased(), !me.isEmpty, message.handle != me else { return false }
        if let parent = message.reply, byID[parent]?.handle == me { return true }
        guard message.text.contains("~") || message.text.contains("@") else { return false }
        let words = message.text.lowercased().split { !$0.isLetter && !$0.isNumber && !"_-.~@".contains($0) }
        return words.contains { word in
            guard word.first == "~" || word.first == "@" else { return false }
            let name = word.dropFirst()
            return name == me || (name.last == "." && name.dropLast() == me)
        }
    }

    func nextMention(in unread: ArraySlice<Message>) -> String? {
        unread.first { isMention($0) }?.id
    }

    var recentMentions: [Message] {
        visibleMessages.reversed().filter { isMention($0) }
    }

    func layerMessages(after id: String?) -> [Message] {
        let me = handle?.lowercased()
        return messages.suffix(Message.newCount(in: messages, after: id))
            .filter { $0.handle != me && !muted.contains($0.handle) }
    }

    private var tags: [String: [Tag]] = [:]
    var error: String?
    var status: String?
    private(set) var chatSample: (date: Date, milliseconds: Int)?
    private var messageText = ""
    private var shortcut: String?
    var hasParkedDraft: Bool { shortcut != nil }
    var draft: String {
        get { shortcut ?? messageText }
        set {
            if shortcut == nil { messageText = newValue }
            else { shortcut = newValue.isEmpty ? nil : newValue }
        }
    }
    var reply: Message?
    var query = ""
    var theme = TerminalTheme(rawValue: UserDefaults.standard.string(forKey: "terminalTheme") ?? "") ?? .classic
    var showTheme = false
    var outerMode = OuterMode.off
    var layerSnapshot: LayerSnapshot?
    var outerRequest: OuterMode?
    private var lastOuterMode = OuterMode.auto

    func toggleOuter() {
        requestOuter(outerMode == .off ? lastOuterMode : .off)
    }

    func requestOuter(_ mode: OuterMode) {
        if mode == .off || outerMode != .off {
            if outerMode != .off { lastOuterMode = outerMode }
            outerRequest = nil
            outerMode = mode
        } else {
            outerRequest = mode
        }
    }

    var outerSelection: OuterMode { outerMode == .off ? lastOuterMode : outerMode }
    var outerPage: OuterMode { outerPage(for: outerMode) }

    private var outerCard: OuterContent.LayerCard?
    private var faces: [String: (image: CGImage?, expires: Date)] = [:]

    func outerSpeakers(preview: OuterMode?) -> [String] {
        guard !demo, handle != nil else { return [] }
        var names: [String] = []
        for mode in [outerMode, preview ?? .off] {
            switch outerPage(for: mode) {
            case .chat, .play: names += visibleMessages.suffix(12).reversed().map(\.handle)
            case .who:
                if case .who(let players, _) = outerContent(for: mode) { names += players.map(\.handle) }
            default: break
            }
        }
        var seen = Set<String>()
        return names.filter { $0 != "unknown" && seen.insert($0).inserted }
    }

    func loadOuterFaces(_ names: [String]) async {
        guard !demo, handle != nil else { return }
        let id = accountID
        if faces.count > 24 { faces = faces.filter { names.contains($0.key) } }
        for name in names {
            guard !Task.isCancelled, accountID == id else { return }
            if muted.contains(name) || (faces[name]?.expires ?? .distantPast) > .now { continue }
            var image: CGImage?
            if let avatar = messages.last(where: { $0.handle == name })?.avatar {
                image = try? await client.chatImage(Media(url: avatar, thumbnail_url: nil, kind: "image"))
            }
            if image == nil && !Task.isCancelled {
                image = try? await client.publicCard(for: name)?.picture
            }
            guard !Task.isCancelled, accountID == id else { return }
            if !muted.contains(name) {
                faces[name] = (image, Date.now.addingTimeInterval(image == nil ? 60 : 600))
            }
        }
    }

    func loadOuterPicture() async {
        guard !demo, let handle else { return }
        let id = accountID
        let card = try? await client.publicCard(for: handle)
        guard !Task.isCancelled, id == accountID, self.handle == handle else { return }
        outerCard = card
    }

    func outerPage(for mode: OuterMode) -> OuterMode {
        guard mode == .auto else { return mode }
        if showBeetle || arcade == .bba { return .beetle }
        return layerOpen ? .chat : .profile
    }

    var outerContent: OuterContent? { outerContent(for: outerMode) }

    func outerContent(for mode: OuterMode, at now: Date = .now) -> OuterContent? {
        guard let handle else { return nil }
        let page = outerPage(for: mode)
        switch page {
        case .layer: return .layer(layerOpen ? layerSnapshot : nil, card: outerCard)
        case .chat, .play:
            let lines = visibleMessages.suffix(12).map { message in
                var line = OuterContent.Line(message)
                line.picture = faces[message.handle]?.image
                return line
            }
            if page == .chat { return .chat(lines, layer: mode == .auto ? layerSnapshot : nil) }
            return .play(lines, timers: game.status == nil ? nil : game.deadlines)
        case .who:
            var players: [OuterContent.Player] = []
            for name in roster(at: now) {
                let games = activity(name, at: now)
                guard let game = games.first(where: { $0.joinURL != nil }) ?? games.first else { continue }
                players.append(.init(handle: name, badge: String((game.tag ?? "777").prefix(16)),
                                     details: game.details(at: now), picture: faces[name]?.image))
                if players.count == 6 { break }
            }
            return .who(players, until: demo ? .distantFuture : tagsFetched.addingTimeInterval(150))
        case .clock: return .clock
        case .profile: return .profile(handle, picture: outerCard?.picture)
        case .beetle:
            let info = game.status
            return .beetle(level: info?.level, xp: info?.xp, shelf: info?.beetle_count,
                           timers: info == nil ? nil : game.deadlines)
        case .off, .auto: return nil
        }
    }
    var showHelp = false
    var layerTool: LayerTool?
    var helpQuery = ""
    var showWho = false
    var showMentions = false
    var arcade: Arcade?
    var layerOpen = false {
        didSet { if !layerOpen { layerSnapshot = nil } }
    }
    var layerProfiles: [String: LayerProfile] {
        didSet { preferences.set(try? JSONEncoder().encode(layerProfiles), forKey: "layer.profiles") }
    }

    var room: GameRoom?
    var showBeetle = false
    private(set) var game = BeetlePanel()
    var confirmLogout = false
    var working = false
    var cursor: String?
    private var accountID = UUID()
    private var mine = Set<String>()
    private var fetching = false
    private var nextTags = Date.distantPast
    private var tagsFetched = Date.distantPast
    private var fetchingTags = false

    func activity(_ handle: String, at now: Date = .now) -> [Tag] {
        guard !muted.contains(handle), demo || now.timeIntervalSince(tagsFetched) < 150 else { return [] }
        return tags[handle, default: []]
    }

    func roster(at now: Date) -> [String] {
        let speakers = Set(visibleMessages.map(\.handle))
        return speakers.map { handle in
            let games = activity(handle, at: now)
            let rank = games.isEmpty ? 2 : games.contains { $0.joinURL != nil } ? 0 : 1
            return (rank, handle)
        }.sorted(by: <).map(\.1)
    }

    init(client: Client = Client(), restore: Bool = true, preferences: UserDefaults = .standard) {
        self.client = client
        self.preferences = preferences
        layerProfiles = preferences.data(forKey: "layer.profiles").flatMap {
            try? JSONDecoder().decode([String: LayerProfile].self, from: $0)
        } ?? [:]
        if restore {
            do {
                try client.restore()
                if let user = client.account?.handle { signedIn(user) }
            } catch { self.error = error.localizedDescription }
        }
    }

    private func signedIn(_ user: String) {
        handle = user
        sharing = preferences.bool(forKey: "presence." + user.lowercased())
        muted = Set(preferences.stringArray(forKey: "muted." + user.lowercased()) ?? [])
        if let interruptedDraft, interruptedDraft.user == user {
            messageText = interruptedDraft.text
            shortcut = interruptedDraft.shortcut
            reply = interruptedDraft.target
        }
        interruptedDraft = nil
    }

    func setMuted(_ name: String, _ hide: Bool) {
        guard let handle, name != handle.lowercased() else { error = "You can’t mute yourself."; return }
        if hide {
            muted.insert(name)
            faces[name] = nil
            if reply?.handle == name { reply = nil }
        } else { muted.remove(name) }
        if !demo { preferences.set(Array(muted), forKey: "muted." + handle.lowercased()) }
    }

    func start() async {
        guard !starting, handle == nil, login == nil else { return }
        starting = true
        defer { starting = false }
        error = nil
        do {
            let data = try await client.hub("cli/start")
            let ticket = try JSONDecoder().decode(Login.self, from: data)
            guard !ticket.code.isEmpty, !ticket.secret.isEmpty else { throw ChatError.malformed }
            login = ticket
        } catch { self.error = error.localizedDescription }
    }

    func poll(_ ticket: Login) async {
        let expiry = Date().addingTimeInterval(Double(min(600, ticket.expiresIn)))
        do {
            while Date() < expiry, login?.id == ticket.id {
                try await Task.sleep(for: .seconds(2))
                guard login?.id == ticket.id, Date() < expiry else { break }
                let data: Data
                do {
                    data = try await client.hub("cli/poll", ["code": ticket.code, "secret": ticket.secret])
                } catch let issue as URLError where issue.code != .cancelled {
                    continue
                } catch ChatError.http(let code) where code == 429 || (500...599).contains(code) {
                    try await Task.sleep(for: .seconds(3))
                    continue
                }
                try Task.checkCancellation()
                guard login?.id == ticket.id else { return }
                let result = try JSONDecoder().decode(Poll.self, from: data)
                if result.status == "expired" { break }
                if result.status == "ok" {
                    guard let token = result.cliToken, let user = result.handle,
                          !token.isEmpty, !user.isEmpty else { throw ChatError.malformed }
                    try client.setAccount(Account(cliToken: token, handle: user))
                    signedIn(user)
                    login = nil
                    return
                }
            }
            throw ChatError.expired
        } catch {
            guard !Task.isCancelled, login?.id == ticket.id else { return }
            login = nil
            self.error = (error as? ChatError) == .http(404) ? ChatError.expired.localizedDescription : error.localizedDescription
        }
    }

    private func reset() {
        requestOuter(.off)
        lastOuterMode = .auto
        accountID = UUID()
        outerCard = nil
        faces = [:]
        handle = nil
        demo = false
        sharing = false
        shortcut = nil
        messageText = ""
        query = ""
        reply = nil
        messages = []
        mine.removeAll()
        muted.removeAll()
        pendingOlder = false
        pendingRefresh = false
        historyLimit = 500
        tags = [:]
        error = nil
        status = nil
        chatSample = nil
        working = false
        fetching = false
        showTheme = false
        showHelp = false
        layerTool = nil
        helpQuery = ""
        showWho = false
        showMentions = false
        arcade = nil
        layerOpen = false
        room = nil
        showBeetle = false
        confirmLogout = false
        game = BeetlePanel()
        cursor = nil
        nextTags = .distantPast
        tagsFetched = .distantPast
        fetchingTags = false
    }

    func logout() async {
        if demo { reset(); return }
        let token = client.account?.cliToken
        do {
            try client.setAccount(nil)
            reset()
            if let token {
                do { try await client.hub("cli/logout", token: token) }
                catch { self.error = "Signed out locally. Couldn’t confirm revocation with 777." }
            }
        } catch { self.error = error.localizedDescription }
    }

    func presence(_ active: Bool) async {
        guard !demo, !Task.isCancelled, !active || sharing, let token = client.account?.cliToken else { return }
        let id = accountID
        do {
            try await client.hub(active ? "cli/ping" : "cli/leave", token: token)
        } catch {
            if !Task.isCancelled, id == accountID { self.error = "777 couldn’t confirm the presence change." }
        }
    }

    private func failed(_ issue: Error, polling: Bool = false) {
        // A shared token refresh can revoke the sign-in after the view stops polling.
        if issue as? ChatError == .expired {
            if let handle, !draft.isEmpty { interruptedDraft = (handle, messageText, shortcut, reply) }
            reset()
            error = issue.localizedDescription
        } else if Task.isCancelled {
            return
        } else if polling {
            status = issue.localizedDescription
        } else {
            error = issue.localizedDescription
        }
    }

    func refreshTags() async {
        guard !demo, handle != nil, !fetchingTags else { return }
        let handles = Set(visibleMessages.suffix(100).map(\.handle))
        guard !handles.isEmpty else { tags = [:]; return }
        let id = accountID
        fetchingTags = true
        let data = try? await client.hub("api/where", ["handles": handles.sorted()])
        guard id == accountID else { return }
        fetchingTags = false
        guard !Task.isCancelled else { return }
        nextTags = Date.now.addingTimeInterval(60)
        guard let data, let locations = try? JSONDecoder().decode(Locations.self, from: data) else {
            tags = [:]
            tagsFetched = .distantPast
            return
        }
        tagsFetched = .now
        tags = locations.where
    }

    func follow() async {
        guard !demo, handle != nil else { return }
        let id = accountID
        var tagLookup: Task<Void, Never>?
        defer { tagLookup?.cancel() }
        while !Task.isCancelled, id == accountID {
            await refresh()
            guard !Task.isCancelled, id == accountID else { return }
            if nextTags < Date.now && !fetchingTags {
                tagLookup = Task { await refreshTags() }
            }
            try? await Task.sleep(for: .seconds(status == nil ? 4 : 30))
        }
    }

    func refresh(older: Bool = false) async {
        guard !demo, handle != nil else { return }
        if fetching {
            if older { pendingOlder = true } else { pendingRefresh = true }
            return
        }
        if older && cursor == nil { error = "No earlier messages available."; return }
        let id = accountID
        fetching = true
        do {
            let start = ProcessInfo.processInfo.systemUptime
            var page = try await client.page(before: older ? cursor : nil)
            if !older, id == accountID, !Task.isCancelled {
                chatSample = (.now, Int((ProcessInfo.processInfo.systemUptime - start) * 1000))
            }
            var batch = page.messages
            let known = byID.keys
            var gap = !older && !known.isEmpty && !batch.isEmpty && !batch.contains { known.contains($0.id) }
            // Bound automatic catch-up. Longer gaps remain reachable with /older.
            for _ in 0..<3 {
                guard gap, id == accountID, page.has_more != false, let before = page.next_cursor else { break }
                try Task.checkCancellation()
                page = try await client.page(before: before)
                batch += page.messages
                gap = !page.messages.contains { known.contains($0.id) }
                if page.messages.isEmpty || page.next_cursor == before { break }
            }
            guard id == accountID else { return }
            try Task.checkCancellation()
            let replace = gap || (!older && page.has_more == false)
            if older || messages.isEmpty || replace { cursor = page.has_more == false ? nil : page.next_cursor }
            if gap && cursor != nil { error = "Chat caught up. Use /older for earlier messages." }
            var updated = Message.merged(replace ? [] : messages, with: batch, history: older)
            if older { historyLimit = max(historyLimit, updated.count) }
            if updated.count > historyLimit {
                updated = Array(updated.suffix(historyLimit))
                cursor = updated.first?.id
            }
            if messages != updated { messages = updated }
            status = nil
        } catch {
            if id == accountID { failed(error, polling: !older) }
        }
        guard id == accountID else { return }
        fetching = false
        if pendingRefresh {
            pendingRefresh = false
            if !Task.isCancelled { await refresh() }
        } else if pendingOlder {
            pendingOlder = false
            if !Task.isCancelled && !older { await refresh(older: true) }
        }
    }

    func reacted(_ emoji: String, to message: Message) -> Bool {
        (byID[message.id] ?? message).reactions.first(where: { $0.emoji == emoji })?.is_reacted ?? mine.contains(message.id + " " + emoji)
    }

    func react(_ emoji: String, to message: Message) async {
        guard !working else { return }
        if demo { error = "Preview only. No reaction sent."; return }
        let id = accountID
        working = true
        defer { if id == accountID { working = false } }
        let on = !reacted(emoji, to: message)
        do {
            try await client.chat(body: ["emoji": emoji, "is_reacted": on], reactionID: message.id)
            guard id == accountID else { return }
            let key = message.id + " " + emoji
            if on { mine.insert(key) } else { mine.remove(key) }
            if sharing, let token = client.account?.cliToken {
                _ = try? await client.hub("cli/react", ["id": message.id, "emoji": emoji, "on": on], token: token)
            }
            await refresh()
        } catch { if id == accountID { failed(error) } }
    }

    func showShelf(_ name: String) {
        guard !game.busy else { return }
        guard let url = BeetleStatus.shelf(name) else { error = "Use /trophy [~handle]"; return }
        game.shelf = url
        showBeetle = true
    }

    func refreshCooldowns() async {
        guard layerOpen || outerPage.showsTimers, !demo, handle != nil, !game.busy, !showBeetle else { return }
        let id = accountID
        let previous = game.updatedAt
        do {
            let status = try await client.beetleStatus()
            guard id == accountID, !game.busy, previous == game.updatedAt else { return }
            game.update(status)
        } catch {
            if id == accountID, error as? ChatError == .expired { failed(error) }
        }
    }

    func beetle(_ action: BeetleAction? = nil) async {
        guard handle != nil, !game.busy else { return }
        game.shelf = nil
        showBeetle = true
        game.note = nil
        game.problem = nil
        if demo {
            game.update(BeetleStatus(level: 7, xp: 777, beetle_count: 12, inventory: ["blue_beetle": 3, "cheese": 14],
                                     cooldowns: ["beetleHunt": 125000, "claimUBC": 4150000]))
            game.note = "Offline preview. No game actions sent."
            return
        }
        if let action, let deadline = game.deadlines[action], deadline > Date.now {
            game.problem = "\(action.label) is on cooldown."
            return
        }
        let id = accountID
        game.busy = true
        defer { if id == accountID { game.busy = false } }
        do {
            let before = try await client.beetleStatus()
            guard id == accountID else { return }
            game.update(before)
            guard let action else { return }
            guard game.deadlines[action] == nil else {
                game.problem = "\(action.label) is on cooldown."
                return
            }
            let result = try await client.beetleAction(action)
            guard id == accountID else { return }
            game.note = "✓ " + action.label + (result.reward.isEmpty ? "" : " · " + result.reward)
            // A failed status refresh must never replay a successful action.
            let after = try await client.beetleStatus()
            guard id == accountID else { return }
            game.update(after)
            if result.reward.isEmpty, let gained = after.gains(from: before) {
                if !gained.isEmpty { game.note = "✓ " + action.label + " · " + gained }
                else if action == .hunt { game.note = "✓ Beetle Hunt · no beetles this time" }
            }
        } catch {
            guard id == accountID else { return }
            if error as? ChatError == .expired { failed(error); return }
            if let ms = (error as? BeetleIssue)?.cooldownMs, let action {
                game.deadlines[action] = Date.now.addingTimeInterval(ms / 1000)
            }
            game.problem = game.note == nil ? error.localizedDescription : "Status update failed. Refresh to check your inventory."
        }
    }

    func openGame(_ game: Arcade) {
        if demo && game.url != nil {
            error = "Web games need a live session. Use /games for offline games."
            return
        }
        if game == .layer {
            guard handle != nil else { return }
            do { try client.prepareLayer() }
            catch { failed(error); return }
            arcade = nil
            layerOpen = true
        } else {
            arcade = game
        }
    }

    func insertCommand(_ command: String) {
        guard !working else { return }
        // Keep the message separate from shortcuts that take their own arguments.
        if !messageText.isEmpty && !["/r", "/shrug", "//"].contains(command) {
            shortcut = command + " "
            return
        }
        shortcut = nil
        if command == "//" {
            if !draft.hasPrefix("//") { draft = (draft.hasPrefix("/") ? "/" : "//") + draft }
            return
        }
        if draft.hasPrefix("/") && !draft.hasPrefix("//") {
            draft = String(draft.drop(while: { !$0.isWhitespace }).drop(while: \.isWhitespace))
        }
        draft = command + " " + draft
    }

    func submit(quickReply: String? = nil, onSent: () -> Void = {}) async {
        let original = draft
        let originalQuery = query
        let line = (quickReply ?? draft).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !working, !line.isEmpty, handle != nil else { return }
        if quickReply != nil && line.hasPrefix("/") { error = "Quick replies are plain text."; return }
        error = nil
        let (command, arguments) = commandParts(line)
        var rest = arguments
        let selected = reply
        let standalone = hasParkedDraft && ["/roll", "/flip"].contains(command)
        var target = standalone ? nil : selected
        var body = line
        switch command {
        case "/games", "/play", "/glow", "/daily", "/draw", "/layer", "/layer777", "/bba", "/beetleboy",
             "/mahjong", "/remijong":
            let args = rest.split(whereSeparator: \.isWhitespace)
            guard let choice = Arcade(command: command, arguments: args) else {
                error = "Use /games to see the game list."
                return
            }
            guard !demo || choice.url == nil else {
                error = "Try /draw, /glow or /daily offline. Web games need a live session."
                return
            }
            if args.count == 2 {
                guard let invite = GameRoom(choice, code: String(args[1])) else {
                    error = "Use a five-character room code for saloon, spidertag, radops or radzombies."
                    return
                }
                room = invite
            } else {
                openGame(choice)
            }
        case "/trophy", "/beetle":
            guard !game.busy else { return }
            showShelf(rest.isEmpty ? handle ?? "" : rest)
            if error != nil { return }
        case "/cd", "/cooldowns", "/inventory", "/inv", "/claim", "/hunt", "/ubc", "/cheese", "/junk", "/faucet":
            guard rest.isEmpty else { error = "Use \(command) without arguments."; return }
            guard !game.busy else { return }
            draft = ""
            await beetle(BeetleAction(command: command))
            return
        case "/patches", "/typing":
            guard rest.isEmpty else { error = "Use \(command) without arguments."; return }
            layerTool = LayerTool(rawValue: command)
        case "/outer":
            guard let mode = OuterMode(rawValue: rest.isEmpty ? "auto" : rest.lowercased()) else {
                error = "Use /outer auto, layer, play, chat, who, beetle, profile, clock or off."
                return
            }
            guard mode == .off || OuterMode.supported else {
                error = "Outer display requires an iPhone Duo with iOS 27.1 or later."
                return
            }
            requestOuter(mode)
        case "/theme":
            let name = rest.trimmingCharacters(in: .whitespaces).lowercased()
            if name.isEmpty { showTheme = true }
            else if let choice = TerminalTheme(rawValue: name) { theme = choice }
            else { error = "Choose " + TerminalTheme.allCases.map(\.rawValue).joined(separator: ", "); return }
        case "/help":
            helpQuery = rest
            showHelp = true
        case "/who", "/muted": showWho = true
        case "/mentions": showMentions = true
        case "/mute", "/unmute":
            let name = rest.lowercased().replacing(/^[@~]/, with: "")
            guard name.wholeMatch(of: /[a-z0-9_.-]+/) != nil else { error = "Enter a handle."; return }
            setMuted(name, command == "/mute")
            if error != nil { return }
        case "/find": query = rest
        case "/older": await refresh(older: true)
        case "/logout": confirmLogout = true
        case "/presence":
            guard !demo, ["on", "off"].contains(rest) else { error = "Use /presence on or /presence off after sign-in."; return }
            // Changing the switch starts the app's heartbeat. Repeating "on" must ping 777 too.
            if sharing && rest == "on" { await presence(true) }
            else { sharing = rest == "on" }
        default:
            if ["/r", "/reply", "/react"].contains(command) {
                if rest.hasPrefix("~") {
                    let (name, text) = commandParts(String(rest.dropFirst()))
                    guard !name.isEmpty else { error = "Enter a handle."; return }
                    target = visibleMessages.last { $0.handle == name }
                    rest = text
                } else if target == nil {
                    target = displayedMessages.last { command == "/react" || $0.handle != handle?.lowercased() }
                }
                guard let target else { error = "No matching message loaded."; return }
                if command == "/react" {
                    let choices = Reaction.choices
                    if let n = Int(rest), (1...choices.count).contains(n) { rest = choices[n - 1] }
                    guard choices.contains(rest) else { error = "Use /react [~user] 1–5"; return }
                    await react(rest, to: target)
                    if error == nil, draft.trimmingCharacters(in: .whitespacesAndNewlines) == line { draft = "" }
                    return
                }
                if rest.isEmpty { reply = target; draft = ""; return }
                body = rest
            }
            let id = accountID
            working = true
            defer { if id == accountID { working = false } }
            do {
                var payload: [String: Any] = ["text": try outgoingText(body)]
                guard !demo else { error = "Preview only. No message sent."; return }
                if let target { payload["reply_to_id"] = target.id }
                try await client.chat(body: payload)
                guard id == accountID else { return }
                if quickReply == nil {
                    if draft.hasPrefix(original) { draft.removeFirst(original.count) }
                    if !standalone && query == originalQuery { query = "" }
                }
                if !standalone && reply?.id == selected?.id && (quickReply == nil || draft.isEmpty) { reply = nil }
                onSent()
                await refresh()
            } catch { if id == accountID { failed(error) } }
            return
        }
        if draft.trimmingCharacters(in: .whitespacesAndNewlines) == line { draft = "" }
    }

    func preview() {
        guard handle == nil, login == nil, !starting else { return }
        let sample = """
        [{"id":"1","author":{"handle":"ribbon"},"text":"gm everybody"},
        {"id":"2","author":{"handle":"canal"},"text":"anyone playing saloon?"},
        {"id":"3","author":{"handle":"iris"},"text":"i have 3 chips left","reply_to_id":2},
        {"id":"4","author":{"handle":"canal"},"text":"plenty"},
        {"id":"5","author":{"handle":"cobalt"},"text":"going for wave 20 if anyone wants in","reactions":[{"emoji":"🔥","count":3}]},
        {"id":"6","author":{"handle":"ribbon"},"text":"give me a sec"},
        {"id":"7","author":{"handle":"guest"},"text":"playing on the train rn"},
        {"id":"8","author":{"handle":"iris"},"text":"what stop?","reply_to_id":"7"},
        {"id":"9","author":{"handle":"guest"},"text":"just passed canal"},
        {"id":"10","author":{"handle":"cobalt"},"text":"wave 19..."},
        {"id":"11","author":{"handle":"ribbon"},"text":"DON’T MOVE"},
        {"id":"12","author":{"handle":"cobalt"},"text":"made it","reactions":[{"emoji":"😹","count":2},{"emoji":"🤍","count":4}]},
        {"id":"13","author":{"handle":"canal"},"text":"table is still open btw"},
        {"id":"14","author":{"handle":"iris"},"text":"still got those 3 chips","reply_to_id":"13"},
        {"id":"15","author":{"handle":"ribbon"},"text":"deal me in"}]
        """
        do {
            messages = try JSONDecoder().decode([Message].self, from: Data(sample.utf8))
            tags = ["guest": [Tag(tag: "7CLI", colour: "#63de83")],
                    "cobalt": [Tag(tag: "RADZ", colour: "#ff7f98", party: [2, 2], doing: "Wave 20", since: Date.now.addingTimeInterval(-720).timeIntervalSince1970 * 1000)],
                    "canal": [Tag(tag: "SALOON", colour: "#ffc86a", party: [3, 6], doing: "At the table")]]
            demo = true
            error = nil
            handle = "guest"
        } catch { self.error = error.localizedDescription }
    }
}
