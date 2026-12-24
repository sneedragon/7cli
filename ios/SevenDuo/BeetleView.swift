import SwiftUI

struct BeetleView: View {
    @Environment(\.ink) private var ink
    let session: Session
    @State private var playing = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let game = session.game
        VStack(spacing: 0) {
            HStack {
                Label("BeetleGame", systemImage: "ant.fill").bold().foregroundStyle(ink.accent)
                Spacer()
                if game.busy { ProgressView() }
                if game.shelf == nil {
                    Button { Task { await session.beetle() } } label: {
                        Image(systemName: "arrow.clockwise").frame(width: 44, height: 44)
                    }.accessibilityLabel("Refresh BeetleGame").disabled(game.busy)
                }
                Button("Done") { dismiss() }.frame(minHeight: 44)
            }.padding(.horizontal).background(ink.bar)
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if let url = game.shelf {
                        trophy(url)
                        Button("← Cooldowns and inventory") { Task { await session.beetle() } }
                            .frame(minHeight: 44)
                    } else {
                        if let info = game.status {
                            HStack {
                                if let level = info.level { Text("LV \(level)").bold().foregroundStyle(ink.accent) }
                                if let xp = info.xp { Text("\(xp) XP") }
                                Spacer()
                                if let total = info.beetle_count { Text("\(total) beetles") }
                            }.lineLimit(1).minimumScaleFactor(0.75)
                        }
                        if let note = game.note { Text(verbatim: note).foregroundStyle(ink.accent) }
                        if let problem = game.problem { Text(verbatim: problem).foregroundStyle(ink.alert) }
                        TimelineView(.periodic(from: .now, by: 1)) { clock in
                            VStack(spacing: 1) {
                                ForEach(BeetleAction.allCases, id: \.self) { action in
                                    actionRow(action, now: clock.date)
                                }
                            }
                        }
                        Button {
                            if let handle = session.handle { session.showShelf(handle) }
                        } label: {
                            HStack {
                                Text("/trophy").foregroundStyle(ink.link)
                                Text("My shelf")
                                Spacer()
                                Image(systemName: "chevron.right")
                            }.frame(minHeight: 44)
                        }.disabled(game.busy || session.demo)
                        Button { playing = true } label: {
                            Label("Play Glowbug while you wait", systemImage: "gamecontroller.fill")
                                .frame(maxWidth: .infinity, minHeight: 48).background(ink.bar)
                        }.foregroundStyle(ink.link)
                        if let inventory = game.status?.inventory {
                            Text("/inventory").foregroundStyle(ink.dim)
                            if inventory.isEmpty { Text("Empty").foregroundStyle(ink.dim) }
                            ForEach(inventory.keys.sorted(), id: \.self) { name in
                                HStack {
                                    Text(verbatim: name.replacingOccurrences(of: "_", with: " "))
                                    Spacer()
                                    Text("×\(inventory[name, default: 0])").foregroundStyle(ink.accent)
                                }
                            }
                        }
                    }
                }.padding().frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .font(.system(.subheadline, design: .monospaced))
        .foregroundStyle(ink.text).background(ink.bg).tint(ink.accent)
        .preferredColorScheme(ink.scheme)
        .fullScreenCover(isPresented: $playing) { ArcadeView(game: .glow, session: session) }
    }

    private func actionRow(_ action: BeetleAction, now: Date) -> some View {
        let deadline = session.game.deadlines[action]
        let ready = (deadline ?? .distantPast) <= now
        let loaded = session.game.status != nil
        return Button {
            Task { await session.beetle(action) }
        } label: {
            HStack(spacing: 10) {
                Text(action.command).foregroundStyle(ink.link)
                Text(action.label).multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                Text(loaded ? BeetleStatus.remaining(until: deadline, now: now) : "—")
                    .foregroundStyle(ready && loaded ? ink.accent : ink.dim)
            }
            .padding(.horizontal, 12).padding(.vertical, 8)
            .frame(minHeight: 52).background(ink.bar).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!ready || !loaded || session.demo || session.game.busy)
    }

    @ViewBuilder private func trophy(_ url: URL) -> some View {
        if session.demo {
            Text("Trophy shelves require sign-in.").foregroundStyle(ink.dim)
        } else {
            Text(verbatim: url.deletingLastPathComponent().lastPathComponent)
            AsyncImage(url: url) { phase in
                switch phase {
                case .empty: ProgressView().frame(maxWidth: .infinity, minHeight: 90)
                case .success(let image): image.resizable().scaledToFit().accessibilityLabel("Trophy shelf")
                default: Text("Shelf preview unavailable.").foregroundStyle(ink.dim)
                }
            }
            Link("Open shelf in browser ↗", destination: url).foregroundStyle(ink.link).frame(minHeight: 44)
        }
    }
}
