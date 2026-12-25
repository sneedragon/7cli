import SwiftUI
import SafariServices

@main struct SevenDuoApp: App {
    @Environment(\.scenePhase) private var phase
    @AppStorage("layout") private var preference = Mode.auto
    @State private var browser: Login?
    @State private var session: Session = {
        #if DEBUG && targetEnvironment(simulator)
        if CommandLine.arguments.contains("-demo") {
            let preview = Session(restore: false)
            preview.preview()
            if CommandLine.arguments.contains("-guide") { preview.showHelp = true }
            if CommandLine.arguments.contains("-draw") { preview.arcade = .draw }
            if CommandLine.arguments.contains("-daily") { preview.arcade = .daily }
            if CommandLine.arguments.contains("-styles") { preview.showTheme = true }
            if CommandLine.arguments.contains("-glow") { preview.arcade = .glow }
            if CommandLine.arguments.contains("-arcade") { preview.arcade = .games }
            return preview
        }
        #endif
        return Session()
    }()

    var body: some Scene {
        WindowGroup {
            let ink = session.theme.ink
            GeometryReader { safe in
                let insets = safe.safeAreaInsets
                GeometryReader { full in
                    // A saved split can collapse to Terminal on the cover or above the keyboard.
                    let mode = Panels(safe.size, division: nil, preference: preference).mode
                    let edge = !session.layerOpen && (mode == .terminal || session.handle == nil) ? full.statusEdge : nil
                    Group {
                        if session.handle != nil {
                            ChatView(session: session, edge: edge)
                        } else {
                            LoginScreen(session: session, browser: $browser, edge: edge)
                        }
                    }
                    .padding(.leading, session.layerOpen || edge?.leading == true ? 0 : insets.leading)
                    .padding(.trailing, session.layerOpen || edge?.leading == false ? 0 : insets.trailing)
                    .coordinateSpace(name: "terminal")
                }
                .ignoresSafeArea(.container, edges: session.layerOpen ? .all : .horizontal)
            }
            .ignoresSafeArea(.keyboard, edges: session.layerOpen ? .bottom : [])
            .font(.system(.body, design: .monospaced))
            .foregroundStyle(ink.text)
            .tint(ink.accent)
            .background(ink.bg.ignoresSafeArea())
            .statusBarHidden(session.layerOpen)
            .environment(\.ink, ink)
            .preferredColorScheme(ink.scheme)
            .onChange(of: session.theme) { UserDefaults.standard.set(session.theme.rawValue, forKey: "terminalTheme") }
            .onChange(of: session.login?.id) { browser = session.login }
            .sheet(item: $browser) { ticket in
                VStack(spacing: 8) {
                    HStack {
                        Text(ticket.code).font(.system(.headline, design: .monospaced))
                        Spacer()
                        Button("Cancel") { session.login = nil }
                    }.padding(.horizontal).padding(.top, 12)
                    Browser(url: ticket.browserURL)
                }
            }
            .task(id: session.login?.id) {
                if let ticket = session.login { await session.poll(ticket) }
            }
            .task(id: phase == .active ? session.handle : nil) {
                if phase == .active { await session.follow() }
            }
            .task(id: phase == .active && session.sharing) {
                guard phase == .active && session.sharing else { return }
                while !Task.isCancelled {
                    await session.presence(true)
                    try? await Task.sleep(for: .seconds(60))
                }
            }
            .onChange(of: phase == .active && session.sharing) { wasOn, isOn in
                if wasOn && !isOn { Task { await session.presence(false) } }
            }
        }
    }
}

struct Browser: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> SFSafariViewController {
        SFSafariViewController(url: url)
    }
    func updateUIViewController(_ uiViewController: SFSafariViewController, context: Context) {}
}
