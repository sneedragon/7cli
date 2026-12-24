import Foundation
import CoreGraphics

private final class Mock: URLProtocol, @unchecked Sendable {
    static let responses = Queue()
    struct Exchange {
        let path: String
        let auth: String?
        let hold: Bool
        let status: Int
        let json: String
        let body: [String: Any]?
        init(_ path: String, _ auth: String?, _ json: String, _ status: Int = 200, hold: Bool = false, body: [String: Any]? = nil) {
            self.hold = hold
            self.path = path
            self.auth = auth
            self.json = json
            self.status = status
            self.body = body
        }
    }
    final class Queue: @unchecked Sendable {
        let lock = NSLock()
        private var items = [Exchange]()
        private var pending: (() -> Void)?
        var held: Bool { lock.withLock { pending != nil } }
        func hold(_ finish: @escaping () -> Void) { lock.withLock { pending = finish } }
        func release() {
            let finish = lock.withLock { let f = pending; pending = nil; return f }
            finish!()
        }
        func add(_ batch: [Exchange]) { lock.withLock { items += batch } }
        func pop() -> Exchange { lock.withLock { items.removeFirst() } }
        func check() { lock.withLock { precondition(items.isEmpty) } }
    }
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        let e = Mock.responses.pop()
        let url = request.url!
        let host = e.path.hasPrefix("/api/v1/") ? "www.remilia.net" : "sevensevenseven.net"
        precondition(url.absoluteString == "https://" + host + e.path)
        precondition(request.value(forHTTPHeaderField: "Authorization") == e.auth.map { "Bearer " + $0 })
        if let body = e.body {
            precondition(request.httpMethod == "POST")
            let input = request.httpBodyStream ?? InputStream(data: request.httpBody!)
            input.open()
            defer { input.close() }
            let actual = try! JSONSerialization.jsonObject(with: input) as! NSDictionary
            if let choices = body["text"] as? [String] {
                precondition(actual.count == 1 && choices.contains(actual["text"] as? String ?? ""))
            } else { precondition(actual.isEqual(to: body)) }
        } else { precondition(request.httpMethod == "GET") }
        if e.hold { Mock.responses.hold { self.respond(e) } }
        else { respond(e) }
    }
    private func respond(_ e: Exchange) {
        client!.urlProtocol(self, didReceive: HTTPURLResponse(url: request.url!, statusCode: e.status,
            httpVersion: nil, headerFields: nil)!, cacheStoragePolicy: .notAllowed)
        client!.urlProtocol(self, didLoad: Data(e.json.utf8))
        client!.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

@main struct Contracts {
    @MainActor static func main() async throws {
        let payload = #"{"where":{"alice":[{"tag":"RADZ","url":"https://game.test/","join":"?room=4NHVM","party":[1,2]},{"tag":"777"}]}}"#
        let games = try JSONDecoder().decode(Locations.self, from: Data(payload.utf8)).where["alice"]!
        var invite = games[0]
        precondition(invite.joinURL?.absoluteString == "https://game.test/?room=4NHVM" && games[1].joinURL == nil)
        invite.party = [2, 2]
        precondition(invite.joinURL == nil)
        invite.party = nil
        invite.join = "https://game.test/play"
        precondition(invite.joinURL?.path == "/play")
        for bad in ["", "//bad.test", "https://game.test.evil/", "https://a@game.test", "http://game.test",
                    "https://game.test:8443", "javascript:alert(1)", "/\n", "\\bad.test"] {
            invite.join = bad
            precondition(invite.joinURL == nil)
        }
        let screen = CGSize(width: 626, height: 890)
        let flex = Panels(screen, division: CGRect(x: 0, y: 425, width: 626, height: 40), preference: .auto)
        precondition(flex.mode == .flex && flex.first.height == 425 && flex.second.height == 425)
        let book = Panels(.init(width: 890, height: 626),
                          division: CGRect(x: 419, y: 0, width: 28, height: 626), preference: .terminal)
        precondition(book.mode == .book && book.first.width == 419 && book.second.minX == 447)
        let keyboard = Panels(.init(width: 626, height: 470),
                              division: CGRect(x: 0, y: 425, width: 626, height: 40), preference: .auto)
        precondition(keyboard.first.maxY <= 425 && keyboard.second.isEmpty)
        precondition(Panels(.init(width: 466, height: 678), division: nil, preference: .auto).mode == .terminal)
        precondition(Panels(screen, division: nil, preference: .flex).second.minY == 465)
        let landscape = CGSize(width: 951, height: 635)
        for size in [screen, landscape, CGSize(width: 669, height: 482), CGSize(width: 951, height: 274)] {
            let layer = LayerLayout(size, division: nil)
            precondition(layer.game.width >= 338 && layer.chat.width >= 280)
            precondition(layer.game.maxX == layer.divider.minX && layer.divider.maxX == layer.chat.minX && layer.chat.maxX == size.width)
            precondition(layer.game.height == size.height && layer.chat.height == size.height)
        }
        let folded = LayerLayout(CGSize(width: 466, height: 678), division: nil)
        precondition(folded.game.width == 466 && folded.chat.isEmpty)
        let splitBook = LayerLayout(landscape, division: CGRect(x: 420, y: 0, width: 18, height: 635))
        precondition(splitBook.game.maxX == 420 && splitBook.chat.minX == 438)
        let splitFlex = LayerLayout(screen, division: CGRect(x: 0, y: 425, width: 626, height: 40))
        precondition(splitFlex.game == flex.first && splitFlex.chat == flex.second)
        precondition(splitFlex.divider.isEmpty && splitBook.divider.isEmpty && folded.divider.isEmpty)
        let wide = LayerLayout(landscape, division: nil)
        let dragged = wide.adjustedShare(at: CGPoint(x: 665, y: 0))
        let resized = LayerLayout(landscape, division: nil, sideShare: dragged)
        precondition(resized.divider.midX == 665 && resized.chat.width == 282)
        precondition(LayerLayout(landscape, division: nil, drag: CGPoint(x: 665, y: 0)).divider == resized.divider)
        precondition(wide.steppedShare(0.05) > wide.share && wide.steppedShare(-0.05) < wide.share)
        let manualFlex = LayerLayout(screen, division: nil, flex: true, sideShare: dragged, flexShare: 0.5)
        precondition(manualFlex.stacked && manualFlex.divider.midY == 445 && manualFlex.game.width == screen.width)
        precondition(manualFlex.game.maxY == manualFlex.divider.minY && manualFlex.divider.maxY == manualFlex.chat.minY)
        let moved = manualFlex.adjustedShare(at: CGPoint(x: 0, y: 555))
        precondition(LayerLayout(screen, division: nil, flex: true, flexShare: moved).game.height == 551)
        for x: CGFloat in [-1000, 0, 500, 1400] {
            let pt = CGPoint(x: x, y: x)
            let side = LayerLayout(landscape, division: nil, sideShare: wide.adjustedShare(at: pt))
            precondition(side.game.width >= 304 && side.chat.width >= 248 && side.chat.maxX == landscape.width)
            let stack = LayerLayout(screen, division: nil, flex: true, flexShare: manualFlex.adjustedShare(at: pt))
            precondition(stack.game.height >= 160 && stack.chat.height >= 180 && stack.chat.maxY == screen.height)
        }
        let limited = LayerLayout(.init(width: 951, height: 274), division: nil, flex: true)
        precondition(!limited.stacked && !limited.chat.isEmpty)
        let blockedFold = LayerLayout(.init(width: 626, height: 470), division: CGRect(x: 0, y: 425, width: 626, height: 40), flex: true)
        precondition(!blockedFold.stacked && blockedFold.game.maxY == 425 && blockedFold.chat.maxY == 425 && !blockedFold.chat.isEmpty)
        let hinge = LayerLayout(landscape, division: CGRect(x: 420, y: 0, width: 18, height: 635), flex: true, sideShare: 0.75)
        precondition(hinge.game == splitBook.game && hinge.chat == splitBook.chat)
        let flat = Panels(landscape, division: nil, preference: .auto)
        precondition(flat.mode == .terminal && flat.first.size == landscape && flat.second.isEmpty)
        let status = StatusEdge.edge(in: landscape, regions: [
            CGRect(x: 880, y: 24, width: 40, height: 88),
            CGRect(x: 867, y: 0, width: 84, height: 210)
        ])
        precondition(status == StatusEdge(width: 84, bottom: 210, leading: false))
        precondition(StatusEdge.edge(in: screen, regions: []) == nil)
        let left = CGRect(x: 0, y: 0, width: 84, height: 174)
        precondition(StatusEdge.edge(in: screen, regions: [left])?.leading == true)
        precondition(StatusEdge.edge(in: .init(width: 466, height: 282), regions: [left]) == nil)
        let cover = Panels(.init(width: 390, height: 635), division: nil, preference: .book)
        precondition(cover.mode == .terminal && cover.second.isEmpty)
        let short = Panels(.init(width: 390, height: 320), division: nil, preference: .flex)
        precondition(short.mode == .terminal && short.second.isEmpty)
        let manual = Panels(landscape, division: nil, preference: .book)
        precondition(manual.mode == .book && manual.first.width == manual.second.width)
        let narrow = Panels(screen, division: CGRect(x: 80, y: 0, width: 30, height: 890), preference: .auto)
        precondition(narrow.mode == .terminal && narrow.first.minX == 110 && narrow.first.maxX == screen.width)
        let outside = Panels(screen, division: CGRect(x: 0, y: 1100, width: 626, height: 40), preference: .auto)
        precondition(outside.first.size == screen && outside.mode == .terminal)
        for (i, board) in GlowRun.boards.enumerated() {
            precondition(board.components(separatedBy: "/").map { $0.count } == [6, 6, 6, 6, 6, 6])
            precondition(board.filter { $0 == "@" }.count == 1)
            var run = GlowRun(level: i)
            let start = run.position
            let path = run.solution()
            precondition(!path.isEmpty)
            for turn in path { run.slide(turn) }
            precondition(run.cleared && run.moves == path.count)
            run.slide(.up)
            precondition(run.moves == path.count)
            var restored = GlowRun(saved: run.save)
            precondition(restored.cleared && restored.position == run.position && restored.level == i)
            for _ in path { restored.undo() }
            precondition(restored.position == start && restored.moves == 0)
        }
        precondition(GlowRun(saved: "").save == "0/")
        for day in 21000..<(21000 + GlowRun.boards.count * 8) {
            var daily = GlowRun(saved: "", day: day)
            let path = daily.solution()
            precondition(path.count == GlowRun(level: daily.level).solution().count)
            for turn in path { daily.slide(turn) }
            precondition(daily.cleared && GlowRun(saved: daily.save, day: day).cleared)
            precondition(GlowRun(saved: daily.save, day: day + 1).moves == 0)
        }
        var streak = GlowStreak()
        streak.finish(day: 30, moves: 9)
        streak.finish(day: 30, moves: 7)
        streak.finish(day: 30, moves: 8)
        precondition(streak.current(on: 31) == 1 && streak.best == 7)
        streak.finish(day: 31, moves: 12)
        precondition(streak.current(on: 31) == 2 && streak.best == 12 && streak.current(on: 33) == 0)
        streak.finish(day: 33, moves: 6)
        precondition(streak.current(on: 33) == 1)
        var blocked = GlowRun()
        blocked.slide(.left)
        precondition(blocked.moves == 0 && GlowRun(saved: "-3/bad").level == 0)
        var draw = SevenDraw(deck: [0, 13, 12, 1, 2, 3, 4, 5, 6, 7])
        draw.call(higher: false)
        precondition(draw.result == .tie && draw.hits == 0 && draw.misses == 0 && draw.previous == 0)
        draw.call(higher: true)
        draw.call(higher: false)
        for _ in 0..<5 { draw.call(higher: true) }
        precondition(draw.won && draw.finished && draw.card == 6)
        draw.call(higher: true)
        precondition(draw.card == 6 && draw.hits == 7)
        var loss = SevenDraw(deck: [12, 0, 1, 2])
        loss.call(higher: true)
        loss.call(higher: false)
        loss.call(higher: true)
        precondition(loss.finished && !loss.won && loss.index == 2 && loss.misses == 2)
        precondition(Set(Arcade.allCases.compactMap(\.url)).count == 12)
        precondition(Arcade.layer.url?.absoluteString == "https://remilia.sevensevenseven.net/")
        precondition(Arcade.bitcornsurvivors.url?.host == "bitcorn.survivors.lol")
        precondition(Arcade.saloon.url?.host == "saloon.cards")
        for address in ["https://remilia.sevensevenseven.net/chat/", "https://www.remilia.net/oidc/"] {
            precondition(Arcade.allowsLayerNavigation(URL(string: address)!))
        }
        for address in ["http://www.remilia.net/", "https://www.remilia.net.example.org/", "https://remilia.net:8888/", "https://user@remilia.net/"] {
            precondition(!Arcade.allowsLayerNavigation(URL(string: address)!))
        }
        let q = Mock.responses
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [Mock.self]
        var saved: Account?
        let client = Client(config: config) { saved = $0 }
        let s = Session(client: client, restore: false)
        s.preview()
        s.openGame(.layer)
        precondition(s.demo && !s.layerOpen && s.messages.count == 15)
        let tips = CommandTip.matching("  ").flatMap(\.tips)
        precondition(Set(tips.map(\.id)).count == tips.count)
        precondition(Set(tips.filter(\.opens).map(\.id)) == ["/play", "/draw", "/daily", "/glow", "/cd", "/inventory", "/who", "/find", "/muted", "/theme"])
        for (query, expected) in [("  CoIn ", "/flip"), ("dice", "/roll"), ("/cheese", "/ubc"),
                                  ("bitcorn survivors", "/play bitcornsurvivors"), ("SALoon", "/play saloon"),
                                  ("layer 777", "/play layer"), ("/layer", "/play layer"),
                                  ("//help", "//"), ("🤍", "/react"), ("streak", "/daily")] {
            precondition(CommandTip.matching(query).flatMap(\.tips).contains { $0.id == expected })
        }
        precondition(CommandTip.matching("nothing-matches-this").isEmpty)
        for game in Arcade.allCases where game.url != nil {
            precondition(tips.contains { $0.id == "/play " + game.rawValue && !$0.opens })
        }
        s.query = "saloon"
        s.draft = "/help dice"
        await s.submit()
        precondition(s.showHelp && s.helpQuery == "dice" && s.query == "saloon" && s.draft.isEmpty)
        s.showHelp = false
        s.query = ""
        s.draft = "save this"
        s.insertCommand("/help")
        await s.submit()
        precondition(s.showHelp && s.helpQuery.isEmpty && s.draft == "save this")
        s.showHelp = false
        s.insertCommand("/play saloon")
        precondition(s.draft == "/play saloon " && s.hasParkedDraft && s.arcade == nil)
        s.draft = ""
        precondition(s.draft == "save this")
        let coin = try outgoingText("/flip")
        precondition(["flips a coin: heads", "flips a coin: tails"].contains(coin))
        let dieInput = tips.first { $0.id == "/roll" }!.input
        precondition(dieInput == "/roll 6")
        let die = try outgoingText(dieInput)
        precondition((1...6).contains { die == "rolls \($0) (1-6)" })
        let shrug = try outgoingText("/shrug gg")
        precondition(shrug == "gg ¯\\_(ツ)_/¯")
        s.draft = "/theme"
        await s.submit()
        precondition(s.showTheme && s.draft.isEmpty)
        s.showTheme = false
        for theme in TerminalTheme.allCases {
            s.draft = "/theme " + theme.rawValue.uppercased()
            await s.submit()
            precondition(s.theme == theme && s.draft.isEmpty && s.error == nil)
        }
        for command in ["/daily", "/play daily", "/draw", "/play draw"] {
            s.draft = command
            await s.submit()
            precondition(s.arcade == (command.hasSuffix("draw") ? .draw : .daily) && s.draft.isEmpty)
            s.arcade = nil
        }
        s.draft = "half written"
        s.reply = s.messages.last
        for command in ["/play", "/games", "/glow", "/play glow"] {
            s.insertCommand(command)
            await s.submit()
            precondition(s.arcade == (command.contains("glow") ? .glow : .games))
            precondition(s.reply?.id == "15" && s.draft == "half written")
            s.arcade = nil
        }
        for invalid in ["/layer", "/play layer", "/play https://example.org", "/play saloon", "/glow now", "/daily now", "/draw now", "/theme invalid", "/play saloon 4NHVM"] {
            s.draft = invalid
            await s.submit()
            precondition(s.arcade == nil && s.room == nil && s.error != nil && s.draft == invalid)
        }
        s.draft = "/claim"
        await s.submit()
        precondition(s.showBeetle && s.game.note?.contains("Offline preview") == true)
        s.showBeetle = false
        s.reply = s.messages.last
        s.draft = "/mute ~Ribbon"
        await s.submit()
        precondition(s.reply == nil && s.muted == ["ribbon"] && !s.visibleMessages.contains { $0.handle == "ribbon" })
        precondition(s.visibleMessage("15") == nil)
        s.draft = "/r"
        await s.submit()
        precondition(s.reply?.id == "14")
        s.draft = "/unmute ribbon"
        await s.submit()
        precondition(s.visibleMessages.count == 15)
        s.draft = "/r keep this draft"
        s.insertCommand("/roll")
        precondition(s.draft == "/roll ", "Shortcut swallowed the draft")
        s.draft = ""
        precondition(s.draft == "/r keep this draft")
        s.insertCommand("/find")
        precondition(s.draft == "/find ")
        let literal = try outgoingText("//help")
        precondition(literal == "/help")
        s.draft = "/find chips"
        await s.submit()
        precondition(s.query == "chips" && s.draft == "/r keep this draft")
        s.reply = nil
        s.draft = "/r"
        await s.submit()
        precondition(s.reply?.id == "14", "Reply targeted a message outside the search")
        s.reply = nil
        s.query = "no match here"
        s.draft = "/react 1"
        await s.submit()
        precondition(s.error == "No matching message loaded." && s.draft == "/react 1")
        s.query = " ~IRIS "
        precondition(s.displayedMessages.map(\.id) == ["3", "8", "14"])
        precondition(Message.newCount(in: s.displayedMessages, after: "8") == 1)
        s.setMuted("iris", true)
        precondition(s.displayedMessages.isEmpty && Message.newCount(in: s.displayedMessages, after: "8") == 0)
        s.setMuted("iris", false)
        s.query = ""
        precondition(s.displayedMessages.count == 15)
        precondition(Message.newCount(in: s.displayedMessages, after: "9") == 6)
        precondition(Message.newCount(in: s.displayedMessages, after: nil) == 0)
        s.draft = "local only"
        await s.submit()
        precondition(s.error != nil && s.draft == "local only")
        s.insertCommand("/flip")
        precondition(s.hasParkedDraft && s.draft == "/flip ")
        await s.logout()
        precondition(s.messages.isEmpty && saved == nil && !s.hasParkedDraft && s.draft.isEmpty)
        let messages = "/api/v1/global-chat/messages"
        let page = messages + "?limit=50"
        let game = "/api/v1/me/beetle"
        let ready = #"{"data":{"level":7,"xp":151,"beetle_count":9,"inventory":{"red_beetle":1},"cooldowns":{}}}"#
        let caught = #"{"inventory":{"red_beetle":3},"cooldowns":{"catchBeetle":60000}}"#
        let sample = #"{"data":{"messages":[{"id":"10","author":{"handle":"Test"},"text":"hi","created_at":"2026-12-21T01:23:42.238Z"},{"id":9}],"next_cursor":9,"has_more":true}}"#
        let target = #"{"messages":[{"id":10,"text":"hi","reactions":[{"emoji":"🔥","count":1,"is_reacted":false}]}]}"#
        let reacted = #"{"messages":[{"id":10,"text":"edited","reactions":[{"emoji":"🔥","count":2,"is_reacted":true}]}]}"#
        q.add([
            .init("/cli/start", nil, #"{"code":"ABC&DEF","secret":"mock","expiresIn":300}"#, body: [:]),
            .init("/cli/poll", nil, "{}", 503, body: ["code":"ABC&DEF","secret":"mock"]),
            .init("/cli/poll", nil, #"{"status":"ok","handle":"tester","cliToken":"local"}"#,
                  body: ["code":"ABC&DEF","secret":"mock"]),
            .init("/cli/token", "local", #"{"token":"one","cliToken":"rotated"}"#, body: ["silent":true]),
            .init(page, "one", "{}", 401),
            .init("/cli/token", "rotated", #"{"token":"two"}"#, body: ["silent":true]),
            .init(page, "two", sample),
            .init(page+"&before=9", "two", #"{"messages":[{"id":8},{"id":"9"}],"has_more":false}"#),
            .init(game, "two", ready),
            .init(game, "two", ready),
            .init(game + "/actions/catch", "two", #"{"data":{"success":true}}"#, hold: true, body: [:]),
            .init(game, "two", caught),
            .init(game, "two", ready),
            .init(game + "/actions/hunt", "two", #"{"success":true,"result":[]}"#, body: [:]),
            .init(game, "two", ready),
            .init(game, "two", ready),
            .init(game + "/actions/claim-cheese", "two", #"{"data":{"success":true,"result":{"cheese":11,"streak":6}}}"#, body: [:]),
            .init(game, "two", "{}", 503),
            .init(game, "two", ready),
            .init(game + "/actions/claim-junk", "two", #"{"error":{"cooldownMs":95000}}"#, 429, body: [:]),
            .init(game, "two", "{}", 403),
            .init(game, "two", ready),
            .init(game + "/actions/hunt", "two", #"{"data":{"success":false,"cooldownMs":10000}}"#, body: [:]),
            .init(page, "two", sample, hold: true),
            .init(messages, "two", "{}", body: ["text":"hi!", "reply_to_id":"10"]),
            .init(page, "two", target),
            .init(messages+"/10/reactions", "two", "{}", body: ["is_reacted":true,"emoji":"🔥"]),
            .init(page, "two", reacted),
            .init(messages+"/10/reactions", "two", "{}", body: ["is_reacted":false,"emoji":"🔥"]),
            .init(page, "two", sample),
            .init(messages, "two", "{}", body: ["text":["rolls 1 (1-2)", "rolls 2 (1-2)"]]),
            .init(page, "two", sample),
            .init(messages, "two", "{}", 429, body: ["text":"keep this"]),
            .init(page, "two", #"{"messages":[{"id":13},{"id":14}],"has_more":true,"next_cursor":13}"#),
            .init(page+"&before=13", "two", #"{"messages":[{"id":12},{"id":11},{"id":10}],"has_more":true,"next_cursor":10}"#),
            .init("/cli/logout", "rotated", "{}", body: [:])
        ])
        await s.start()
        let login = s.login!
        precondition(login.browserURL.absoluteString == "https://sevensevenseven.net/cli/auth?code=ABC%26DEF")
        await s.poll(login)
        await s.refresh()
        precondition(saved?.cliToken == "rotated" && s.cursor == "9")
        precondition(s.messages.map(\.id) == ["9","10"] && s.messages.last?.date != nil)
        await s.refresh(older: true)
        precondition(s.messages.map(\.id) == ["8","9","10"] && s.cursor == nil)
        for game in Arcade.allCases where game.url != nil {
            s.draft = "/play " + game.rawValue
            await s.submit()
            precondition(s.arcade == (game == .layer ? nil : game) && s.layerOpen == (game == .layer))
            precondition(s.draft.isEmpty && game.url?.scheme == "https")
            s.layerOpen = false
            s.arcade = nil
        }
        s.arcade = .games
        s.openGame(.layer)
        precondition(s.arcade == nil && s.layerOpen)
        s.layerOpen = false
        s.draft = "back in a minute"
        s.reply = s.messages.last
        for command in ["/layer", "/Layer777", "/play layer777"] {
            s.insertCommand(command)
            await s.submit()
            precondition(s.layerOpen && s.arcade == nil && s.room == nil && s.error == nil)
            precondition(s.draft == "back in a minute" && s.reply?.id == "10")
            s.layerOpen = false
        }
        s.reply = nil
        s.draft = "/layer ABCDE"
        await s.submit()
        precondition(!s.layerOpen && s.arcade == nil && s.room == nil && s.error != nil && s.draft == "/layer ABCDE")
        for (name, address) in [("saloon", "saloon.cards/?"), ("spidertag", "spidertag.vyvanse.beer/?tag&"),
                                ("radops", "radops.vyvanse.beer/?"), ("radzombies", "radzombies.vyvanse.beer/?")] {
            s.draft = "/play " + name + " 4nhvm"
            await s.submit()
            precondition(s.room?.id.absoluteString == "https://" + address + "room=4NHVM" && s.draft.isEmpty)
            s.room = nil
        }
        for invalid in ["saloon ABCDE extra", "saloon 4NHVM&x", "saloon AB0IL", "spidertag ab", "radtap ABCDE", "layer ABCDE", "draw ABCDE"] {
            s.draft = "/play " + invalid
            await s.submit()
            precondition(s.arcade == nil && s.room == nil && s.error != nil && s.draft == "/play " + invalid)
        }
        let now = Date.now
        precondition(BeetleStatus.remaining(until: now.addingTimeInterval(3601.1), now: now) == "1:00:02")
        precondition(BeetleStatus.remaining(until: now, now: now) == "ready")
        precondition(BeetleAction(command: "/cheese") == .ubc && BeetleAction(command: "/junk") == .junk)
        s.draft = "/beetle ~Test"
        await s.submit()
        precondition(s.game.shelf?.absoluteString == "https://www.remilia.net/api/beetle/trophy/~test/shelf")
        s.draft = "/trophy"
        await s.submit()
        precondition(s.game.shelf?.absoluteString.hasSuffix("/~tester/shelf") == true)
        for invalid in ["/claim now", "/hunt 2", "/beetle ../../bad", "/trophy a b", "/claimx"] {
            s.draft = invalid
            await s.submit()
            precondition(s.error != nil && s.draft == invalid)
        }
        s.reply = s.messages.last
        s.draft = "keep writing"
        s.insertCommand("/cooldowns")
        await s.submit()
        precondition(s.game.status?.level == 7 && s.game.deadlines.isEmpty && s.game.shelf == nil)
        precondition(s.draft == "keep writing" && s.reply?.id == "10")
        s.draft = "/claim"
        let claim = Task { await s.submit() }
        for _ in 0..<200 where !q.held { try await Task.sleep(for: .milliseconds(10)) }
        precondition(q.held && s.game.busy)
        await s.beetle(.claim)
        q.release()
        await claim.value
        precondition(s.game.note?.contains("+2 red beetle") == true)
        await s.beetle(.claim)
        precondition(s.game.problem?.contains("cooldown") == true)
        s.draft = "/HUNT"
        await s.submit()
        precondition(s.game.note?.contains("no beetles") == true)
        s.draft = "/ubc"
        await s.submit()
        precondition(s.game.note?.contains("+11 cheese · streak 6") == true && s.game.problem != nil)
        s.draft = "/faucet"
        await s.submit()
        precondition(s.game.deadlines[.junk] != nil && s.game.problem == "On cooldown.")
        s.draft = "/inv"
        await s.submit()
        precondition(s.game.problem?.contains("access denied") == true && s.handle == "tester" && !s.game.busy)
        await s.beetle(.hunt)
        precondition(s.game.deadlines[.hunt] != nil && s.game.note == nil)
        s.showBeetle = false
        let poll = Task { await s.refresh() }
        for _ in 0..<200 where !q.held { try await Task.sleep(for: .milliseconds(10)) }
        precondition(q.held)
        s.reply = s.messages.first
        s.draft = "/r ~test hi!"
        await s.submit()
        precondition(s.draft.isEmpty && s.error == nil && s.reply == nil)
        q.release()
        await poll.value
        let original = s.messages.last!
        precondition(original.reactions.first?.count == 1, "Missed the post-send refresh")
        s.reply = original
        s.draft = "/react 5"
        await s.submit()
        precondition(s.draft.isEmpty && s.error == nil)
        precondition(s.reply?.text == "edited" && s.reacted("🔥", to: original), "Stale selected reply")
        s.draft = "/react 5"
        await s.submit()
        precondition(s.draft.isEmpty && s.error == nil)
        s.query = "hi"
        s.draft = "finish this later"
        s.insertCommand("/roll")
        s.insertCommand("/flip")
        s.draft = ""
        precondition(s.draft == "finish this later" && s.reply?.id == "10")
        s.insertCommand("/roll")
        s.draft += "2"
        await s.submit()
        precondition(s.draft == "finish this later" && s.error == nil)
        precondition(s.reply?.id == "10" && s.query == "hi")
        s.reply = nil
        s.query = ""
        s.draft = "/unsupported"
        await s.submit()
        precondition(s.error != nil && !s.draft.isEmpty)
        s.draft = "keep this"
        await s.submit()
        precondition(s.error != nil && s.draft == "keep this")
        await s.refresh()
        precondition(s.messages.map(\.id) == ["8","9","10","11","12","13","14"] && s.cursor == nil)
        await s.logout()
        q.check()
        precondition(s.game.status == nil && !s.showBeetle)
        precondition(saved == nil && s.handle == nil && s.messages.isEmpty && s.draft.isEmpty)
        let history = (1...501).map { "{\"id\":\($0)}" }.joined(separator: ",")
        try client.setAccount(Account(cliToken: "later", handle: "tester"))
        s.handle = "tester"
        q.add([
            .init("/cli/token", "later", #"{"token":"three"}"#, body: ["silent":true]),
            .init(page, "three", #"{"messages":[{"id":502}],"has_more":true,"next_cursor":502}"#),
            .init(page+"&before=502", "three", "{\"messages\":[\(history)],\"has_more\":false}"),
            .init(page, "three", #"{"messages":[{"id":502}],"has_more":true,"next_cursor":502}"#),
            .init(messages, "three", "{}", 401, body: ["text":"unsent", "reply_to_id":"502"]),
            .init("/cli/token", "later", "{}", 401, body: ["silent":true]),
            .init("/cli/poll", nil, #"{"status":"ok","handle":"tester","cliToken":"again"}"#,
                  body: ["code":"ABC&DEF","secret":"mock"])
        ])
        await s.refresh()
        await s.refresh(older: true)
        await s.refresh()
        precondition(s.messages.count == 502 && s.cursor == nil)
        s.reply = s.messages.last
        s.draft = "unsent"
        s.openGame(.layer)
        await s.submit()
        precondition(!s.layerOpen && s.handle == nil && s.draft.isEmpty && saved == nil)
        s.login = login
        await s.poll(login)
        precondition(s.handle == "tester" && s.draft == "unsent" && s.reply?.id == "502")
        q.check()
        q.add([
            .init("/cli/token", "again", #"{"token":"four"}"#, body: ["silent":true]),
            .init(page, "four", #"{"messages":[{"id":502,"author":{"handle":"test"}}]}"#),
            .init("/api/where", nil, #"{"where":{}}"#, hold: true, body: ["handles":["test"]]),
            .init(page, "four", #"{"messages":[{"id":503},{"id":502}]}"#)
        ])
        let live = Task { await s.follow() }
        for _ in 0..<120 where s.messages.last?.id != "503" { try await Task.sleep(for: .milliseconds(50)) }
        precondition(q.held && s.messages.last?.id == "503", "Tags blocked chat")
        q.release()
        live.cancel()
        await live.value
        q.check()
        print("PASS · Divider, Flex, keyboard, Layer split, Guide, Seven Draw, rooms, themes, Daily Glow, streaks, Arcade, Glowbug, BeetleGame, layouts, preview, search, unread count, mute, shortcut drafts, sign-in retry, token rotation, 401, gap recovery, history, replies, reactions and logout")
    }
}
