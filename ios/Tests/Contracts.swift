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
        let png = request.url?.pathExtension == "png"
        let mime = png ? "image/png" : e.path.hasSuffix(".mp4") ? "video/mp4" : "application/json"
        client!.urlProtocol(self, didReceive: HTTPURLResponse(url: request.url!, statusCode: e.status,
            httpVersion: nil, headerFields: ["Content-Type": mime])!, cacheStoragePolicy: .notAllowed)
        client!.urlProtocol(self, didLoad: png ? Data(base64Encoded: e.json)! : Data(e.json.utf8))
        client!.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

@main struct Contracts {
    @MainActor static func main() async throws {
        let payload = #"{"where":{"alice":[{"tag":"RADZ","url":"https://game.test/","join":"?room=4NHVM","party":[1,2],"doing":"  Wave\n  19 ","since":1700000000000},{"tag":"777"},{"tag":"broken","url":"https://game.test/","join":"/","party":["one",2],"doing":false,"since":"NaN"}]}}"#
        let games = try JSONDecoder().decode(Locations.self, from: Data(payload.utf8)).where["alice"]!
        var invite = games[0]
        let began = Date(timeIntervalSince1970: 1700000000)
        precondition(invite.doing == "Wave 19" && invite.details(at: began) == "1/2 · 1 open")
        precondition(invite.details(at: began.addingTimeInterval(3599)) == "1/2 · 1 open · 59m")
        precondition(invite.details(at: began.addingTimeInterval(3600)) == "1/2 · 1 open · 1h")
        precondition(invite.details(at: began.addingTimeInterval(-60)) == "1/2 · 1 open")
        precondition(games[1].details(at: began).isEmpty && games[2].details(at: began).isEmpty)
        precondition(games[2].joinURL == nil && games[2].doing == nil)
        precondition(invite.joinURL?.absoluteString == "https://game.test/?room=4NHVM" && games[1].joinURL == nil)
        invite.party = [2, 2]
        precondition(invite.joinURL == nil && invite.details(at: began) == "2/2 · full")
        for invalid in [[-1, 2], [0, 0], [2], [3, 2]] {
            invite.party = invalid
            precondition(invite.joinURL == nil)
        }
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
        let slide = CGSize(width: 665 - wide.divider.midX, height: 85)
        let dragged = wide.adjustedShare(by: slide)
        let resized = LayerLayout(landscape, division: nil, sideShare: dragged)
        precondition(resized.divider.midX == 665 && resized.chat.width == 282)
        let preview = LayerLayout(landscape, division: nil, drag: slide)
        precondition(preview.divider == resized.divider && preview.adjustedShare(by: slide) == dragged)
        let nudge = LayerLayout(landscape, division: nil, sideShare: dragged, drag: CGSize(width: -3, height: 4))
        precondition(nudge.divider.midX == 662)
        precondition(wide.steppedShare(0.05) > wide.share && wide.steppedShare(-0.05) < wide.share)
        let manualFlex = LayerLayout(screen, division: nil, flex: true, sideShare: dragged, flexShare: 0.5)
        precondition(manualFlex.stacked && manualFlex.divider.midY == 445 && manualFlex.game.width == screen.width)
        precondition(manualFlex.game.maxY == manualFlex.divider.minY && manualFlex.divider.maxY == manualFlex.chat.minY)
        let moved = manualFlex.adjustedShare(by: CGSize(width: -15, height: 110))
        precondition(LayerLayout(screen, division: nil, flex: true, flexShare: moved).game.height == 551)
        for x: CGFloat in [-1000, 0, 500, 1400] {
            let delta = CGSize(width: x, height: x)
            let side = LayerLayout(landscape, division: nil, sideShare: wide.adjustedShare(by: delta))
            precondition(side.game.width >= 304 && side.chat.width >= 235 && side.chat.maxX == landscape.width)
            let stack = LayerLayout(screen, division: nil, flex: true, flexShare: manualFlex.adjustedShare(by: delta))
            precondition(stack.game.height >= 160 && stack.chat.height >= 180 && stack.chat.maxY == screen.height)
        }
        let limited = LayerLayout(.init(width: 951, height: 274), division: nil, flex: true)
        precondition(!limited.stacked && !limited.chat.isEmpty)
        let blockedFold = LayerLayout(.init(width: 626, height: 470), division: CGRect(x: 0, y: 425, width: 626, height: 40), flex: true)
        precondition(!blockedFold.stacked && blockedFold.game.maxY == 425 && blockedFold.chat.maxY == 425 && !blockedFold.chat.isEmpty)
        let hinge = LayerLayout(landscape, division: CGRect(x: 420, y: 0, width: 18, height: 635), flex: true, sideShare: 0.75)
        precondition(hinge.game == splitBook.game && hinge.chat == splitBook.chat)
        let gameFirst = LayerLayout(landscape, division: nil, sideShare: 0.75)
        precondition(abs(gameFirst.share - 0.75) < 0.001 && gameFirst.chat.width >= 235)
        let right = LayerLayout(landscape, division: nil, sideShare: 0.75, swapped: true)
        precondition(right.chat.minX == 0 && right.game.maxX == landscape.width && right.share == gameFirst.share)
        precondition(right.adjustedShare(by: .init(width: 44, height: 0)) < right.share)
        let bottomGame = LayerLayout(screen, division: nil, flex: true, swapped: true)
        precondition(bottomGame.chat.minY == 0 && bottomGame.divider.maxY == bottomGame.game.minY)
        precondition(bottomGame.adjustedShare(by: .init(width: 0, height: 44)) < bottomGame.share)
        let bend = CGRect(x: 0, y: 425, width: 626, height: 40)
        let bottomHinge = LayerLayout(screen, division: bend, swapped: true)
        precondition(bottomHinge.game == splitFlex.chat && bottomHinge.chat == splitFlex.game)
        precondition(splitFlex.chatFrame(in: screen, overlay: false, keyboardTop: 490).maxY <= bend.minY)
        for swapped in [false, true] {
            let flex = LayerLayout(screen, division: bend, swapped: swapped)
            let spine = CGRect(x: 305, y: 0, width: 22, height: landscape.height)
            let book = LayerLayout(landscape, division: spine, swapped: swapped)
            for step in 0...100 {
                let point = CGPoint(x: CGFloat(step) / 100, y: CGFloat(step) / 100)
                let position = LayerProfile.bubbleCenter(point, in: screen, division: bend)
                precondition(position.y + 23 <= bend.minY || position.y - 23 >= bend.maxY)
                let horizontal = LayerProfile.bubbleCenter(point, in: landscape, division: spine)
                precondition(horizontal.x + 39 <= spine.minX || horizontal.x - 39 >= spine.maxX)
            }
            for overlay in [false, true] {
                for y in stride(from: 220, through: Int(screen.height), by: 5) {
                    let top = CGFloat(y)
                    let panel = flex.chatFrame(in: screen, overlay: overlay, keyboardTop: top)
                    precondition(panel.minY >= 0 && panel.maxY <= top && panel.height >= 180)
                    precondition(panel.maxY <= bend.minY || panel.minY >= bend.maxY, "Chat crosses the Flex hinge")
                    let column = book.chatFrame(in: landscape, overlay: overlay, keyboardTop: top)
                    precondition(column.maxY <= min(top, landscape.height))
                    precondition(swapped ? column.maxX <= spine.minX : column.minX >= spine.maxX)
                }
            }
        }
        let shortArea = CGSize(width: screen.width, height: 490)
        let bottomButton = LayerProfile.bubbleCenter(CGPoint(x: 1, y: 1), in: shortArea, division: bend)
        precondition(bottomButton.y + 23 <= bend.minY)
        let raised = gameFirst.chatFrame(in: landscape, overlay: false, keyboardTop: 274)
        precondition(raised.width == gameFirst.chat.width && raised.maxY == 274 && gameFirst.game.height == 635)
        precondition(right.chatFrame(in: landscape, overlay: true, keyboardTop: nil).minX == 0)
        let cover = CGSize(width: 466, height: 678)
        let lifted = folded.chatFrame(in: cover, overlay: true, keyboardTop: 300)
        precondition(lifted.maxY == 300 && lifted.maxX == cover.width && lifted.width < cover.width)
        precondition(LayerProfile.key(cover, division: nil, flex: true) == "cover")
        precondition(LayerProfile.key(screen, division: bend, flex: false) == "hingeFlex")
        precondition(LayerProfile.key(landscape, division: nil, flex: true) == "flex")
        precondition(LayerHUD.title("open", split: false) == "Unfolded")
        precondition(LayerHUD.title("book", split: true) == "Book split")
        let savedLayout = Data(#"{"display":"bubble","swapped":true,"bubble":[0.4,0.6]}"#.utf8)
        var oldLayout = try JSONDecoder().decode(LayerProfile.self, from: savedLayout)
        precondition(oldLayout.fullHUD == nil && oldLayout.splitHUD == nil && oldLayout.swapped)
        oldLayout.fullHUD = LayerHUD(bar: .right, notes: .left, inset: 16)
        let legacyHUD = try JSONDecoder().decode(LayerHUD.self, from: Data(#"{"scale":85,"bar":"left","notes":"auto","inset":0}"#.utf8))
        precondition(legacyHUD.positions == nil && legacyHUD.bar == .left)
        let box = CGRect(x: 80, y: 90, width: 120, height: 40)
        let pane = CGSize(width: 440, height: 220)
        precondition(LayerHUD.position(box, in: pane) == CGPoint(x: 0.25, y: 0.5))
        precondition(LayerHUD.centered(box, at: CGPoint(x: 220, y: 110), in: pane) == CGPoint(x: 0.5, y: 0.5))
        precondition(LayerHUD.centered(box, at: CGPoint(x: 440, y: 0), in: pane) == CGPoint(x: 1, y: 0))
        let edge = LayerHUD.position(box, in: pane, by: CGSize(width: 900, height: -300))
        precondition(edge == CGPoint(x: 1, y: 0) && LayerHUD.position(box, in: box.size) == .zero)
        oldLayout.fullHUD?.positions = ["Hotbar": edge, "Slot 1": CGPoint(x: 0.32, y: 0.64), "Bag": .zero]
        let hudRules = oldLayout.fullHUD!.freePositions("body")
        precondition(hudRules.contains("data-act=slot1") && hudRules.contains("data-act=bag"))
        precondition(hudRules.contains("--seven-w") && hudRules.contains("translate:-32.0% -64.0%"))
        precondition(hudRules.contains("left:calc((100% - var(--seven-side,0px)) * 0.32)"))
        let playArea = CGSize(width: landscape.width - 360, height: landscape.height)
        let rightEdge = CGRect(x: playArea.width - 44, y: 120, width: 44, height: 44)
        precondition(LayerHUD.position(rightEdge, in: playArea).x == 1)
        precondition(LayerHUD.centered(rightEdge, at: CGPoint(x: 920, y: 120), in: playArea).x == 1)
        precondition(LayerHUD(positions: ["unknown": edge, "Slot 4": .init(x: CGFloat.nan, y: 0)]).freePositions("body").isEmpty)
        precondition(LayerHUD.buttons.keys.filter { $0.hasPrefix("Slot ") }.count == 9)
        precondition(Set(LayerHUD.buttons.keys).isDisjoint(with: LayerHUD.groups.keys))
        oldLayout.splitHUD = legacyHUD
        precondition(oldLayout.splitHUD?.positions == nil)
        let hudData = try JSONEncoder().encode(oldLayout)
        let reopened = try JSONDecoder().decode(LayerProfile.self, from: hudData)
        precondition(reopened.fullHUD == oldLayout.fullHUD && reopened.splitHUD?.bar == .left)
        precondition(!String(decoding: hudData, as: UTF8.self).contains("\"scale\""))
        var bubble = LayerProfile(display: .bubble)
        bubble.moveBubble(by: CGSize(width: -1200, height: 2000), in: landscape)
        precondition(LayerProfile.bubbleCenter(bubble.bubble, in: cover) == CGPoint(x: 47, y: 646))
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
        let coverPanels = Panels(.init(width: 390, height: 635), division: nil, preference: .book)
        precondition(coverPanels.mode == .terminal && coverPanels.second.isEmpty)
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
        precondition(Set(Arcade.allCases.compactMap(\.url)).count == 17)
        let listed = Arcade.webGames
        precondition(Set(listed.compactMap(\.url)).count == 12 && listed.count == 12)
        for stale in ["bitcornsurvivors", "bitcorn", "retardio", "solscape", "radops", "bba"] {
            precondition(Arcade.webGames(pinned: stale) == listed)
        }
        let pinned = Arcade.webGames(pinned: "saloon")
        precondition(pinned.first == .saloon && pinned.count == listed.count && Set(pinned) == Set(listed))
        for (game, address) in [(Arcade.remijong, "jong.zorp.it/"), (.toybox, "toybox.zorp.it/"),
                               (.remipaint, "remipaint.net/"), (.beetlemon, "www.miladyspace.com/beetlemon/"),
                               (.miladykart, "www.miladyspace.com/miladykart/")] {
            precondition(game.url?.absoluteString == "https://" + address)
            precondition(!Arcade.allowsLayerNavigation(game.url!) && GameRoom(game, code: "4NHVM") == nil)
        }
        precondition(Arcade.layer.url?.absoluteString == "https://remilia.sevensevenseven.net/")
        precondition(Arcade.bba.url?.absoluteString == "https://remilia.sevensevenseven.net/beetle/")
        precondition(Arcade.allowsLayerNavigation(Arcade.bba.url!))
        precondition(GameRoom(.bba, code: "4NHVM") == nil)
        precondition(Arcade(command: "/play", arguments: ["bitcornsurvivors"]) == nil)
        precondition(Arcade.saloon.url?.host == "saloon.cards")
        for address in ["https://remilia.sevensevenseven.net/chat/", "https://www.remilia.net/oidc/"] {
            precondition(Arcade.allowsLayerNavigation(URL(string: address)!))
        }
        for address in ["http://www.remilia.net/", "https://www.remilia.net.example.org/", "https://remilia.net:8888/", "https://user@remilia.net/"] {
            precondition(!Arcade.allowsLayerNavigation(URL(string: address)!))
            precondition(!LayerKey.allowsInput(URL(string: address)!))
        }
        precondition(LayerKey.allowsInput(Arcade.layer.url!))
        for address in ["https://www.remilia.net/oidc/", "https://remilia.net/", "https://remilia.sevensevenseven.net:8443/"] {
            precondition(!LayerKey.allowsInput(URL(string: address)!))
        }
        precondition(LayerKey.directions(at: .init(width: 15, height: -14)).isEmpty)
        for x in [-44, 0, 44] {
            for y in [-44, 0, 44] {
                let keys = LayerKey.directions(at: .init(width: x, height: y))
                precondition(keys.contains(.left) == (x < 0) && keys.contains(.right) == (x > 0))
                precondition(keys.contains(.up) == (y < 0) && keys.contains(.down) == (y > 0))
            }
        }
        precondition(LayerKey.directions(at: .init(width: 12, height: -45)) == [.up])
        let q = Mock.responses
        let legacy = try JSONDecoder().decode(Account.self, from: Data(#"{"cliToken":"old","handle":"tester"}"#.utf8))
        precondition(legacy.layerStoreID == nil)
        let locked = Client { if $0?.layerStoreID != nil { throw ChatError.storage } }
        try locked.setAccount(legacy)
        do {
            try locked.prepareLayer()
            preconditionFailure("Opened Layer without saving the profile")
        } catch ChatError.storage { precondition(locked.account == legacy) }
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [Mock.self]
        var saved: Account?
        let client = Client(config: config) { saved = $0 }
        let feed = #"{"id":"layer777","playing":12,"version":"0.162.0","updates":[{"version":"0.162.0","notes":"Old Town\nChurch","at":1798760193914}]}"#
        q.add([.init("/api/game/layer777", nil, feed),
               .init("/api/game/layer777", nil, feed.replacingOccurrences(of: "layer777", with: "other"))])
        let updates = try await client.layerUpdates()
        precondition(updates.playing == 12 && updates.updates.first?.notes == "Old Town\nChurch")
        do {
            _ = try await client.layerUpdates()
            preconditionFailure("Wrong game")
        } catch ChatError.malformed {}
        let photo = try JSONDecoder().decode(Message.self, from: Data(
            #"{"id":1,"text":"hello","media":[{"url":"/api/v1/media/full.png","thumbnail_url":"/api/v1/media/thumb.png","kind":"image"}]}"#.utf8))
        let attachment = photo.media[0]
        precondition(photo.summary == "hello" && attachment.link?.absoluteString == "https://www.remilia.net/api/v1/media/full.png")
        precondition(attachment.preview?.path == "/api/v1/media/thumb.png")
        // A 960 × 12 monochrome PNG exercises the real decoder without any network traffic.
        let png = "iVBORw0KGgoAAAANSUhEUgAAA8AAAAAMCAAAAACIf4sVAAAAIklEQVR4nO3BAQ0AAADCoPdPbQ43oAAAAAAAAAAAAAAA/gwtDAABD4y1uwAAAABJRU5ErkJggg=="
        q.add([.init("/api/v1/media/thumb.png", nil, png), .init("/api/v1/media/thumb.png", nil, png, 403)])
        let image = try await client.chatImage(attachment)
        precondition(image?.width == 480 && image?.height == 6)
        let deniedPreview = try await client.chatImage(attachment)
        precondition(deniedPreview == nil)
        q.add([.init("/api/v1/media/full.png", nil, png)])
        let originalPhoto = try await client.chatImage(attachment, original: true)
        precondition(originalPhoto?.width == 960)
        let video = try JSONDecoder().decode(Message.self, from: Data(
            #"{"id":2,"media":[{"kind":"video","url":"/clip.mp4","thumbnail_url":"/poster.jpg"}]}"#.utf8))
        precondition(video.summary == "[video]" && video.media[0].preview?.path == "/poster.jpg")
        precondition(video.media[0].link?.path == "/clip.mp4")
        precondition(video.media[0].protectedVideo?.absoluteString == "https://www.remilia.net/clip.mp4")
        let pasted = try JSONDecoder().decode(Message.self, from: Data(
            #"{"id":6,"text":"https://www.remilia.net/clip.MP4?x=1"}"#.utf8))
        precondition(pasted.summary == "[video]" && pasted.media[0].preview == nil)
        let stream = try await client.videoSource(pasted.media[0])
        precondition(stream.absoluteString == pasted.text && pasted.media[0].protectedVideo == nil)
        let viewer = Client(config: config) { _ in }
        try viewer.setAccount(Account(cliToken: "local", handle: "tester"))
        let path = "/api/v1/global-chat/test.mp4"
        q.add([.init("/cli/token", "local", #"{"token":"old"}"#, body: ["silent":true]),
               .init(path, "old", "expired", 401),
               .init("/cli/token", "local", #"{"token":"fresh"}"#, body: ["silent":true]),
               .init(path, "fresh", "sample")])
        let clip = try await viewer.videoSource(Media(url: path, thumbnail_url: nil, kind: "video"))
        precondition(clip.isFileURL && clip.pathExtension == "mp4")
        let clipData = try Data(contentsOf: clip)
        try FileManager.default.removeItem(at: clip)
        precondition(clipData == Data("sample".utf8))
        let posterOnly = Media(url: nil, thumbnail_url: "/image.png", kind: "video")
        precondition(!posterOnly.isVideo && posterOnly.protectedVideo == nil)
        precondition(Media(url: "/clip.mp4", thumbnail_url: nil, kind: "video").preview == nil)
        let direct = try JSONDecoder().decode(Message.self, from: Data(
            #"{"id":3,"text":"https://cdn.remilia.net/chat/Pic.JPG?size=1"}"#.utf8))
        precondition(direct.summary == "[image]" && direct.media.first?.preview?.absoluteString == direct.text)
        let post = try JSONDecoder().decode(Message.self, from: Data(
            #"{"id":4,"text":"https://www.remilia.net/db/posts/42?from=%2Fdb","media":[{"url":"/imgproxy/pic"}]}"#.utf8))
        precondition(post.summary == "Remilia post #42 ↗" && post.line.link?.absoluteString == post.text)
        precondition(post.media.first?.preview?.path == "/imgproxy/pic")
        let caption = try JSONDecoder().decode(Message.self, from: Data(
            #"{"id":5,"text":"https://www.remilia.net/db/posts/42 look at this"}"#.utf8))
        precondition(caption.summary == caption.text && caption.line.link == nil)
        precondition(Media(url: "https://example.org/x", thumbnail_url: "/poster.jpg", kind: "video").preview == nil)
        for raw in ["https://remilia.net.example.org/x", "//example.org/x", "https://user@remilia.net/a",
                    "http://remilia.net/a", "https://remilia.net:8443/a", "javascript:alert(1)", ""] {
            let external = Media(url: raw, thumbnail_url: nil, kind: "image")
            let result = try await client.chatImage(external)
            precondition(result == nil)
            precondition(Media(url: raw, thumbnail_url: nil, kind: "video").protectedVideo == nil)
        }
        q.check()
        let suite = UUID().uuidString
        let preferences = UserDefaults(suiteName: suite)!
        defer { preferences.removePersistentDomain(forName: suite) }
        preferences.register(defaults: ["presence.tester": true])
        let s = Session(client: client, restore: false, preferences: preferences)
        let outer = Session(client: client, restore: false, preferences: preferences)
        outer.handle = "Iris"
        let playerPath = "/api/player/iris"
        q.add([
            .init(playerPath, nil, #"{"handle":"iris","picture":"https://sevensevenseven.net/face/iris.png?v=42","games":[{"id":"other","stats":{"Fish":777}},{"id":"layer777","stats":{"Fish":3,"Quests":7,"Beetles caught":0,"Badges":-1,"private":42}}]}"#),
            .init("/face/iris.png?v=42", nil, png),
        ])
        await outer.loadOuterPicture()
        guard case .profile("Iris", let portrait?) = outer.outerContent(for: .auto) else { preconditionFailure() }
        precondition(portrait.width == 480 && outer.outerContent(for: .profile) == .profile("Iris", picture: portrait))
        guard case .layer(nil, let card?) = outer.outerContent(for: .layer) else { preconditionFailure() }
        precondition(card.picture == portrait && card.totals == ["Fish":3, "Quests":7, "Beetles caught":0])
        await outer.logout()
        outer.handle = "Iris"
        precondition(outer.outerContent(for: .profile) == .profile("Iris"))
        for invalid in [
            #"{"handle":"other","picture":"https://sevensevenseven.net/face/other.webp"}"#,
            #"{"handle":"iris","picture":"https://sevensevenseven.net.example.org/face/iris.webp"}"#,
            #"{"handle":"iris","picture":"https://sevensevenseven.net/face/../secret.png"}"#,
            #"{"handle":"iris","picture":null}"#
        ] {
            q.add([.init(playerPath, nil, invalid)])
            await outer.loadOuterPicture()
            precondition(outer.outerContent(for: .profile) == .profile("Iris"))
        }
        await outer.logout()
        let reader = Client(config: config) { _ in }
        try reader.setAccount(Account(cliToken: "abc", handle: "viewer"))
        let social = Session(client: reader, restore: false, preferences: preferences)
        social.handle = "viewer"
        social.setMuted("muted", true)
        q.add([
            .init("/cli/token", "abc", #"{"token":"test"}"#, body: ["silent":true]),
            .init("/api/v1/global-chat/messages?limit=50", "test", #"{"messages":[{"id":1,"author":{"handle":"iris","avatar_url":"https://offsite.example/image.png"}},{"id":2,"author":{"handle":"echo"}},{"id":3,"author":{"handle":"Echo","avatar_url":"/api/v1/media/echo.png"}},{"id":4,"author":{"handle":"muted","avatar_url":"/api/v1/media/mute.png"}}]}"#),
            .init("/api/where", nil, #"{"where":{"echo":[{"tag":"Layer"}]}}"#, body: ["handles":["echo","iris"]]),
            .init("/api/v1/media/echo.png", nil, png),
            .init(playerPath, nil, #"{"handle":"iris","picture":"https://sevensevenseven.net/face/iris.png"}"#),
            .init("/face/iris.png", nil, png)
        ])
        await social.refresh()
        await social.refreshTags()
        precondition(social.outerSpeakers(preview: nil).isEmpty)
        social.outerMode = .play
        let people = social.outerSpeakers(preview: .who)
        precondition(people == ["echo","iris"])
        await social.loadOuterFaces(people)
        await social.loadOuterFaces(people)
        guard case .who(let users, _) = social.outerContent(for: .who),
              case .play(let posts, _) = social.outerContent else { preconditionFailure() }
        precondition(users.count == 1 && users[0].picture != nil && users[0].picture == posts.last?.picture)
        precondition(posts.count == 3 && posts.allSatisfy { $0.picture != nil })
        social.setMuted("echo", true)
        precondition(social.outerSpeakers(preview: .who) == ["iris"])
        q.check()
        outer.preview()
        await outer.loadOuterPicture()
        q.check()
        precondition(outer.outerContent == nil && outer.outerRequest == nil)
        precondition(outer.outerSelection == .auto && outer.outerContent(for: .auto) == .profile("guest"))
        precondition(outer.outerContent(for: .clock) == .clock)
        precondition(outer.outerContent(for: .layer) == .layer(nil))
        precondition(LayerSnapshot(["gold":"1:69", "level":"-3", "online":"private"], elapsed: 0) == nil)
        precondition(LayerSnapshot(["bugs":"8"], elapsed: 0)?.bugs == 8)
        precondition(LayerSnapshot(["bugs":"1000"], elapsed: 0) == nil)
        let fishing = LayerSnapshot(["tide":"-3", "depth":"2", "cadence":"1"], elapsed: 20)
        precondition(fishing?.tide == "Low tide in ~3m" && fishing?.fishing?.title == "Bottom")
        precondition(fishing?.fishing?.depth == 2)
        precondition(LayerSnapshot(["tide":"-358"], elapsed: 0)?.tide == "Low tide in ~5h58m")
        let hook = LayerSnapshot(["tide":"-3", "fight":"2"], elapsed: 81, previous: fishing)
        precondition(hook?.tide == "Low tide in ~2m" && hook?.fishing?.warning == true)
        let landed = LayerSnapshot(["grams":"2340", "morph":"2"], elapsed: 146, previous: hook)
        precondition(landed?.tide == "Low tide in ~1m" && landed?.fishing?.value == "2.34 kg")
        precondition(landed?.fishing?.title == "Gilded")
        let board = LayerSnapshot(["derby":"70", "reward":"1"], elapsed: 200, previous: landed)
        precondition(board?.tide == nil && board?.fishing?.progress == 70 && board?.fishing?.value == "70% · Reward ready")
        let low = LayerSnapshot(["tide":"30"], elapsed: 204, previous: board)
        precondition(low?.tide == "Low tide ~30m left")
        precondition(LayerSnapshot(["grams":"56","morph":"secret"], elapsed: 0)?.fishing?.title == "Landed")
        precondition(LayerSnapshot(["derby":"101", "tide":"361", "depth":"3", "grams":"-1"], elapsed: 0) == nil)
        precondition(LayerSnapshot([:], elapsed: 209, previous: low) == nil)
        let invalidBar = LayerSnapshot(["level":"7","progress":"101"], elapsed: 1)
        precondition(invalidBar?.level == 7 && invalidBar?.progress == nil)
        let playing = LayerSnapshot(["playing":"1"], elapsed: 42)
        precondition(playing?.elapsed == 42 && playing?.level == nil && playing?.progress == nil)
        precondition(OuterMode.allCases.filter(\.showsTimers) == [.play, .beetle])
        let pages = OuterMode.mainPages + OuterMode.morePages
        precondition(OuterMode.mainPages == [.auto, .layer, .chat, .profile])
        precondition(Set(pages) == Set(OuterMode.allCases).subtracting([.off]) && Set(pages).count == pages.count)
        precondition(OuterMode.allCases.filter(\.showsLayerHUD) == [.auto, .layer])
        guard case let .who(players, _) = outer.outerContent(for: .who) else { preconditionFailure() }
        precondition(players.map(\.handle) == ["canal", "cobalt", "guest"])
        precondition(players.first?.details == "3/6 · 3 open")
        guard case .chat = outer.outerContent(for: .chat) else { preconditionFailure() }
        precondition(outer.outerMode == .off && outer.outerRequest == nil, "Preview must not enable the camera")
        outer.draft = "/outer wrong"
        await outer.submit()
        precondition(outer.error != nil && outer.outerRequest == nil)
        outer.draft = "/outer"
        await outer.submit()
        precondition(outer.outerRequest == (OuterMode.supported ? .auto : nil) && outer.outerContent == nil)
        outer.toggleOuter()
        precondition(outer.outerRequest == .auto && outer.outerMode == .off)
        outer.requestOuter(.off)
        precondition(outer.outerRequest == nil && outer.outerContent == nil)
        outer.outerMode = .auto
        precondition(outer.outerContent == .profile("guest"))
        outer.layerOpen = true
        let hud = LayerSnapshot(["level":"14","progress":"63.2","online":"12","gold":"0:57","soon":"1"], elapsed: 65)
        precondition(hud?.level == 14 && hud?.progress == 63.2 && hud?.online == 12)
        precondition(hud?.golden == "0:57" && hud?.upcoming == true && hud?.elapsed == 65)
        outer.layerSnapshot = hud
        precondition(outer.outerContent(for: .layer) == .layer(hud))
        outer.draft = "do not show"
        outer.error = "private error"
        outer.query = "private search"
        outer.setMuted("canal", true)
        guard case let .chat(lines, strip) = outer.outerContent else { preconditionFailure() }
        precondition(strip == hud && outer.outerContent(for: .chat) == .chat(lines, layer: nil))
        precondition(lines.count == 12 && lines.last?.text == "deal me in")
        precondition(!lines.contains { $0.handle == "canal" || $0.text == outer.draft })
        precondition(lines.contains { $0.reactions == "😹 2  🤍 4" })
        precondition(outer.outerContent(for: .play) == .play(lines, timers: nil))
        guard case let .who(unmuted, _) = outer.outerContent(for: .who) else { preconditionFailure() }
        precondition(unmuted.map(\.handle) == ["cobalt", "guest"])
        outer.arcade = .bba
        precondition(outer.outerContent == .beetle(level: nil, xp: nil, shelf: nil, timers: nil))
        outer.arcade = nil
        await outer.beetle()
        guard case let .beetle(level, xp, shelf, timers) = outer.outerContent else { preconditionFailure() }
        precondition(level == 7 && xp == 777 && shelf == 12 && timers?[.hunt] != nil)
        precondition(outer.outerContent(for: .play) == .play(lines, timers: timers))
        outer.requestOuter(.chat)
        precondition(outer.outerContent == .chat(lines))
        outer.requestOuter(.profile)
        precondition(outer.outerContent == .profile("guest"))
        precondition(outer.outerContent(for: .chat) == .chat(lines) && outer.outerMode == .profile)
        outer.toggleOuter()
        precondition(outer.outerSelection == .profile && outer.outerContent(for: .off) == nil)
        precondition(outer.outerMode == .off && outer.outerContent == nil && outer.draft == "do not show")
        outer.toggleOuter()
        precondition(outer.outerRequest == .profile && outer.outerContent == nil)
        outer.outerRequest = nil
        outer.outerMode = .profile
        outer.insertCommand("/outer")
        outer.draft = "/outer off"
        await outer.submit()
        precondition(outer.outerContent == nil && outer.draft == "do not show")
        outer.outerMode = .profile
        await outer.logout()
        precondition(outer.layerSnapshot == nil)
        precondition(outer.outerContent == nil && outer.outerMode == .off && outer.outerRequest == nil)
        outer.preview()
        outer.toggleOuter()
        precondition(outer.outerRequest == .auto && outer.outerContent == nil)
        s.layerProfiles["cover"] = bubble
        s.layerProfiles["open", default: LayerProfile()].swapped = true
        let profiles = Session(restore: false, preferences: preferences).layerProfiles
        precondition(profiles["cover"]?.display == .bubble && profiles["cover"]?.bubble == bubble.bubble)
        precondition(profiles["open"]?.swapped == true && profiles["open"]?.display == .split)
        s.preview()
        precondition(!s.sharing)
        s.openGame(.layer)
        precondition(s.demo && !s.layerOpen && s.messages.count == 15)
        await s.refreshTags()
        precondition(s.roster(at: .now) == ["canal", "cobalt", "guest", "iris", "ribbon"])
        precondition(s.activity("canal").first?.details(at: .now) == "3/6 · 3 open")
        precondition(s.activity("cobalt").first?.joinURL == nil)
        precondition(Message.isReplySwipe(CGSize(width: 60, height: -8)))
        for delta in [CGSize(width: -60, height: 0), CGSize(width: 15, height: 1), CGSize(width: 60, height: 50)] {
            precondition(!Message.isReplySwipe(delta))
        }
        let mentions = try JSONDecoder().decode([Message].self, from: Data("""
        [{"id":16,"author":{"handle":"guest"},"text":"~guest"},
         {"id":17,"text":"a@guest a@guest.io ~guest2 @guest-1 ~guest.alt ~guest_name"},
         {"id":18,"text":"hey ~Guest!"},
         {"id":19,"text":"hi @GUEST."}]
        """.utf8))
        precondition(s.nextMention(in: mentions[...]) == "18")
        precondition(s.nextMention(in: mentions.suffix(1)) == "19")
        precondition(s.nextMention(in: s.displayedMessages[...]) == "8")
        precondition(s.layerMessages(after: nil).isEmpty)
        precondition(s.layerMessages(after: "6").map(\.id) == ["8","10","11","12","13","14","15"])
        precondition(s.layerMessages(after: "6").filter { s.isMention($0) }.map(\.id) == ["8"])
        s.query = "chips"
        precondition(s.nextMention(in: s.displayedMessages[...]) == nil)
        s.draft = "/mentions"
        await s.submit()
        precondition(s.showMentions && s.draft.isEmpty && s.query == "chips")
        precondition(s.recentMentions.map(\.id) == ["8"], "Mentions must include replies outside the search")
        s.showMentions = false
        s.query = ""
        s.setMuted("iris", true)
        precondition(s.recentMentions.isEmpty)
        precondition(s.nextMention(in: s.displayedMessages[...]) == nil)
        precondition(!s.layerMessages(after: "6").contains { s.isMention($0) })
        s.setMuted("iris", false)
        let tips = CommandTip.matching("  ").flatMap(\.tips)
        precondition(tips.contains { $0.id == "/outer" } == OuterMode.supported)
        precondition(Set(tips.map(\.id)).count == tips.count)
        precondition(Set(tips.filter(\.opens).map(\.id)) == ["/play", "/games", "/draw", "/daily", "/glow", "/cd", "/bba", "/inventory", "/who", "/mentions", "/find", "/muted", "/theme", "/patches", "/typing"])
        for (query, expected) in [("  CoIn ", "/flip"), ("dice", "/roll"), ("/cheese", "/ubc"),
                                  ("SALoon", "/play saloon"),
                                  ("mahjong", "/play remijong"),
                                  ("BeetleBoy", "/bba"), ("layer 777", "/play layer"), ("/layer", "/play layer"),
                                  ("//help", "//"), ("🤍", "/react"), ("streak", "/daily")] {
            precondition(CommandTip.matching(query).flatMap(\.tips).contains { $0.id == expected })
        }
        precondition(CommandTip.matching("nothing-matches-this").isEmpty)
        precondition(CommandTip.matching("bitcorn").isEmpty)
        let webTips = tips.filter { $0.id.hasPrefix("/play ") && !$0.opens }
        precondition(webTips.map(\.id) == listed.map { "/play " + $0.rawValue })
        s.query = "saloon"
        s.draft = "/help dice"
        await s.submit()
        precondition(s.showHelp && s.helpQuery == "dice" && s.query == "saloon" && s.draft.isEmpty)
        s.showHelp = false
        s.query = ""
        s.draft = "save this"
        for tool in [LayerTool.typing, .patches] {
            s.insertCommand(tool.rawValue)
            await s.submit()
            precondition(s.layerTool == tool && s.draft == "save this")
            s.layerTool = nil
        }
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
        let spacedDie = try outgoingText("/roll   6")
        precondition(spacedDie.hasSuffix("(1-6)"), "Extra spaces changed the die size")
        s.draft = "/help dice"
        s.insertCommand("//")
        let escaped = try outgoingText(s.draft)
        precondition(escaped == "/help dice", "Escaping a command lost the command name")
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
        for command in ["/games", "/glow", "/play glow"] {
            s.insertCommand(command)
            await s.submit()
            precondition(s.arcade == (command.contains("glow") ? .glow : .games))
            precondition(s.reply?.id == "15" && s.draft == "half written")
            s.arcade = nil
        }
        for invalid in ["/mahjong", "/bba", "/play bba", "/play", "/layer", "/play layer", "/play https://example.org", "/play saloon", "/glow now", "/daily now", "/draw now", "/theme invalid", "/play saloon 4NHVM"] {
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
        s.draft = "/r   ~canal"
        await s.submit()
        precondition(s.reply?.id == "13" && s.draft.isEmpty, "Extra spaces changed the reply target")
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
        s.showMentions = true
        await s.logout()
        precondition(s.messages.isEmpty && saved == nil && !s.hasParkedDraft && s.draft.isEmpty)
        precondition(!s.showMentions && s.recentMentions.isEmpty)
        let messages = "/api/v1/global-chat/messages"
        let page = messages + "?limit=50"
        let game = "/api/v1/me/beetle"
        let ready = #"{"data":{"level":7,"xp":151,"beetle_count":9,"inventory":{"red_beetle":1},"cooldowns":{}}}"#
        let caught = #"{"inventory":{"red_beetle":3},"cooldowns":{"catchBeetle":60000}}"#
        let sample = #"{"data":{"messages":[{"id":"10","author":{"handle":"Test"},"text":"hi","created_at":"2026-12-21T01:23:42.238Z"},{"id":9}],"next_cursor":9,"has_more":true}}"#
        let target = #"{"messages":[{"id":10,"author":{"handle":"Test"},"text":"hi","reactions":[{"emoji":"🔥","count":1,"is_reacted":false}]}]}"#
        let reacted = #"{"messages":[{"id":10,"text":"edited","reactions":[{"emoji":"🔥","count":2,"is_reacted":true}]}]}"#
        q.add([
            .init("/cli/start", nil, #"{"code":"ABC&DEF","secret":"mock","expiresIn":300}"#, body: [:]),
            .init("/cli/poll", nil, "{}", 503, body: ["code":"ABC&DEF","secret":"mock"]),
            .init("/cli/poll", nil, #"{"status":"ok","handle":"tester","cliToken":"local"}"#,
                  body: ["code":"ABC&DEF","secret":"mock"]),
            .init("/cli/token", "local", #"{"token":"one","cliToken":"rotated"}"#, hold: true, body: ["silent":true]),
            .init(page, "one", "{}", 401),
            .init("/cli/token", "rotated", #"{"token":"two"}"#, body: ["silent":true]),
            .init(page, "two", sample),
            .init(page+"&before=9", "two", #"{"messages":[{"id":8},{"id":"9"}],"has_more":false}"#),
            .init(game, "two", caught),
            .init(messages, "two", "{}", body: ["text":"omw", "reply_to_id":"10"]),
            .init(page, "two", sample),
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
        precondition(s.sharing)
        let refreshing = Task { await s.refresh() }
        for _ in 0..<200 where !q.held { try await Task.sleep(for: .milliseconds(10)) }
        precondition(q.held)
        s.openGame(.layer)
        guard let store = saved?.layerStoreID else { preconditionFailure("Missing Layer profile") }
        precondition(s.layerOpen)
        s.layerOpen = false
        let restored = try JSONDecoder().decode(Account.self, from: JSONEncoder().encode(saved!))
        let relaunched = Client(config: config) { _ in }
        try relaunched.setAccount(restored)
        try relaunched.prepareLayer()
        precondition(relaunched.account?.layerStoreID == store)
        s.draft = "/presence off"
        await s.submit()
        precondition(!s.sharing && !preferences.bool(forKey: "presence.tester"))
        q.release()
        await refreshing.value
        precondition(saved?.cliToken == "rotated" && s.cursor == "9")
        precondition(saved?.layerStoreID == store, "Token refresh must keep the game login")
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
        precondition(Arcade(command: "/play") == .layer && Arcade(command: "/games") == .games)
        s.draft = "/games"
        await s.submit()
        precondition(s.arcade == .games && !s.layerOpen && s.draft.isEmpty)
        s.openGame(.layer)
        precondition(s.arcade == nil && s.layerOpen)
        precondition(saved?.layerStoreID == store)
        await s.refreshCooldowns()
        precondition(!s.showBeetle && s.game.ticker(now: .now).contains("/claim"))
        precondition(s.game.ticker(now: Date.now.addingTimeInterval(90)) == "/cd · all ready")
        s.reply = s.messages.last
        s.draft = "still typing"
        for (command, game) in [("/bba", Arcade.bba), ("/BeetleBoy", .bba), ("/play beetleboy", .bba),
                                ("/Mahjong", .remijong), ("/remijong", .remijong), ("/play mahjong", .remijong)] {
            s.insertCommand(command)
            await s.submit()
            precondition(s.arcade == game && s.layerOpen && s.room == nil && s.error == nil)
            precondition(s.draft == "still typing" && s.reply?.id == "10" && saved?.layerStoreID == store)
            s.arcade = nil
        }
        var sent = 0
        await s.submit(quickReply: " /logout") { sent += 1 }
        precondition(sent == 0 && !s.confirmLogout && s.draft == "still typing")
        await s.submit(quickReply: "omw") { sent += 1 }
        precondition(sent == 1 && s.draft == "still typing" && s.reply?.id == "10")
        s.layerOpen = false
        s.draft = "back in a minute"
        s.reply = s.messages.last
        for command in ["/play", "/Play", "/layer", "/Layer777", "/play layer777"] {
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
        for invalid in ["saloon ABCDE extra", "saloon 4NHVM&x", "saloon AB0IL", "spidertag ab", "radtap ABCDE", "layer ABCDE", "bba 4NHVM", "draw ABCDE"] {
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
        for invalid in ["/bba now", "/beetleboy now", "/claim now", "/hunt 2", "/beetle ../../bad", "/trophy a b", "/claimx"] {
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
        s.draft = "/r   ~test hi!"
        await s.submit()
        precondition(s.draft.isEmpty && s.error == nil && s.reply == nil)
        q.release()
        await poll.value
        let original = s.messages.last!
        precondition(original.reactions.first?.count == 1, "Missed the post-send refresh")
        s.reply = original
        s.draft = "/react   ~test   5"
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
        await s.submit { sent += 1 }
        precondition(sent == 1)
        precondition(s.error != nil && s.draft == "keep this")
        await s.refresh()
        precondition(s.messages.map(\.id) == ["8","9","10","11","12","13","14"] && s.cursor == nil)
        s.draft = "/presence on"
        await s.submit()
        await s.logout()
        precondition(!s.sharing && preferences.bool(forKey: "presence.tester"))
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
        guard let secondStore = saved?.layerStoreID else { preconditionFailure("Missing new Layer profile") }
        precondition(secondStore != store, "Logout must isolate the next login")
        await s.submit()
        precondition(!s.layerOpen && s.handle == nil && s.draft.isEmpty && saved == nil)
        s.login = login
        await s.poll(login)
        precondition(s.handle == "tester" && s.draft == "unsent" && s.reply?.id == "502")
        s.openGame(.layer)
        precondition(s.layerOpen && saved?.layerStoreID != secondStore)
        s.layerOpen = false
        precondition(s.sharing)
        q.add([.init("/cli/ping", "again", "{}", body: [:])])
        s.insertCommand("/presence")
        s.draft += "on"
        await s.submit()
        precondition(s.sharing && s.draft == "unsent")
        q.check()
        s.sharing = false
        await s.presence(true)
        q.check()
        q.add([
            .init("/cli/token", "again", #"{"token":"four"}"#, body: ["silent":true]),
            .init(page, "four", #"{"messages":[{"id":502,"author":{"handle":"test"}}],"has_more":true,"next_cursor":502}"#),
            .init("/api/where", nil, #"{"where":{"test":[{"tag":"777"}]}}"#, hold: true, body: ["handles":["test"]]),
            .init(page, "four", #"{"messages":[{"id":503,"author":{"handle":"zoe"},"text":"hi @tester!"},{"id":502,"author":{"handle":"test"},"text":"~Tester"}]}"#)
        ])
        let live = Task { await s.follow() }
        for _ in 0..<120 where s.messages.last?.id != "503" { try await Task.sleep(for: .milliseconds(50)) }
        precondition(q.held && s.messages.last?.id == "503", "Tags blocked chat")
        precondition(s.recentMentions.map(\.id) == ["503", "502"])
        await s.refreshTags()
        q.release()
        for _ in 0..<100 where s.activity("test").isEmpty { try await Task.sleep(for: .milliseconds(10)) }
        precondition(s.activity("test").first?.tag == "777")
        live.cancel()
        await live.value
        q.check()
        q.add([
            .init("/api/where", nil, #"{"where":{"test":[{"tag":"777"}],"zoe":[{"tag":"RADZ","url":"https://game.test/","join":"?room=A","party":[1,2]}]}}"#, body: ["handles":["test","zoe"]]),
            .init("/api/where", nil, "{}", 500, body: ["handles":["test","zoe"]])
        ])
        await s.refreshTags()
        precondition(s.roster(at: .now) == ["zoe", "test"])
        guard case let .who(roster, expiry) = s.outerContent(for: .who) else { preconditionFailure() }
        precondition(roster.first == OuterContent.Player(handle: "zoe", badge: "RADZ", details: "1/2 · 1 open"))
        precondition(s.outerContent(for: .who, at: expiry) == .who([], until: expiry))
        precondition(s.activity("zoe", at: Date.now.addingTimeInterval(151)).isEmpty)
        await s.refreshTags()
        precondition(s.activity("zoe").isEmpty && s.activity("test").isEmpty)
        q.check()
        q.add([
            .init(page, "four", #"{"messages":[{"id":503}],"has_more":false}"#),
            .init(page, "four", #"{"messages":[],"has_more":false}"#),
            .init(page, "four", "{}", 401),
            .init("/cli/token", "again", "{}", 401, hold: true, body: ["silent":true]),
            .init("/cli/poll", nil, #"{"status":"ok","handle":"tester","cliToken":"back"}"#,
                  body: ["code":"ABC&DEF","secret":"mock"])
        ])
        precondition(s.cursor == "502")
        await s.refresh()
        precondition(s.messages.map(\.id) == ["503"] && s.cursor == nil)
        precondition(s.recentMentions.isEmpty, "An edited or deleted mention should disappear")
        await s.refresh()
        precondition(s.messages.isEmpty)
        s.confirmLogout = true
        let background = Task { await s.refresh() }
        for _ in 0..<200 where !q.held { try await Task.sleep(for: .milliseconds(10)) }
        precondition(q.held)
        background.cancel()
        q.release()
        await background.value
        precondition(saved == nil && s.handle == nil && s.draft.isEmpty && !s.confirmLogout)
        s.login = login
        await s.poll(login)
        precondition(s.handle == "tester" && s.draft == "unsent")
        precondition(!s.sharing)
        q.check()
        print("PASS · Divider, Flex, keyboard, Layer split, Guide, Seven Draw, rooms, themes, Daily Glow, streaks, Arcade, Glowbug, BeetleGame, layouts, preview, search, unread count, mute, shortcut drafts, sign-in retry, token rotation, 401, gap recovery, history, replies, reactions and logout")
    }
}
