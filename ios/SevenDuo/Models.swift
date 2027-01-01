import Foundation
import CoreGraphics

struct Login: Decodable, Identifiable {
    let code: String
    let secret: String
    let expiresIn: Int
    var id: String { code }

    // Never take a sign-in host from a response.
    var browserURL: URL {
        URL(string: "https://sevensevenseven.net/cli/auth")!
            .appending(queryItems: [.init(name: "code", value: code)])
    }
}

struct Account: Codable, Equatable {
    let cliToken: String
    let handle: String
    var layerStoreID: UUID?
}

struct Poll: Decodable {
    let status: String
    let cliToken: String?
    let handle: String?
}

struct Grant: Decodable {
    let token: String
    let until: Double?
    let cliToken: String?
}

struct Tag: Decodable, Hashable {
    let tag: String?
    let colour: String?
    var url: String? = nil
    var join: String? = nil
    var party: [Int]? = nil
    var doing: String? = nil
    var since: Double? = nil

    private var slots: Int? {
        guard let party, party.count == 2, party[0] >= 0, party[1] > 0 else { return nil }
        return max(0, party[1] - party[0])
    }

    func details(at now: Date) -> String {
        var parts: [String] = []
        if let party, let slots {
            parts.append("\(party[0])/\(party[1])")
            parts.append(slots == 0 ? "full" : "\(slots) open")
        }
        if let since, since > 0, since <= now.timeIntervalSince1970 * 1000 {
            let minutes = Int((now.timeIntervalSince1970 - since / 1000) / 60)
            if minutes >= 1 { parts.append(minutes < 60 ? "\(minutes)m" : "\(minutes / 60)h") }
        }
        return parts.joined(separator: " · ")
    }

    var joinURL: URL? {
        if party != nil && (slots ?? 0) == 0 { return nil }
        guard let url, let base = URL(string: url), base.scheme?.lowercased() == "https",
              let host = base.host, !host.isEmpty, base.user == nil, base.password == nil,
              let join, !join.isEmpty, !join.hasPrefix("//"), !join.contains("\\"),
              join.rangeOfCharacter(from: .whitespacesAndNewlines.union(.controlCharacters)) == nil,
              let link = URL(string: join, relativeTo: base)?.absoluteURL,
              link.scheme?.lowercased() == "https", link.host?.lowercased() == host.lowercased(),
              (link.port ?? 443) == (base.port ?? 443), link.user == nil, link.password == nil else { return nil }
        return link
    }
}

extension Tag {
    private enum CodingKeys: CodingKey { case tag, colour, url, join, party, doing, since }

    init(from decoder: Decoder) throws {
        let fields = try decoder.container(keyedBy: CodingKeys.self)
        tag = try? fields.decode(String.self, forKey: .tag)
        colour = try? fields.decode(String.self, forKey: .colour)
        url = try? fields.decode(String.self, forKey: .url)
        join = try? fields.decode(String.self, forKey: .join)
        since = try? fields.decode(Double.self, forKey: .since)
        if let text = try? fields.decode(String.self, forKey: .doing) {
            doing = String(text.split(whereSeparator: \.isWhitespace).joined(separator: " ").prefix(120))
        }
        // A malformed party must disable its invite without losing everyone else's activity.
        do { party = try fields.decodeIfPresent([Int].self, forKey: .party) }
        catch { party = [] }
    }
}

struct Locations: Decodable {
    let `where`: [String: [Tag]]
}

struct Author: Decodable, Equatable {
    let handle: String?
    let username: String?
    let avatar_url: String?

    enum Keys: CodingKey { case handle, username, avatar_url }
    init(from decoder: Decoder) throws {
        let fields = try decoder.container(keyedBy: Keys.self)
        handle = try fields.decodeIfPresent(String.self, forKey: .handle)
        username = try fields.decodeIfPresent(String.self, forKey: .username)
        avatar_url = try? fields.decode(String.self, forKey: .avatar_url)
    }
}

struct Reaction: Decodable, Equatable {
    let emoji: String
    let count: Int
    let is_reacted: Bool?
    static let choices = ["😹", "🤍", "👍", "😮", "🔥"]
}

struct Media: Decodable, Equatable {
    let url: String?
    let thumbnail_url: String?
    let kind: String?

    private static func resolve(_ raw: String?) -> URL? {
        guard let raw, !raw.isEmpty, !raw.contains("\\"),
              raw.rangeOfCharacter(from: .whitespacesAndNewlines.union(.controlCharacters)) == nil,
              let result = URL(string: raw, relativeTo: URL(string: "https://www.remilia.net/"))?.absoluteURL,
              result.scheme?.lowercased() == "https", let host = result.host, !host.isEmpty,
              result.user == nil, result.password == nil else { return nil }
        return result
    }

    var link: URL? { Self.resolve(url) ?? Self.resolve(thumbnail_url) }
    var isVideo: Bool { (kind == "video" || kind == "video-link") && Self.resolve(url) != nil }

    // Only server-provided chat videos on the API origin need a bearer. Never authorize pasted URLs.
    var protectedVideo: URL? {
        guard kind == "video", let original = Self.resolve(url),
              original.host?.lowercased() == "www.remilia.net", (original.port ?? 443) == 443 else { return nil }
        return original
    }

    var preview: URL? {
        func trusted(_ url: URL?) -> Bool {
            guard let url, let host = url.host?.lowercased(), (url.port ?? 443) == 443 else { return false }
            return host == "remilia.net" || host.hasSuffix(".remilia.net")
        }
        guard let link, trusted(link) else { return nil }
        if let thumb = Self.resolve(thumbnail_url), trusted(thumb) { return thumb }
        return isVideo ? nil : link
    }

    var label: String { isVideo ? "[video]" : "[image]" }
}

struct Message: Decodable, Identifiable, Equatable {
    let id: String
    let handle: String
    let avatar: String?
    let text: String
    let date: Date?
    let reply: String?
    let reactions: [Reaction]
    let media: [Media]

    var line: AttributedString {
        if let first = media.first, text.isEmpty || first.link?.absoluteString == text {
            return AttributedString(first.label)
        }
        guard text.hasPrefix("https://"), !text.contains(where: \.isWhitespace),
              let url = URL(string: text), url.user == nil, url.password == nil,
              let host = url.host, !host.isEmpty else { return AttributedString(text) }
        var label = text
        let number = url.lastPathComponent
        if (host == "www.remilia.net" || host == "remilia.net"), (url.port ?? 443) == 443,
           url.path == "/db/posts/" + number, !number.isEmpty, number.allSatisfy({ $0.isASCII && $0.isNumber }) {
            label = "Remilia post #\(number) ↗"
        }
        var result = AttributedString(label)
        result.link = url
        return result
    }

    var summary: String { String(line.characters) }

    enum Keys: CodingKey { case id, author, text, created_at, reply_to_id, reactions, media }

    init(from decoder: Decoder) throws {
        let box = try decoder.container(keyedBy: Keys.self)
        func identifier(_ key: Keys) -> String? {
            if let string = try? box.decode(String.self, forKey: key) { return string }
            return (try? box.decode(UInt64.self, forKey: key)).map { String($0) }
        }
        guard let messageID = identifier(.id), !messageID.isEmpty else {
            throw DecodingError.dataCorruptedError(forKey: .id, in: box, debugDescription: "Missing message ID")
        }
        id = messageID
        let author = try box.decodeIfPresent(Author.self, forKey: .author)
        handle = (author?.handle ?? author?.username ?? "unknown").lowercased()
        avatar = author?.avatar_url
        text = try box.decodeIfPresent(String.self, forKey: .text) ?? ""
        reply = identifier(.reply_to_id)
        reactions = (try box.decodeIfPresent([Reaction].self, forKey: .reactions) ?? []).filter { $0.count > 0 }
        var files = try box.decodeIfPresent([Media].self, forKey: .media) ?? []
        if files.isEmpty, text.lowercased().hasPrefix("https://"), let url = URL(string: text) {
            let ext = url.pathExtension.lowercased()
            let video = ["mp4","m4v","mov","webm"].contains(ext)
            if video || ["jpg","jpeg","gif","png","webp"].contains(ext) {
                let file = Media(url: text, thumbnail_url: nil, kind: video ? "video-link" : "image")
                if file.link != nil { files.append(file) }
            }
        }
        media = files
        let timestamp = try? box.decode(String.self, forKey: .created_at)
        if let number = (try? box.decode(Double.self, forKey: .created_at)) ?? timestamp.flatMap(Double.init) {
            date = Date(timeIntervalSince1970: number > 1e12 ? number / 1000 : number)
        } else if let timestamp {
            date = (try? Date(timestamp, strategy: .iso8601)) ??
                (try? Date(timestamp, strategy: .iso8601.time(includingFractionalSeconds: true)))
        } else {
            date = nil
        }
    }

    static func ordered(_ lhs: String, _ rhs: String) -> Bool {
        (lhs.count, lhs) < (rhs.count, rhs)
    }

    static func isReplySwipe(_ delta: CGSize) -> Bool {
        delta.width >= 52 && delta.width > abs(delta.height) * 2
    }

    static func newCount(in messages: [Message], after id: String?) -> Int {
        guard let id else { return 0 }
        return messages.reversed().prefix { ordered(id, $0.id) }.count
    }

    static func merged(_ old: [Message], with page: [Message], history: Bool = false) -> [Message] {
        var byID = Dictionary(old.map { ($0.id, $0) }, uniquingKeysWith: { _, last in last })
        // Remove deleted messages only inside the server's most recent window.
        if !history, let first = page.map(\.id).min(by: ordered) {
            byID = byID.filter { ordered($0.key, first) }
        }
        for message in page { byID[message.id] = message }
        return byID.values.sorted { ordered($0.id, $1.id) }
    }
}

struct Page: Decodable {
    let messages: [Message]
    let has_more: Bool?
    let next_cursor: String?

    enum Keys: CodingKey { case messages, has_more, next_cursor }

    init(from decoder: Decoder) throws {
        let box = try decoder.container(keyedBy: Keys.self)
        messages = try box.decode([Message].self, forKey: .messages)
        has_more = try box.decodeIfPresent(Bool.self, forKey: .has_more)
        next_cursor = (try? box.decode(String.self, forKey: .next_cursor)) ??
            (try? box.decode(UInt64.self, forKey: .next_cursor)).map(String.init)
    }
}

enum ChatError: LocalizedError, Equatable {
    case http(Int), expired, storage, command, malformed

    var errorDescription: String? {
        switch self {
        case .expired: "Sign-in expired. Please sign in again."
        case .storage: "Unlock the phone to use your saved sign-in."
        case .http(403): "Access denied. Check your connection or account permissions."
        case .http(429): "Too many requests. Please wait a moment."
        case .http(let status): "Server returned \(status). Try again shortly."
        case .command: "Unknown command. Type /help to see available commands."
        case .malformed: "Unexpected response from the server."
        }
    }
}

func commandParts(_ line: String) -> (String, String) {
    let parts = line.split(maxSplits: 1, whereSeparator: \.isWhitespace)
    let rest = parts.count > 1 ? String(parts[1].drop(while: \.isWhitespace)) : ""
    return (parts.first?.lowercased() ?? "", rest)
}

func outgoingText(_ input: String) throws -> String {
    let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
    guard trimmed.hasPrefix("/") else { return trimmed }
    if trimmed.hasPrefix("//") { return String(trimmed.dropFirst()) }
    let (command, rest) = commandParts(trimmed)
    switch command {
    case "/flip": return "flips a coin: " + (Bool.random() ? "heads" : "tails")
    case "/roll":
        let max = min(1_000_000, Swift.max(2, Int(rest) ?? 100))
        return "rolls \(Int.random(in: 1...max)) (1-\(max))"
    case "/shrug": return (rest.isEmpty ? "" : rest + " ") + "¯\\_(ツ)_/¯"
    default: throw ChatError.command
    }
}

enum OuterMode: String, CaseIterable, Identifiable {
    case auto, layer, play, chat, who, beetle, profile, clock, off
    static let mainPages: [Self] = [.auto, .layer, .chat, .profile]
    static let morePages: [Self] = [.play, .who, .beetle, .clock]
    var id: String { rawValue }
    var showsTimers: Bool { self == .play || self == .beetle }
    var showsLayerHUD: Bool { self == .layer || self == .auto }

    var detail: String {
        switch self {
        case .auto: "Layer stats above public chat, timers in BeetleGame, your profile elsewhere."
        case .layer: "Your Remilia photo, handle and public 777 totals with live Layer stats and events."
        case .play: "Public chat and all four Beetle timers together."
        case .chat: "Public chat with Remilia photos and reactions. Mutes apply."
        case .who: "Recent speakers with 777 activity and Remilia photos. Joinable games first."
        case .beetle: "Level, XP, shelf count and cooldowns."
        case .profile: "Your public Remilia photo and handle from 777."
        case .clock: "Local time and date. No names or messages."
        case .off: "Cover and camera off."
        }
    }

    static let supported: Bool = {
        #if os(iOS) && !targetEnvironment(macCatalyst)
        if #available(iOS 27.1, *) {
            var device = utsname()
            guard uname(&device) == 0 else { return false }
            return withUnsafeBytes(of: device.machine) {
                String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) == "iPhone19,4"
            }
        }
        #endif
        return false
    }()
}

enum LayerTool: String, Identifiable {
    case patches = "/patches", typing = "/typing"
    var id: String { rawValue }
}

struct LayerUpdates: Decodable {
    struct Patch: Decodable {
        let version, notes: String
        let at: Int64
    }
    let id, version: String
    let playing: Int
    let updates: [Patch]
}

struct LayerSnapshot: Equatable {
    struct Fishing: Equatable {
        let title: String
        let value: String
        var warning = false
        var progress: Int?
        var depth: Int?
    }
    let fishing: Fishing?
    private let tideEnd: Int?
    private let lowTide: Bool
    var tide: String? {
        guard let tideEnd, tideEnd > elapsed else { return nil }
        let minutes = (tideEnd - elapsed + 59) / 60
        let duration = minutes < 60 ? "\(minutes)m" : "\(minutes / 60)h\(minutes % 60)m"
        return lowTide ? "Low tide ~\(duration) left" : "Low tide in ~\(duration)"
    }
    let bugs: Int?
    let level: Int?
    let progress: Double?
    let online: Int?
    let golden: String?
    let upcoming: Bool
    let elapsed: Int

    init?(_ fields: [String: String], elapsed: Int, previous: LayerSnapshot? = nil) {
        func number(_ key: String) -> Int? {
            guard let n = fields[key].flatMap(Int.init), (0...999_999).contains(n) else { return nil }
            return n
        }
        let level = number("level")
        self.level = level
        online = number("online")
        bugs = number("bugs").flatMap { (1...999).contains($0) ? $0 : nil }
        if let grams = number("grams"), grams > 0 {
            let weight = grams < 1000 ? "\(grams) g" : String(format: "%.2f kg", Double(grams) / 1000)
            let morphs = ["Pearl", "Obsidian", "Gilded", "Static"]
            let morph = number("morph").flatMap { morphs.indices.contains($0) ? morphs[$0] : nil }
            fishing = Fishing(title: morph ?? "Landed", value: weight)
        } else if let fight = number("fight"), (1...2).contains(fight) {
            fishing = Fishing(title: "Hooked", value: fight == 2 ? "High tension" : "Fish on", warning: fight == 2)
        } else if let depth = number("depth"), depth <= 2 {
            let cadence = number("cadence")
            let value = cadence == 2 ? "Warning" : cadence == 1 ? "Sweet spot" : "Lure out"
            fishing = Fishing(title: ["Surface", "Midwater", "Bottom"][depth], value: value, warning: cadence == 2, depth: depth)
        } else if let derby = number("derby"), derby <= 100 {
            fishing = Fishing(title: "Derby", value: fields["reward"] == "1" ? "\(derby)% · Reward ready" : "\(derby)%", progress: derby)
        } else {
            fishing = nil
        }
        // The Album rounds up to minutes and can leave the same label on screen.
        // Keep a deadline for this active session without extending it every poll.
        if let minutes = fields["tide"].flatMap(Int.init), (-360...360).contains(minutes), minutes != 0 {
            lowTide = minutes > 0
            let end = elapsed + abs(minutes) * 60
            tideEnd = previous?.lowTide == lowTide ? min(previous?.tideEnd ?? end, end) : end
        } else {
            lowTide = previous?.lowTide ?? false
            tideEnd = previous?.tideEnd.flatMap { $0 > elapsed ? $0 : nil }
        }
        let percent = fields["progress"].flatMap(Double.init)
        progress = percent.flatMap { level != nil && (0...100).contains($0) ? $0 : nil }
        golden = fields["gold"].flatMap { $0.wholeMatch(of: /[0-9]{1,2}:[0-5][0-9]/) == nil ? nil : $0 }
        upcoming = fields["soon"] == "1"
        self.elapsed = elapsed
        guard level != nil || online != nil || bugs != nil || golden != nil || fishing != nil ||
              (fields["tide"] != nil && tide != nil) || fields["playing"] == "1" else { return nil }
    }
}

// Only values that can be shown to someone facing the outside of the phone.
enum OuterContent: Equatable {
    struct LayerCard: Equatable {
        let handle: String
        let picture: CGImage?
        let totals: [String: Int]
        static let counters = ["Quests", "Beetles caught", "Fish", "Badges"]
    }
    struct Player: Equatable {
        let handle, badge, details: String
        var picture: CGImage?
    }
    struct Line: Equatable, Identifiable {
        let id, handle, text, reactions: String
        var picture: CGImage?

        init(_ message: Message) {
            id = message.id
            handle = message.handle
            text = String(message.summary.prefix(160))
            reactions = message.reactions.prefix(5).map { "\($0.emoji) \($0.count)" }.joined(separator: "  ")
        }
    }
    case chat([Line], layer: LayerSnapshot? = nil)
    case layer(LayerSnapshot?, card: LayerCard? = nil)
    case play([Line], timers: [BeetleAction: Date]?)
    case who([Player], until: Date)
    case clock
    case profile(String, picture: CGImage? = nil)
    case beetle(level: Int?, xp: Int?, shelf: Int?, timers: [BeetleAction: Date]?)
}

enum TerminalTheme: String, CaseIterable {
    case remilia, classic, sakura, amber, ice, oled

    var title: String { self == .oled ? "OLED" : rawValue.capitalized }
}

enum Mode: String, CaseIterable { case auto = "Auto", terminal = "Terminal", flex = "Flex", book = "Book" }

struct StatusEdge: Equatable {
    let width: CGFloat
    let bottom: CGFloat
    let leading: Bool

    static func edge(in size: CGSize, regions: [CGRect]) -> StatusEdge? {
        // Only reclaim the space below a side-mounted status area.
        let side = regions.filter {
            $0.minY <= 1 && $0.maxY > 0 && $0.width >= 44 && $0.width < size.width / 3 &&
                ($0.minX <= 1 || $0.maxX >= size.width - 1)
        }.max { $0.width < $1.width }
        guard let side, size.height - side.maxY >= 170 else { return nil }
        let leading = side.minX <= 1
        let width = leading ? side.maxX : size.width - side.minX
        return StatusEdge(width: width, bottom: side.maxY, leading: leading)
    }
}

struct Panels {
    let mode: Mode
    let first: CGRect
    let second: CGRect

    init(_ size: CGSize, division: CGRect?, preference: Mode) {
        let bounds = CGRect(origin: .zero, size: size)
        let gap = division?.intersection(bounds)
        let split = gap.flatMap { $0.isNull ? nil : $0 }
        var layout = preference
        if let division, split != nil {
            layout = division.width > division.height ? .flex : .book
        }
        var primary = bounds
        var secondary = CGRect.zero
        if layout == .book && (size.width >= 540 || split != nil) {
            let cut = split ?? CGRect(x: size.width / 2 - 1, y: 0, width: 2, height: size.height)
            primary.size.width = cut.minX
            secondary = CGRect(x: cut.maxX, y: 0, width: size.width - cut.maxX, height: size.height)
            if min(primary.width, secondary.width) < 235 {
                primary = primary.width >= secondary.width ? primary : secondary
                secondary = .zero
            }
        } else if layout == .flex && (size.height >= 330 || split != nil) {
            let cut = split ?? CGRect(x: 0, y: size.height / 2 - 20, width: size.width, height: 40)
            primary.size.height = cut.minY
            secondary = CGRect(x: 0, y: cut.maxY, width: size.width, height: size.height - cut.maxY)
            if min(primary.height, secondary.height) < 145 {
                primary = primary.height >= secondary.height ? primary : secondary
                secondary = .zero
            }
        }
        first = primary
        second = secondary
        mode = secondary.isEmpty ? .terminal : layout
    }
}

struct CommandTip: Identifiable {
    let id: String
    let detail: String
    let example: String
    let opens: Bool
    var input: String { id == "/roll" ? "/roll 6" : id }

    init(_ command: String, _ detail: String, _ example: String = "", opens: Bool = false) {
        id = command
        self.detail = detail
        self.example = example
        self.opens = opens
    }

    typealias Section = (title: String, tips: [CommandTip])
    static let sections: [Section] = [
        ("Global chat", [
            .init("/flip", "Your phone picks heads or tails, 50/50. Send the result to global chat.", "flips a coin: heads"),
            .init("/roll", "Roll dice in chat. Use /roll 6 for a six-sided die or /roll alone for 1–100.", "/roll 6  →  rolls 4 (1-6)"),
            .init("/shrug", "Post a shrug by itself or after your message.", "/shrug gg  →  gg ¯\\_(ツ)_/¯"),
            .init("/r", "Swipe right to reply or name a speaker. While scrolled up, tap @ to jump to new mentions and replies. Also /reply.", "/r ~iris game tonight?"),
            .init("/react", "Toggle a reaction on the selected or latest message. Pick 1–5 in order.", "1 😹  2 🤍  3 👍  4 😮  5 🔥"),
            .init("//", "Send a literal slash instead of running a command.", "//help  →  /help")
        ]),
        ("Arcade", [
            .init("/play", "Open Layer 777 beside chat. The controller button does the same.", opens: true),
            .init("/games", "Browse the arcade and star a favorite. Use /play with a game name and optional room code.", "/play saloon 4NHVM", opens: true),
            .init("/draw", "Seven Draw. Call higher or lower. Get seven hits before two misses. Offline.", opens: true),
            .init("/daily", "Today's Glowbug puzzle. Keep a streak going. Resets at midnight UTC.", opens: true),
            .init("/glow", "Slide to collect every light. Resume your saved puzzle or try another of 24 boards.", opens: true)
        ]),
        ("BeetleGame", [
            .init("/bba", "Open Sneed’s BeetleBoy Advance for recipes, crafting and the Beetledex. Shares Layer’s game login.", opens: true),
            .init("/patches", "Read the latest Layer 777 patch notes and player count.", opens: true),
            .init("/typing", "Find Layer’s opt-in live typing setting. 7CLI drafts stay private.", opens: true),
            .init("/cd", "Tap the beetle beside the controller to see claims, cooldowns and inventory. Also /cooldowns.", opens: true),
            .init("/inventory", "See your beetles, items, level and XP. Also /inv.", opens: true),
            .init("/claim", "Try to catch a beetle when the timer is ready."),
            .init("/hunt", "Run a hunt and see your rewards."),
            .init("/ubc", "Claim UBC cheese. Also /cheese."),
            .init("/junk", "Use the Junk Faucet. Also /faucet."),
            .init("/trophy", "View your trophy shelf or add a handle for theirs. Also /beetle.", "/trophy ~iris")
        ]),
        ("People & history", [
            .init("/mentions", "Read mentions and replies in loaded chat, newest first. Tap a message to see it in context.", opens: true),
            .init("/who", "See activity, open slots and time in game. Joinable rooms come first. Pull down to refresh or tap a handle to reply.", opens: true),
            .init("/find", "Search loaded chat by text or handle. Clear the search to see all messages.", "/find ~iris", opens: true),
            .init("/older", "Load an earlier page of chat."),
            .init("/mute", "Hide a speaker on this phone.", "/mute ~iris"),
            .init("/unmute", "Show a speaker again.", "/unmute ~iris"),
            .init("/muted", "See muted speakers and tap a name to unmute.", opens: true)
        ]),
        ("Your terminal", (OuterMode.supported ? [
            CommandTip("/outer", "Duo cover. Choose auto, layer, play, chat, who, beetle, profile, clock or off. Requires the camera while active.", "/outer layer")
        ] : []) + [
            .init("/theme", "Preview Remilia, Classic, Sakura, Amber, Ice and OLED. Change chat size or hide timestamps.", "/theme amber", opens: true),
            .init("/presence", "Show your public 7CLI tag on 777 with on. Hide it with off. This phone remembers your choice per account.", "/presence off"),
            .init("/logout", "Ask to sign out of 777 on this phone.")
        ]),
        ("777 games", Arcade.webGames.map {
            if $0 == .layer {
                return CommandTip("/play layer", "Play Layer 777 with chat. Use … for Game first, Flex split, overlay or screenshot mode. Hold the bubble for controls. ↵ quick replies send immediately. Also /layer777.", "/layer")
            }
            if $0 == .remijong {
                return CommandTip("/play remijong", "Riichi Mahjong in RemiJong. Play solo, ranked or with friends. Also /remijong.", "/mahjong")
            }
            return CommandTip("/play " + $0.rawValue, "Open " + $0.title + " in the in-app browser.")
        })
    ]

    static func matching(_ query: String) -> [Section] {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !term.isEmpty else { return sections }
        return sections.compactMap { section in
            let tips = section.tips.filter { tip in
                [section.title, tip.id, tip.detail, tip.example].contains { $0.localizedCaseInsensitiveContains(term) }
            }
            return tips.isEmpty ? nil : (section.title, tips)
        }
    }
}
