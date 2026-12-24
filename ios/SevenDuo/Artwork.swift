import SwiftUI

struct Ink {
    let bg, bar, rule, text, dim, accent, alert, link: Color
    let palette: [Color]
    let scheme: ColorScheme

    init(_ bg: String, _ bar: String, _ rule: String, _ text: String, _ dim: String,
         _ accent: String, _ alert: String, _ link: String, _ violet: String, light: Bool = false) {
        scheme = light ? .light : .dark
        self.bg = Color(hex: bg)
        self.bar = Color(hex: bar)
        self.rule = Color(hex: rule)
        self.text = Color(hex: text)
        self.dim = Color(hex: dim)
        self.accent = Color(hex: accent)
        self.alert = Color(hex: alert)
        self.link = Color(hex: link)
        palette = [self.link, self.alert, Color(hex: light ? "874300" : "ffc960"), Color(hex: violet), Color(hex: light ? "75249b" : "d999ff")]
    }

    func name(_ handle: String) -> Color {
        palette[handle.utf8.reduce(0) { ($0 * 31 + Int($1)) % palette.count }]
    }
}

extension TerminalTheme {
    var ink: Ink {
        switch self {
        case .remilia: Ink("f3f2f0","e3e3e8","a2aac4","141632","4d526a","153995","a02a55","00625f","5446a0", light: true)
        case .classic: Ink("141620","1f2231","363c51","eff1f7","9da6bf","64df83","ffa6b7","65dbd6","a7baff")
        case .sakura: Ink("20131f","331f32","5c3755","fff1f6","d4aec6","ff9fc9","ffb199","94e1da","cbb5ff")
        case .amber: Ink("160f08","2b1e0e","594122","ffe8bd","d3b785","ffbd55","ffa184","c6de92","f9da99")
        case .ice: Ink("071422","10283d","24516b","e6f5ff","a1bfd6","6be5ff","ffa6bf","a6bdff","95eccc")
        case .oled: Ink("000000","111111","343434","ffffff","aeafb5","c1ff58","ff8c94","75dfff","bdadff")
        }
    }
}

extension EnvironmentValues {
    @Entry var ink = TerminalTheme.classic.ink
}

extension Color {
    init(hex: String) {
        let s = hex.hasPrefix("#") ? String(hex.dropFirst()) : hex
        let n = s.count == 6 ? UInt32(s, radix: 16) ?? 0x9da6bf : 0x9da6bf
        self.init(red: Double(n >> 16) / 255, green: Double(n >> 8 & 255) / 255, blue: Double(n & 255) / 255)
    }
}

struct PixelTitle: View {
    @Environment(\.ink) private var ink
    var body: some View {
        Canvas { context, size in
            let rows = [
                "11111  01111  11000  11111",
                "00011  11000  11000  00100",
                "00110  11000  11000  00100",
                "01100  11000  11000  00100",
                "01100  01111  11111  11111"
            ]
            let u = size.width / 26
            for (y, row) in rows.enumerated() {
                for (x, bit) in row.enumerated() where bit == "1" {
                    let r = CGRect(x: CGFloat(x) * u, y: CGFloat(y) * u, width: u + 0.2, height: u + 0.2)
                    context.fill(Path(r), with: .color(x < 5 ? ink.accent : ink.text))
                }
            }
        }
        .aspectRatio(26 / 5.0, contentMode: .fit)
        .accessibilityLabel("7CLI")
    }
}

// A narrow star field keeps the window controls legible at either edge.
struct WindowBar: View {
    @Environment(\.ink) private var ink

    var body: some View {
        if ink.scheme == .light {
            LinearGradient(colors: [Color(hex: "122d92"), Color(hex: "3551bb"), Color(hex: "784e9b"), Color(hex: "223d99")],
                           startPoint: .leading, endPoint: .trailing)
                .overlay {
                    Canvas { context, size in
                        let width = Int(size.width), height = Int(size.height)
                        guard height > 0 else { return }
                        for x in stride(from: 0, to: width, by: 5) {
                            let y = (x * 133 + x * x * 7) % height
                            let dot = CGRect(x: x, y: y, width: 1, height: 1)
                            context.fill(Path(dot), with: .color(.white.opacity(0.44)))
                        }
                        for (x, y) in [(0.38, 0.24), (0.49, 0.74), (0.61, 0.34), (0.67, 0.66)] {
                            let dot = CGRect(x: round(size.width * x), y: round(size.height * y), width: 1, height: 1)
                            for d in [dot.insetBy(dx: -3, dy: 0), dot.insetBy(dx: 0, dy: -3)] {
                                context.fill(Path(d), with: .color(.white.opacity(0.86)))
                            }
                        }
                    }.allowsHitTesting(false)
                }
        } else { ink.bar }
    }
}

struct WindowName: View {
    @Environment(\.ink) private var ink
    var title: String

    var body: some View {
        HStack(spacing: 8) {
            if ink.scheme == .light {
                Text("✿").font(.title2).foregroundStyle(Color(hex: "ffc1df")).accessibilityHidden(true)
                Text(title).font(.custom("TimesNewRomanPSMT", size: 21, relativeTo: .headline))
                    .tracking(1.2).foregroundStyle(.white)
            } else { Text(title).bold().foregroundStyle(ink.text) }
        }.lineLimit(1)
    }
}

struct TitleBar: View {
    @Environment(\.ink) private var ink
    var label: String
    var body: some View {
        HStack(spacing: 6) {
            ForEach(0..<3) { i in
                Circle().fill(i == 0 ? ink.accent : ink.rule).frame(width: 9, height: 9)
            }
            Spacer()
            Text(label).font(.system(.caption, design: .monospaced)).lineLimit(1)
            Spacer()
            Text("✿").foregroundStyle(ink.alert).font(.title3).frame(width: 39, alignment: .trailing)
        }.foregroundStyle(ink.dim).padding(.horizontal, 15).frame(minHeight: 38).background(ink.bar)
    }
}

struct Credits: View {
    @Environment(\.ink) private var ink
    var body: some View {
        VStack(spacing: 6) {
            Link(destination: URL(string: "https://github.com/sneedragon/7cli")!) {
                Text("Original 7CLI by Sneed (~777) ↗").foregroundStyle(ink.link)
            }
            Text("Unofficial mobile port · MIT").foregroundStyle(ink.dim)
        }.multilineTextAlignment(.center).font(.system(.footnote, design: .monospaced))
    }
}

extension GeometryProxy {
    func panels(preference: Mode) -> Panels {
        #if DEBUG && targetEnvironment(simulator)
        for mode in Mode.allCases where CommandLine.arguments.contains("-" + mode.rawValue.lowercased()) {
            return Panels(size, division: nil, preference: mode)
        }
        #endif
        return Panels(size, division: activeFold, preference: preference)
    }

    var statusEdge: StatusEdge? {
        if #available(iOS 27.1, *), activeFold == nil {
            return StatusEdge.edge(in: size, regions: reservedRegions(kind: .occlusion).map(\.frame))
        }
        return nil
    }

    var activeFold: CGRect? {
        if #available(iOS 27.1, *) { return reservedRegions(kind: .division).first?.frame }
        return nil
    }
}

struct LoginScreen: View {
    @Environment(\.ink) private var ink
    let session: Session
    @Binding var browser: Login?
    let edge: StatusEdge?

    var body: some View {
        GeometryReader { proxy in
            let panes = Panels(proxy.size, division: proxy.activeFold, preference: .terminal)
            if panes.second.isEmpty {
                centered {
                    VStack(spacing: 26) {
                        banner
                            .padding(edge?.leading == true ? .leading : .trailing, edge?.width ?? 0)
                        actions
                    }
                }.frame(width: panes.first.width, height: panes.first.height)
                    .offset(x: panes.first.minX, y: panes.first.minY)
            } else {
                ZStack(alignment: .topLeading) {
                    centered { banner }.frame(width: panes.first.width, height: panes.first.height)
                    centered { actions }.frame(width: panes.second.width, height: panes.second.height)
                        .offset(x: panes.second.minX, y: panes.second.minY)
                }
            }
        }
    }

    private func centered<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        ScrollView {
            content().frame(maxWidth: .infinity).padding(22)
        }.defaultScrollAnchor(.center, for: .alignment)
    }

    private var banner: some View {
        VStack(alignment: .leading, spacing: 0) {
            TitleBar(label: "7cli — remilia.net")
            VStack(alignment: .leading, spacing: 20) {
                Text("~guest> ").foregroundStyle(ink.accent) + Text("7cli")
                PixelTitle().frame(maxWidth: 276)
                VStack(alignment: .leading, spacing: 7) {
                    Text("[global] ").foregroundStyle(ink.accent) + Text("remilia.net")
                    Text("[auth]   ").foregroundStyle(ink.link) + Text("777.network")
                    Text("[tag]    ").foregroundStyle(ink.alert) + Text("off · /presence on")
                }.font(.system(.subheadline, design: .monospaced))
                Text("~guest> ▉").foregroundStyle(ink.accent)
            }.padding(23)
        }.overlay(Rectangle().strokeBorder(ink.rule))
    }

    private var actions: some View {
        VStack(spacing: 14) {
            if let ticket = session.login {
                Button("Continue sign-in · \(ticket.code)") { browser = ticket }
                Button("Cancel") { session.login = nil }.frame(minHeight: 44)
            } else {
                Button { Task { await session.start() } } label: {
                    HStack {
                        Text(session.starting ? "Connecting…" : "Sign in with 777")
                        Spacer()
                        Image(systemName: "arrow.up.right")
                    }.bold().foregroundStyle(ink.bg).padding(16).background(ink.accent)
                }.disabled(session.starting)
                Button("[ Try offline preview ]") { session.preview() }
                    .frame(minHeight: 44).disabled(session.starting)
            }
            if let error = session.error { Text(error).foregroundStyle(ink.alert) }
            Credits().padding(.top, 6)
        }
    }
}
