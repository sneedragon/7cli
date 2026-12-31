import Foundation

enum Arcade: String, Identifiable, CaseIterable {
    case games, draw, glow, daily, layer, bba
    case remijong, toybox, remipaint, beetlemon, miladykart
    case saloon, radtap, radzombies, radops, radpayne, shitbox, spidertag
    case bitcorn, retardio, solscape

    // Only games listed on 777. Older shortcuts and BeetleBoy still open directly.
    static let webGames: [Arcade] = [
        .layer, .remijong, .toybox, .remipaint, .beetlemon, .miladykart,
        .saloon, .radtap, .radzombies, .radpayne, .shitbox, .spidertag
    ]

    static func webGames(pinned: String) -> [Arcade] {
        guard let pin = webGames.first(where: { $0.rawValue == pinned }) else { return webGames }
        return [pin] + webGames.filter { $0 != pin }
    }

    init?(command: String, arguments: [Substring] = []) {
        let name: String
        if command == "/play" || command == "/games" {
            guard arguments.count <= 2 else { return nil }
            name = arguments.first?.lowercased() ?? (command == "/play" ? "layer" : "games")
        } else {
            guard arguments.isEmpty else { return nil }
            name = String(command.dropFirst())
        }
        switch name {
        case "layer777": self = .layer
        case "beetleboy": self = .bba
        case "mahjong": self = .remijong
        default: self.init(rawValue: name)
        }
    }

    var id: Self { self }
    var title: String {
        switch self {
        case .games: "Arcade"
        case .draw: "Seven Draw"
        case .radops: "RadOps"
        case .bitcorn: "Bitcorn"
        case .retardio: "Retardio Survivors"
        case .solscape: "Solscape Survivors"
        case .glow: "Glowbug"
        case .daily: "Daily Glow"
        case .layer: "Layer 777"
        case .bba: "BeetleBoy Advance"
        case .remijong: "RemiJong"
        case .toybox: "ToyBox"
        case .remipaint: "RemiPaint"
        case .beetlemon: "Beetlemon"
        case .miladykart: "MiladyKart"
        case .saloon: "SALOON"
        case .radtap: "RADTAP"
        case .radzombies: "RadZombies"
        case .radpayne: "RadPayne"
        case .shitbox: "SHITBOX"
        case .spidertag: "SPIDERTAG"
        }
    }

    static func allowsLayerNavigation(_ url: URL) -> Bool {
        guard url.scheme == "https", url.user == nil, url.password == nil,
              url.port == nil || url.port == 443, let host = url.host?.lowercased() else { return false }
        return host == layer.url?.host || host == "www.remilia.net" || host == "remilia.net"
    }

    var url: URL? {
        switch self {
        case .games, .draw, .glow, .daily: nil
        case .layer: URL(string: "https://remilia.sevensevenseven.net/")
        case .bba: Arcade.layer.url?.appending(path: "beetle", directoryHint: .isDirectory)
        case .remijong: URL(string: "https://jong.zorp.it/")
        case .toybox: URL(string: "https://toybox.zorp.it/")
        case .remipaint: URL(string: "https://remipaint.net/")
        case .beetlemon, .miladykart: URL(string: "https://www.miladyspace.com/\(rawValue)/")
        case .bitcorn: URL(string: "https://bitcorn.lol/")
        case .retardio, .solscape: URL(string: "https://\(rawValue).survivors.lol/")
        case .saloon: URL(string: "https://saloon.cards/")
        default: URL(string: "https://\(rawValue).vyvanse.beer/")
        }
    }
}

enum LayerKey: String {
    case left = "ArrowLeft", right = "ArrowRight", up = "ArrowUp", down = "ArrowDown"
    case use = "e", bag = "b", map = "m"

    static func directions(at offset: CGSize) -> Set<LayerKey> {
        let x = offset.width, y = offset.height
        let distance = max(abs(x), abs(y))
        guard distance >= 16 else { return [] }
        var keys = Set<LayerKey>()
        if abs(x) >= distance * 0.45 { keys.insert(x < 0 ? .left : .right) }
        if abs(y) >= distance * 0.45 { keys.insert(y < 0 ? .up : .down) }
        return keys
    }

    static func allowsInput(_ url: URL) -> Bool {
        Arcade.allowsLayerNavigation(url) && url.host?.lowercased() == Arcade.layer.url?.host
    }
}

enum LayerDisplay: String, Codable { case split, overlay, bubble }

struct LayerHUD: Codable, Equatable {
    enum Dock: String, Codable, CaseIterable { case auto, left, center, right }
    var bar = Dock.auto
    var notes = Dock.auto
    var inset = 0
    var positions: [String: CGPoint]?

    // Only these selectors can be styled, even if the saved preferences change.
    static let groups = [
        "Status": ">.hud-topbar>.purse.hud-pod", "World": ">.hud-topbar>.hud-world.hud-pod",
        "Top row": ">.hud-topbar", "Hotbar": ">.hud>.hud-console.hud-pod",
        "Side bar": ">.hud>.hud-console>.bar",
        "Buttons": ">.hud>.tpad", "Alerts": ">.toasts", "Events": ">.events",
        "Stick": ">.stick:has(>canvas.base)", "Hints": ">.padhint", "Quick settings": ">.qp",
        "Emotes": ">.hud>.emotes", "Preview": ">.hud>.peek", "Fill": ">.hud>.fill",
        "Fishing": ">.fightrig", "Reel": ">.spindock", "Shouts": ">.shoutbar",
        "Zone": ">.zone", "Announcement": ">.ann", "Tricks": ">.skline",
        "Radio": ">.hud .carradio", "Throw": ">.hud .toss"
    ]

    // Tablet mode reparents the action keys from the console into the world bar.
    static let buttons: [String: String] = {
        let purse = ">.hud-topbar>.purse>", world = ">.hud-topbar>.hud-world>"
        let actions = " :is(.hud-world,.hud-console)>.acts>"
        var keys = [
            "Menu": purse + ".menukey", "Bell": purse + ".bell", "Settings": purse + ".gear",
            "Stars": purse + ".starkey", "Online": purse + ".count-on:not(.where)",
            "Level": purse + ".lv", "Time": purse + ".clock", "Report": purse + ".bugkey",
            "Effects": purse + ".fxs", "Location": purse + ".where",
            "Map": world + "[data-act=map]", "Lights": world + "[data-act=lights]", "Players": world + ".nearby",
            "Bag": actions + "[data-act=bag]", "Chat": actions + ".chatbtn", "Faces": actions + "[data-act=faces]",
            "Tool": actions + ".toolkey", "Mail": actions + ".mailbtn", "Quests": actions + "[data-act=quests]",
            "Album": actions + "[data-act=album]", "Use": ">.hud .ctx>.usekey"
        ]
        for n in 1...9 { keys["Slot \(n)"] = ">.hud>.hud-console>.bar>.slot[data-act=slot\(n)]" }
        return keys
    }()

    static let targets = groups.merging(buttons) { group, _ in group }

    // Moved ancestors must not establish a containing block for their fixed children.
    static let containers = ["Status", "World", "Hotbar", "Top row", "Buttons", "Side bar"]
    static let containerSelector = containers.compactMap { groups[$0].map { "body" + $0 } }.joined(separator: ",")

    static let centered: Set<String> = [
        "Fishing", "Reel", "Shouts", "Zone", "Announcement", "Tricks"
    ]

    func freePositions(_ scope: String) -> String {
        guard let positions else { return "" }
        var rules = ""
        for name in positions.keys.sorted() {
            guard let point = positions[name], let selector = Self.targets[name],
                  point.x.isFinite, point.y.isFinite else { continue }
            let x = min(1, max(0, point.x)) * 100, y = min(1, max(0, point.y)) * 100
            let target = scope + (name == "Side bar" ? ".m-phone" : "") + selector
            var rule = """
            \(target){position:fixed!important;inset:auto!important;margin:0!important;
              box-sizing:border-box!important;max-width:calc(100% - var(--seven-side,0px))!important;
              left:calc((100% - var(--seven-side,0px)) * \(x/100))!important;top:\(y)%!important;
            """
            if Self.containers.contains(name) {
                rule += """
                margin-left:calc(var(--seven-w,0px) * \(-x/100))!important;
                margin-top:calc(var(--seven-h,0px) * \(-y/100))!important;
                width:\(name == "Buttons" ? "220px" : "max-content")!important;
                """
            } else {
                rule += "translate:-\(x)% -\(y)%!important;"
            }
            if Self.buttons[name] != nil {
                rule += "z-index:12!important;pointer-events:auto!important;"
                if !name.hasPrefix("Slot ") { rule += "width:max-content!important;" }
            }
            if Self.centered.contains(name) { rule += "transform:none!important;" }
            if name == "Alerts" {
                rule += "width:min(220px,65%)!important;min-height:36px!important;align-items:center!important;"
            }
            if name == "Stick" {
                // Layer uses the zone's bounding box for input and positions the knob itself while held.
                rule += "width:136px!important;height:128px!important;}\(target):not(.held)>canvas{"
                rule += "top:50%!important;left:50%!important;transform:translate(-50%,-50%)!important;"
            }
            rule += "}"
            if name == "Status" && positions["World"] == nil {
                rule += "\(scope)>.hud-topbar>.hud-world{margin-left:auto!important}"
            }
            // Layer combines the top corners on narrower panes. Keep its chrome on each detached pod.
            if name == "Status" || name == "World" {
                rule += """
                @media (max-width:699px) {
                  \(scope)>.hud-topbar{background:none!important;box-shadow:none!important;border:0!important;pointer-events:none!important}
                  \(scope)>.hud-topbar>.hud-pod{background:var(--plastic)!important;border-radius:10px!important;padding:4px!important;flex:none!important}
                }
                """
            }
            if name == "Side bar" {
                rule = "@media (orientation:landscape){\(rule)}"
            }
            if name == "Top row" { rule = "@media (max-width:699px){\(rule)}" }
            rules += rule + "\n"
        }
        return rules
    }

    // Fractions of available travel keep both edges reachable after a resize.
    static func position(_ frame: CGRect, in size: CGSize, by delta: CGSize = .zero) -> CGPoint {
        func fraction(_ offset: CGFloat, _ travel: CGFloat) -> CGFloat {
            travel > 0 ? min(1, max(0, offset / travel)) : 0
        }
        return CGPoint(x: fraction(frame.minX + delta.width, size.width - frame.width),
                       y: fraction(frame.minY + delta.height, size.height - frame.height))
    }

    static func centered(_ box: CGRect, at point: CGPoint, in size: CGSize) -> CGPoint {
        position(box, in: size, by: CGSize(width: point.x - box.midX, height: point.y - box.midY))
    }

    static func title(_ key: String, split: Bool) -> String {
        switch key {
        case "cover": "Cover"
        case "flex", "hingeFlex": split ? "Flex split" : "Flex"
        case "book": split ? "Book split" : "Book"
        default: split ? "Side by side" : "Unfolded"
        }
    }
}

struct LayerProfile: Codable {
    var fullHUD: LayerHUD?
    var splitHUD: LayerHUD?

    var display: LayerDisplay = .split
    var swapped = false
    var bubble = CGPoint(x: 1, y: 0.35)

    static func key(_ size: CGSize, division: CGRect?, flex: Bool) -> String {
        if let division { return division.width > division.height ? "hingeFlex" : "book" }
        if size.width < 600 { return "cover" }
        return flex && size.height >= 360 ? "flex" : "open"
    }

    static func bubbleCenter(_ point: CGPoint, in size: CGSize, division: CGRect? = nil) -> CGPoint {
        var center = CGPoint(x: 47 + max(0, size.width - 94) * min(1, max(0, point.x)),
                             y: 32 + max(0, size.height - 64) * min(1, max(0, point.y)))
        guard let fold = division else { return center }
        func snap(_ value: CGFloat, before: CGFloat, after: CGFloat, inset: CGFloat, length: CGFloat) -> CGFloat {
            let low = before - inset, high = after + inset
            guard low < value, value < high else { return value }
            if low < inset { return min(length - inset, high) }
            if high > length - inset { return low }
            return value - low < high - value ? low : high
        }
        if fold.width > fold.height {
            center.y = snap(center.y, before: fold.minY, after: fold.maxY, inset: 32, length: size.height)
        } else {
            center.x = snap(center.x, before: fold.minX, after: fold.maxX, inset: 47, length: size.width)
        }
        return center
    }

    mutating func moveBubble(by translation: CGSize, in size: CGSize) {
        bubble.x = min(1, max(0, bubble.x + translation.width / max(1, size.width - 94)))
        bubble.y = min(1, max(0, bubble.y + translation.height / max(1, size.height - 64)))
    }
}

struct LayerLayout {
    let game: CGRect
    let chat: CGRect
    let divider: CGRect
    let stacked: Bool
    let swapped: Bool
    private var startCut: CGFloat = 0
    private static let gap: CGFloat = 8

    init(_ size: CGSize, division: CGRect?, flex: Bool = false,
         sideShare: Double? = nil, flexShare: Double? = nil, drag: CGSize = .zero, swapped: Bool = false) {
        self.swapped = swapped
        var area = size
        if let division {
            let panels = Panels(size, division: division, preference: .terminal)
            // A keyboard covering the lower half leaves room for both panes above the hinge.
            if division.width > division.height && size.height - division.maxY < 180 && division.minY > 0 {
                area.height = min(size.height, division.minY)
            } else {
                let flip = swapped && !panels.second.isEmpty
                game = flip ? panels.second : panels.first
                chat = flip ? panels.first : panels.second
                stacked = panels.mode == .flex
                divider = .zero
                return
            }
        }

        stacked = flex && division == nil && area.height >= 360
        let bounds = CGRect(origin: .zero, size: area)
        guard area.width >= 600 else {
            game = bounds
            chat = .zero
            divider = .zero
            return
        }
        let edge: CGRectEdge = stacked ? (swapped ? .maxYEdge : .minYEdge) : (swapped ? .maxXEdge : .minXEdge)
        let span = (stacked ? area.height : area.width) - Self.gap
        let initial = stacked ? span / 2 : span - min(410, max(280, area.width * 0.4))
        let saved = stacked ? flexShare : sideShare
        startCut = Self.clamp((saved.map { span * $0 } ?? initial).rounded(), span: span, stacked: stacked)
        let position = startCut + (stacked ? drag.height : drag.width) * (swapped ? -1 : 1)
        let cut = Self.clamp(position.rounded(), span: span, stacked: stacked)
        let (first, rest) = bounds.divided(atDistance: cut, from: edge)
        game = first
        (divider, chat) = rest.divided(atDistance: Self.gap, from: edge)
    }

    private static func clamp(_ value: CGFloat, span: CGFloat, stacked: Bool) -> CGFloat {
        min(span - (stacked ? 180 : 235), max(stacked ? 160 : 304, value))
    }

    private var span: CGFloat { stacked ? game.height + chat.height : game.width + chat.width }
    var share: CGFloat { (stacked ? game.height : game.width) / span }

    func steppedShare(_ delta: CGFloat) -> Double {
        Self.clamp((share + delta) * span, span: span, stacked: stacked) / span
    }

    func adjustedShare(by drag: CGSize) -> Double {
        let position = startCut + (stacked ? drag.height : drag.width) * (swapped ? -1 : 1)
        return Self.clamp(position.rounded(), span: span, stacked: stacked) / span
    }

    func chatFrame(in size: CGSize, overlay: Bool, keyboardTop: CGFloat?) -> CGRect {
        let height = max(0, min(size.height, keyboardTop ?? size.height))
        var visible = CGRect(x: 0, y: 0, width: size.width, height: height)
        if divider.isEmpty {
            // Keep the whole terminal on one physical panel, including in overlay mode.
            let pane = chat.isEmpty ? game : chat
            let lift = stacked && !swapped && height < pane.minY + 180
            visible = visible.intersection(lift ? game : pane)
            if visible.isNull { return .zero }
            if lift && !overlay { return visible.divided(atDistance: min(240, visible.height), from: .maxYEdge).slice }
            if !overlay { return visible }
        }
        if overlay {
            let width = min(visible.width, max(264, min(350, size.width * 0.4)))
            let tall = min(visible.height, max(300, height * 0.73))
            return CGRect(x: swapped ? visible.minX : visible.maxX - width, y: visible.maxY - tall, width: width, height: tall)
        }
        // Lift only chat above the keyboard. Leave the game's viewport alone.
        var frame = chat
        if frame.maxY > height {
            frame.origin.y = max(0, min(frame.minY, height - 240))
            frame.size.height = height - frame.minY
        }
        return frame
    }
}

struct GameRoom: Identifiable {
    let id: URL

    init?(_ game: Arcade, code: String) {
        guard [.saloon, .spidertag, .radops, .radzombies].contains(game),
              code.wholeMatch(of: /[A-HJKMNP-Za-hjkmnp-z2-9]{5}/) != nil,
              let base = game.url else { return nil }
        var query = [URLQueryItem(name: "room", value: code.uppercased())]
        if game == .spidertag { query.insert(URLQueryItem(name: "tag", value: nil), at: 0) }
        id = base.appending(queryItems: query)
    }
}

struct SevenDraw {
    enum Result { case hit, miss, tie }
    private let deck: [Int]
    private(set) var index = 0
    private(set) var hits = 0
    private(set) var misses = 0
    private(set) var result: Result?

    init(deck: [Int] = Array(0..<52).shuffled()) {
        self.deck = deck
    }

    var card: Int { deck[index] }
    var previous: Int? { index > 0 ? deck[index - 1] : nil }
    var won: Bool { hits == 7 }
    var finished: Bool { won || misses == 2 }

    mutating func call(higher: Bool) {
        guard !finished, index + 1 < deck.count else { return }
        let rank = card % 13
        index += 1
        if rank == card % 13 {
            result = .tie
        } else if (card % 13 > rank) == higher {
            result = .hit
            hits += 1
        } else {
            result = .miss
            misses += 1
        }
    }
}

struct GlowRun {
    enum Direction: Int, CaseIterable { case left, up, down, right }
    struct Position: Hashable {
        var bug: Int
        var lights: Set<Int>
    }

    static let boards = [
        "*..*../....#./.#.#../@....*/....../....#.",
        "*.*..#/...#.#/..*#../....@./....../.#....",
        "@....*/....../...#../.*..#./#...../#..*..",
        "##..#./#..#../....*./*##@../...#../.....*",
        "...*.*/.#*.../.....#/....../..#.@./.#.#..",
        "..**#*/.#..../..#.../...#../.#..#*/..@...",
        "*...../..*.../.@.#../#...#./...##./..*.*.",
        "..#*../....../.*..../#.*.../..#..#/#..@.*",
        ".#..##/...*../#.*.../...#../*@.#../*.....",
        "...*../....##/....../...**@/##..../*.....",
        "#...*@/....../..*#../.#.##./...#*./..##.*",
        "*...../#..#../....../.#.*../.@..../.*#**.",
        "*.##../.@..../.....*/.....*/...*##/.#*.#.",
        "*##.../...##@/#...../....**/##*#../...#*.",
        "....*#/##..../....*./*##..@/*..##./*#....",
        "*...#./.*..../.#..*./...#../..#.*#/.@*...",
        ".##..*/...#../#...**/.*#.##/@..#.*/#.....",
        ".*..#./....#./....#*/#*..../#.#*.*/*.#.@#",
        "*@...#/....**/###..*/#*...#/.....#/*#....",
        ".#*.../*#.@../.....*/#*.*.#/..##../*...#.",
        "..*.../.#...*/..*.##/...#*./@...#./.*#..*",
        "*.#.../..#.../.@..../#..*#*/*..##./.#.**#",
        ".....*/.*##**/##*..#/#.#.../.....*/.@...#",
        "..#..*/..*.##/...#../#..*../*...#*/...@*.",
    ]
    static var today: Int { Int(Date.now.timeIntervalSince1970 / 86400) }
    let day: Int?
    let level: Int
    let walls: Set<Int>
    let total: Int
    private(set) var position: Position
    private var history: [(Position, Direction)] = []
    var moves: Int { history.count }
    var cleared: Bool { position.lights.isEmpty }
    var save: String { String(day ?? level) + "/" + history.map { String($0.1.rawValue) }.joined() }

    init(level: Int = 0, day: Int? = nil) {
        self.day = day
        let index = day.map { ($0 % Self.boards.count) * 7 % Self.boards.count } ?? level
        self.level = Self.boards.indices.contains(index) ? index : 0
        var cells = Array(Self.boards[self.level].filter { $0 != "/" })
        // Cycle through all eight grid symmetries without changing the optimal route length.
        if let day {
            let variant = (day / Self.boards.count) % 8
            if variant >= 4 { cells = (0..<36).map { cells[$0 / 6 * 6 + 5 - $0 % 6] } }
            for _ in 0..<(variant & 3) {
                cells = (0..<36).map { cells[(5 - $0 % 6) * 6 + $0 / 6] }
            }
        }
        walls = Set(cells.indices.filter { cells[$0] == "#" })
        position = Position(bug: cells.firstIndex(of: "@")!, lights: Set(cells.indices.filter { cells[$0] == "*" }))
        total = position.lights.count
    }

    init(saved: String, day: Int? = nil) {
        let parts = saved.split(separator: "/", maxSplits: 1, omittingEmptySubsequences: false)
        let id = parts.first.flatMap { Int($0) }
        self.init(level: id ?? 0, day: day)
        guard parts.count == 2, id == (day ?? level) else { return }
        for digit in parts[1] {
            guard let n = digit.wholeNumberValue, let direction = Direction(rawValue: n) else { break }
            slide(direction)
        }
    }

    private func destination(_ from: Position, _ direction: Direction) -> Position {
        var next = from
        while true {
            let i = next.bug
            let target: Int
            switch direction {
            case .left: target = i % 6 == 0 ? -1 : i - 1
            case .right: target = i % 6 == 5 ? -1 : i + 1
            case .up: target = i - 6
            case .down: target = i + 6
            }
            guard (0..<36).contains(target), !walls.contains(target) else { return next }
            next.bug = target
            next.lights.remove(target)
        }
    }

    mutating func slide(_ direction: Direction) {
        guard !cleared else { return }
        let next = destination(position, direction)
        guard next != position else { return }
        history.append((position, direction))
        position = next
    }

    mutating func undo() {
        if let previous = history.popLast() { position = previous.0 }
    }

    // Breadth-first search gives both par and a helpful next move after a detour.
    func solution() -> [Direction] {
        var queue: [(Position, [Direction])] = [(position, [])]
        var seen: Set = [position]
        var i = 0
        while i < queue.count {
            let (state, path) = queue[i]
            if state.lights.isEmpty { return path }
            for direction in Direction.allCases {
                let next = destination(state, direction)
                if seen.insert(next).inserted { queue.append((next, path + [direction])) }
            }
            i += 1
        }
        return []
    }
}

struct GlowStreak: Codable {
    var lastDay: Int?
    var count = 0
    var best = 0

    mutating func finish(day: Int, moves: Int) {
        if lastDay == day {
            best = min(best, moves)
        } else if lastDay == nil || day > (lastDay ?? day) {
            count = lastDay == day - 1 ? count + 1 : 1
            lastDay = day
            best = moves
        }
    }

    func current(on day: Int) -> Int {
        lastDay == day || lastDay == day - 1 ? count : 0
    }
}
