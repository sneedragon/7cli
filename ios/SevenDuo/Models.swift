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

    var joinURL: URL? {
        if let party, party.count == 2, party[0] >= party[1] { return nil }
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

struct Locations: Decodable {
    let `where`: [String: [Tag]]
}

struct Author: Decodable, Equatable {
    let handle: String?
    let username: String?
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

    var link: URL? {
        guard let raw = url ?? thumbnail_url,
              let result = URL(string: raw, relativeTo: URL(string: "https://www.remilia.net/"))?.absoluteURL,
              result.scheme == "https", result.host != nil,
              result.user == nil, result.password == nil else { return nil }
        return result
    }
}

struct Message: Decodable, Identifiable, Equatable {
    let id: String
    let handle: String
    let text: String
    let date: Date?
    let reply: String?
    let reactions: [Reaction]
    let media: [Media]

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
        text = try box.decodeIfPresent(String.self, forKey: .text) ?? ""
        reply = identifier(.reply_to_id)
        reactions = (try box.decodeIfPresent([Reaction].self, forKey: .reactions) ?? []).filter { $0.count > 0 }
        media = try box.decodeIfPresent([Media].self, forKey: .media) ?? []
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

func outgoingText(_ input: String) throws -> String {
    let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
    guard trimmed.hasPrefix("/") else { return trimmed }
    if trimmed.hasPrefix("//") { return String(trimmed.dropFirst()) }
    let pieces = trimmed.split(maxSplits: 1, whereSeparator: \.isWhitespace)
    let rest = pieces.count > 1 ? String(pieces[1]) : ""
    switch pieces[0].lowercased() {
    case "/flip": return "flips a coin: " + (Bool.random() ? "heads" : "tails")
    case "/roll":
        let max = min(1_000_000, Swift.max(2, Int(rest) ?? 100))
        return "rolls \(Int.random(in: 1...max)) (1-\(max))"
    case "/shrug": return (rest.isEmpty ? "" : rest + " ") + "¯\\_(ツ)_/¯"
    default: throw ChatError.command
    }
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
            .init("/r", "Reply to a selected message or name a speaker. Also /reply.", "/r ~iris game tonight?"),
            .init("/react", "Toggle a reaction on the selected or latest message. Pick 1–5 in order.", "1 😹  2 🤍  3 👍  4 😮  5 🔥"),
            .init("//", "Send a literal slash instead of running a command.", "//help  →  /help")
        ]),
        ("Arcade", [
            .init("/play", "Open the game list. Also /games. Star a favorite or use a room code for SALOON, SPIDERTAG, RadOps or RadZombies.", "/play saloon 4NHVM", opens: true),
            .init("/draw", "Seven Draw. Call higher or lower. Get seven hits before two misses. Offline.", opens: true),
            .init("/daily", "Today's Glowbug puzzle. Keep a streak going. Resets at midnight UTC.", opens: true),
            .init("/glow", "Slide to collect every light. Resume your saved puzzle or try another of 24 boards.", opens: true)
        ]),
        ("BeetleGame", [
            .init("/cd", "Check cooldown timers before you hunt or claim. Also /cooldowns.", opens: true),
            .init("/inventory", "See your beetles, items, level and XP. Also /inv.", opens: true),
            .init("/claim", "Try to catch a beetle when the timer is ready."),
            .init("/hunt", "Run a hunt and see your rewards."),
            .init("/ubc", "Claim UBC cheese. Also /cheese."),
            .init("/junk", "Use the Junk Faucet. Also /faucet."),
            .init("/trophy", "View your trophy shelf or add a handle for theirs. Also /beetle.", "/trophy ~iris")
        ]),
        ("People & history", [
            .init("/who", "See recent speakers. Tap Join beside an available game to open its invite.", opens: true),
            .init("/find", "Search loaded chat by text or handle. Clear the search to see all messages.", "/find ~iris", opens: true),
            .init("/older", "Load an earlier page of chat."),
            .init("/mute", "Hide a speaker on this phone.", "/mute ~iris"),
            .init("/unmute", "Show a speaker again.", "/unmute ~iris"),
            .init("/muted", "See muted speakers and tap a name to unmute.", opens: true)
        ]),
        ("Your terminal", [
            .init("/theme", "Preview Remilia, Classic, Sakura, Amber, Ice and OLED. Change chat size or hide timestamps.", "/theme amber", opens: true),
            .init("/presence", "Show your public 7CLI tag on 777 with on. Hide it with off.", "/presence off"),
            .init("/logout", "Ask to sign out of 777 on this phone.")
        ]),
        ("Web games", Arcade.allCases.filter { $0.url != nil }.map {
            if $0 == .layer {
                return CommandTip("/play layer", "Play Layer 777 beside chat on the unfolded Duo. Drag the divider to resize or choose Flex split in the menu. Also /layer777.", "/layer")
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
