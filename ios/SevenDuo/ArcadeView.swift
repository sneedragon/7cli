import SwiftUI

private extension Arcade {
    func tile(_ ink: Ink) -> (icon: String, detail: String, tint: Color) {
        switch self {
        case .games: ("gamecontroller.fill", "", ink.text)
        case .draw: ("suit.heart.fill", "Call higher or lower · first to 7", ink.alert)
        case .radops: ("target", "Team deathmatch", ink.link)
        case .bitcorn: ("sun.max.fill", "Explore Shuck County", ink.palette[2])
        case .bitcornsurvivors: ("leaf.fill", "Survive the farm", ink.accent)
        case .retardio: ("bolt.shield.fill", "Survive the swarm", ink.alert)
        case .solscape: ("shield.fill", "Survive the waves", ink.palette[3])
        case .glow: ("ladybug.fill", "Collect the lights in 24 puzzles", ink.accent)
        case .daily: ("sun.max.fill", "One puzzle a day · resets at 00:00 UTC", ink.palette[2])
        case .bba: ("ant.fill", "/bba · Craft, browse recipes and fill the Beetledex", ink.accent)
        case .layer: ("globe", "/layer · Play alongside chat", ink.link)
        case .remijong: ("rectangle.stack.fill", "/mahjong · Riichi solo, ranked or with friends", ink.accent)
        case .toybox: ("shippingbox.fill", "Chess, Snake, Sudoku and more", ink.palette[2])
        case .remipaint: ("paintbrush.fill", "Draw commissions and decorate your room", ink.alert)
        case .beetlemon: ("ladybug.fill", "Build a team for a roguelike run", ink.palette[3])
        case .miladykart: ("flag.checkered", "Kart racing with touch controls", ink.link)
        case .saloon: ("suit.spade.fill", "Play-money poker · 1–6", ink.palette[2])
        case .radtap: ("waveform", "Rhythm · solo or duel", ink.alert)
        case .radzombies: ("scope", "Wave survival · solo or co-op", ink.accent)
        case .radpayne: ("bolt.fill", "Bullet time · solo", ink.palette[3])
        case .shitbox: ("car.fill", "Drive · solo or online", ink.link)
        case .spidertag: ("figure.run", "Rooftop chase · 1v1", ink.palette[4])
        }
    }
}

struct ArcadeView: View {
    @Environment(\.ink) private var ink
    let game: Arcade
    let session: Session
    private var offline: Bool { session.demo }
    @Environment(\.dismiss) private var dismiss
    @State private var selected: Arcade?
    @AppStorage("arcade.pin") private var pinned = ""

    var body: some View {
        Group {
            if game == .draw {
                DrawView()
            } else if game == .glow || game == .daily {
                GlowView(daily: game == .daily)
            } else if game == .bba && !offline {
                BeetleAdvance(session: session)
            } else if let url = game.url, !offline {
                Browser(url: url).ignoresSafeArea()
            } else {
                VStack(spacing: 0) {
                    HStack {
                        Label("7CLI /games", systemImage: "gamecontroller.fill").bold().foregroundStyle(ink.accent)
                        Spacer()
                        Button("Done") { dismiss() }.frame(minHeight: 48)
                    }.padding(.horizontal).background(ink.bar)
                    ScrollView {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("ON DEVICE").tracking(2)
                            row(.draw)
                            row(.glow)
                            row(.daily)
                            Text(offline ? "WEB GAMES · OFFLINE" : "WEB GAMES").tracking(2).padding(.top, 12)
                            if !offline {
                                Text("To join a room, try /play saloon 4NHVM with your own code.")
                            }
                            if let pin = Arcade(rawValue: pinned), pin.url != nil { row(pin) }
                            ForEach(Arcade.allCases.filter { $0.url != nil && $0.rawValue != pinned }) { row($0) }
                            Text(offline ? "Web games are off in the offline preview." : "Layer 777 and BeetleBoy Advance share a game login. Other web games open in Safari inside 7CLI.")
                                .padding(.top, 6)
                        }.foregroundStyle(ink.dim).font(.caption.monospaced())
                            .frame(maxWidth: 540).padding()
                    }
                }
                .fullScreenCover(item: $selected) { ArcadeView(game: $0, session: session) }
            }
        }
        .font(.subheadline.monospaced()).foregroundStyle(ink.text)
        .tint(ink.accent).background(ink.bg.ignoresSafeArea()).preferredColorScheme(ink.scheme)
    }

    private func row(_ item: Arcade) -> some View {
        let tile = item.tile(ink)
        return HStack(spacing: 4) {
            Button {
                if item == .layer { session.openGame(.layer) } else { selected = item }
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: tile.icon).font(.title2).frame(width: 30)
                    VStack(alignment: .leading, spacing: 5) {
                        Text(item.title).font(.headline.monospaced()).foregroundStyle(ink.text)
                        Text(tile.detail).foregroundStyle(ink.dim)
                    }
                    Spacer(minLength: 0)
                    if item.url == nil { Image(systemName: "play.fill").padding(.trailing, 14) }
                }
                .padding(.leading, 14).padding(.vertical, 10).contentShape(Rectangle())
            }.disabled(offline && item.url != nil)
            if item.url != nil {
                let active = pinned == item.rawValue
                Button { pinned = active ? "" : item.rawValue } label: {
                    Image(systemName: active ? "star.fill" : "star").font(.body)
                        .foregroundStyle(active ? ink.palette[2] : ink.dim)
                        .frame(width: 48, height: 48).contentShape(Rectangle())
                }.accessibilityLabel((active ? "Unpin " : "Pin ") + item.title)
            }
        }.buttonStyle(.plain).foregroundStyle(tile.tint).background(ink.bar, in: RoundedRectangle(cornerRadius: 9))
    }
}

private struct GlowView: View {
    @Environment(\.ink) private var ink
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var run: GlowRun
    @State private var streak = (try? JSONDecoder().decode(GlowStreak.self, from: UserDefaults.standard.data(forKey: "glow.streak") ?? Data())) ?? GlowStreak()

    init(daily: Bool) {
        let saved = UserDefaults.standard.string(forKey: daily ? "glow.daily" : "glow.save") ?? ""
        _run = State(initialValue: GlowRun(saved: saved, day: daily ? GlowRun.today : nil))
    }

    @State private var scores = UserDefaults.standard.dictionary(forKey: "glow.best") as? [String: Int] ?? [:]
    @State private var hint: GlowRun.Direction?
    private var gold: Color { ink.palette[2] }
    private static let targets = GlowRun.boards.indices.map { GlowRun(level: $0).solution().count }
    private var par: Int { Self.targets[run.level] }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Label(run.day == nil ? "Glowbug" : "Daily Glow", systemImage: "ladybug.fill").bold().foregroundStyle(ink.accent)
                Spacer()
                if let day = run.day {
                    Label("\(streak.current(on: day))", systemImage: "flame.fill").foregroundStyle(gold)
                        .accessibilityLabel("\(streak.current(on: day)) day streak")
                } else {
                    Menu {
                        ForEach(GlowRun.boards.indices, id: \.self) { i in
                            Button("Board \(i + 1)" + (scores[String(i)].map { "  ·  \($0) moves" } ?? "")) {
                                if i != run.level { run = GlowRun(level: i) }
                            }
                        }
                    } label: {
                        Text("\(run.level + 1)/\(GlowRun.boards.count) ▾").frame(minHeight: 46)
                    }.accessibilityLabel("Choose board")
                }
                Button("Done") { dismiss() }.frame(minHeight: 46).padding(.leading, 12)
            }.padding(.horizontal).background(ink.bar)
            GamePanels(board: board, panel: panel)
        }
        .onChange(of: run.save) {
            hint = nil
            UserDefaults.standard.set(run.save, forKey: run.day == nil ? "glow.save" : "glow.daily")
            guard run.cleared else { return }
            if let day = run.day {
                streak.finish(day: day, moves: run.moves)
                UserDefaults.standard.set(try? JSONEncoder().encode(streak), forKey: "glow.streak")
            } else {
                let key = String(run.level)
                scores[key] = min(scores[key] ?? Int.max, run.moves)
                UserDefaults.standard.set(scores, forKey: "glow.best")
            }
        }
        .sensoryFeedback(.success, trigger: run.cleared) { _, cleared in cleared }
        .sensoryFeedback(.selection, trigger: run.position.lights.count) { old, new in new < old && new > 0 }
    }

    private var board: some View {
        GeometryReader { proxy in
            let side = min(proxy.size.width, proxy.size.height, 510)
            let unit = side / 6
            ZStack(alignment: .topLeading) {
                ForEach(0..<36, id: \.self) { i in
                    let rock = run.walls.contains(i)
                    RoundedRectangle(cornerRadius: unit * 0.12)
                        .fill(rock ? ink.rule : ink.bar)
                        .overlay {
                            if rock {
                                Text("///").font(.system(size: unit * 0.25, weight: .bold, design: .monospaced))
                                    .foregroundStyle(ink.dim.opacity(0.65))
                            } else if run.position.lights.contains(i) {
                                Image(systemName: "sparkle").font(.system(size: unit * 0.46))
                                    .foregroundStyle(gold).shadow(color: gold.opacity(0.65), radius: 7)
                            } else {
                                Circle().fill(ink.rule).frame(width: 4, height: 4)
                            }
                        }
                        .padding(2).frame(width: unit, height: unit)
                        .offset(x: CGFloat(i % 6) * unit, y: CGFloat(i / 6) * unit)
                }
                Image(systemName: "ladybug.fill")
                    .font(.system(size: unit * 0.63)).foregroundStyle(ink.accent)
                    .shadow(color: ink.accent.opacity(0.35), radius: 6)
                    .frame(width: unit, height: unit)
                    .offset(x: CGFloat(run.position.bug % 6) * unit, y: CGFloat(run.position.bug / 6) * unit)
                    .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: run.position.bug)
            }
            .frame(width: side, height: side, alignment: .topLeading).contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 15).onEnded { swipe in
                let delta = swipe.translation
                if abs(delta.width) > abs(delta.height) { run.slide(delta.width > 0 ? .right : .left) }
                else { run.slide(delta.height > 0 ? .down : .up) }
            })
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Board \(run.level + 1), beetle at row \(run.position.bug / 6 + 1), column \(run.position.bug % 6 + 1), \(run.position.lights.count) lights left")
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }.padding(12)
    }

    private var panel: some View {
        ScrollView {
            VStack(spacing: 12) {
                HStack {
                    Label("\(run.total - run.position.lights.count)/\(run.total)", systemImage: "sparkle").foregroundStyle(gold)
                    Spacer()
                    Text("\(run.moves) moves")
                    Spacer()
                    Text("par \(par)").foregroundStyle(ink.link)
                }.bold()
                if run.cleared {
                    Text(run.moves == par ? "✦ Perfect route" : "All lights collected!").bold().foregroundStyle(ink.accent)
                    if run.day != nil {
                        Text("Best \(streak.best) moves · \(streak.count) day streak").foregroundStyle(gold)
                        Text("Next puzzle at 00:00 UTC").foregroundStyle(ink.dim)
                    } else {
                        Button(run.level + 1 == GlowRun.boards.count ? "Back to board 1" : "Next board →") {
                            run = GlowRun(level: (run.level + 1) % GlowRun.boards.count)
                        }.buttonStyle(.borderedProminent).controlSize(.large)
                    }
                } else {
                    Text("Swipe to slide until you hit a wall. Collect every light.")
                        .multilineTextAlignment(.center).foregroundStyle(ink.dim)
                    HStack(spacing: 8) {
                        ForEach(GlowRun.Direction.allCases, id: \.self) { dir in
                            let label = String(describing: dir)
                            Button { run.slide(dir) } label: {
                                Image(systemName: "arrow." + label).font(.title2.bold())
                                    .frame(maxWidth: .infinity, minHeight: 52)
                                    .background(hint == dir ? gold : ink.bar, in: RoundedRectangle(cornerRadius: 8))
                                    .foregroundStyle(hint == dir ? ink.bg : ink.accent)
                            }.accessibilityLabel("Slide " + label)
                        }
                    }
                }
                HStack {
                    Button("Undo") { run.undo() }.disabled(run.moves == 0)
                    Spacer()
                    if !run.cleared {
                        Button("Hint") { hint = run.solution().first }
                            .accessibilityValue(hint.map { String(describing: $0) } ?? "")
                    }
                    Spacer()
                    Button("Retry") { run = GlowRun(level: run.level, day: run.day); hint = nil }.disabled(run.moves == 0)
                }.frame(minHeight: 44)
            }.padding(.horizontal, 16).padding(.vertical, 8).frame(maxWidth: 440)
        }.scrollBounceBehavior(.basedOnSize).defaultScrollAnchor(.center, for: .alignment)
    }
}


private struct GamePanels<Board: View, Panel: View>: View {
    @AppStorage("layout") private var preference = Mode.auto
    let board: Board
    let panel: Panel

    var body: some View {
        GeometryReader { proxy in
            let layout = proxy.panels(preference: preference)
            if layout.mode != .terminal {
                ZStack(alignment: .topLeading) {
                    board.frame(width: layout.first.width, height: layout.first.height)
                        .offset(x: layout.first.minX, y: layout.first.minY)
                    panel.frame(width: layout.second.width, height: layout.second.height)
                        .offset(x: layout.second.minX, y: layout.second.minY)
                }
            } else if proxy.size.width > proxy.size.height {
                HStack(spacing: 0) { board; panel }
            } else {
                VStack(spacing: 0) {
                    board
                    panel.frame(height: min(278, proxy.size.height * 0.44))
                }
            }
        }
    }
}

private struct DrawView: View {
    @Environment(\.ink) private var ink
    @Environment(\.dismiss) private var dismiss
    @AppStorage("draw.wins") private var wins = 0
    @State private var hand = SevenDraw()

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Label("Seven Draw", systemImage: "suit.heart.fill").bold().foregroundStyle(ink.alert)
                Spacer()
                Label("\(wins)", systemImage: "trophy.fill").foregroundStyle(ink.palette[2])
                    .accessibilityLabel("\(wins) wins")
                Button("Done") { dismiss() }.frame(minHeight: 46).padding(.leading, 12)
            }.padding(.horizontal).background(ink.bar)
            GamePanels(board: cards, panel: controls)
        }
        .sensoryFeedback(.selection, trigger: hand.index)
    }

    private var cards: some View {
        GeometryReader { proxy in
            let width = min(proxy.size.width / 1.9, proxy.size.height * 0.68, 190)
            HStack(spacing: width * 0.08) {
                if let last = hand.previous {
                    card(last, width: width * 0.65).opacity(0.7)
                }
                card(hand.card, width: width)
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
        }.padding(12)
    }

    private func card(_ value: Int, width: CGFloat) -> some View {
        let suit = ["spade", "heart", "club", "diamond"][value / 13]
        let rank = ["2","3","4","5","6","7","8","9","10","J","Q","K","A"][value % 13]
        let color = value / 13 % 2 == 0 ? ink.link : ink.alert
        let corner = Text(rank).font(.system(size: width * 0.22, weight: .bold, design: .monospaced))
        return VStack(spacing: 0) {
            corner.frame(maxWidth: .infinity, alignment: .leading)
            Spacer(minLength: 0)
            Image(systemName: "suit." + suit + ".fill").font(.system(size: width * 0.52))
            Spacer(minLength: 0)
            corner.rotationEffect(.degrees(180)).frame(maxWidth: .infinity, alignment: .trailing)
        }
        .foregroundStyle(color).padding(width * 0.08).frame(width: width, height: width * 1.4)
        .background(ink.bar, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(color, lineWidth: 2))
        .accessibilityElement(children: .ignore).accessibilityLabel("\(rank) of \(suit)s")
    }

    private var controls: some View {
        ScrollView {
            VStack(spacing: 14) {
                HStack {
                    Text("\(hand.hits)/7 hits").foregroundStyle(ink.accent)
                    Spacer()
                    Text("\(hand.misses)/2 misses").foregroundStyle(ink.alert)
                }.bold()
                HStack(spacing: 6) {
                    ForEach(0..<7) { i in
                        Capsule().fill(i < hand.hits ? ink.accent : ink.rule).frame(height: 6)
                    }
                }.accessibilityHidden(true)
                if hand.finished {
                    Text(hand.won ? "Seven hits! You win." : "Two misses. Out!").font(.headline.monospaced())
                    Button("Deal again") { hand = SevenDraw() }
                        .frame(maxWidth: .infinity, minHeight: 54).background(ink.bar, in: RoundedRectangle(cornerRadius: 9))
                } else {
                    switch hand.result {
                    case .hit: Text("Hit! Keep going.").foregroundStyle(ink.accent)
                    case .miss: Text("Miss. One chance left.").foregroundStyle(ink.alert)
                    case .tie: Text("Tie. Free draw.").foregroundStyle(ink.palette[2])
                    case nil: Text("Call the next card.").bold()
                    }
                    HStack {
                        call(false)
                        call(true)
                    }
                    Text("Ace high · ties are free").foregroundStyle(ink.dim)
                }
            }.frame(maxWidth: 420).padding()
        }.scrollBounceBehavior(.basedOnSize).defaultScrollAnchor(.center, for: .alignment)
    }

    private func call(_ higher: Bool) -> some View {
        Button {
            guard !hand.finished else { return }
            hand.call(higher: higher)
            if hand.won { wins += 1 }
        } label: {
            Label(higher ? "Higher" : "Lower", systemImage: higher ? "arrow.up" : "arrow.down")
                .bold().frame(maxWidth: .infinity, minHeight: 58)
                .foregroundStyle(ink.bg).background(higher ? ink.accent : ink.link, in: RoundedRectangle(cornerRadius: 9))
        }.buttonStyle(.plain)
    }
}
