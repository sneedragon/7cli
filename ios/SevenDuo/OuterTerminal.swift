@preconcurrency import AVFoundation
import SwiftUI

@available(iOS 27.1, *)
struct OuterTerminal: View {
    let session: Session
    let divided: Bool
    @Environment(\.horizontalSizeClass) private var width
    @AppStorage("outer.theme") private var themeChoice = ""
    @State private var permitted = false

    var body: some View {
        if divided || width == .regular {
            Color.clear
                .background {
                    if permitted, let page = session.outerContent {
                        CoverAccessory(page: page, theme: TerminalTheme(rawValue: themeChoice) ?? session.theme) {
                            session.requestOuter(.off)
                            session.error = "Camera unavailable. Try Outer again."
                        }
                    }
                }
                .task {
                    let granted = await AVCaptureDevice.requestAccess(for: .video)
                    guard !Task.isCancelled else { return }
                    if granted { permitted = true }
                    else {
                        session.requestOuter(.off)
                        session.error = "Allow Camera for 7CLI in Settings to use Outer."
                    }
                }
        }
    }
}

// The accessory scene never receives a Session, web view or camera feed.
@MainActor @Observable private final class CoverFeed {
    var page: OuterContent?
    weak var window: UIWindow?
    var theme: TerminalTheme = .classic {
        didSet { matchBackground() }
    }

    func matchBackground() {
        guard let window, let host = window.rootViewController else { return }
        let color = UIColor(theme.ink.bg)
        for surface in [window, host.view, host.children.first?.view].compactMap({ $0 }) {
            surface.backgroundColor = color
            surface.isOpaque = true
            surface.clipsToBounds = true
        }
    }
}

@available(iOS 27.1, *)
private struct CoverAccessory: UIViewControllerRepresentable {
    let page: OuterContent
    let theme: TerminalTheme
    let failed: @MainActor () -> Void

    func makeUIViewController(context: Context) -> Controller {
        let controller = Controller()
        controller.feed.theme = theme
        controller.start(failed: failed)
        return controller
    }

    func updateUIViewController(_ controller: Controller, context: Context) {
        if controller.feed.page != page { controller.feed.page = page }
        if controller.feed.theme != theme { controller.feed.theme = theme }
    }

    static func dismantleUIViewController(_ controller: Controller, coordinator: ()) {
        controller.stop()
    }

    final class Controller: UIViewController {
        let feed = CoverFeed()
        private let camera = AVCaptureSession()
        // A fast return from Home can create a new session before the old camera stops.
        private static let queue = DispatchQueue(label: "7cli.outer.camera")
        private var registration: UISceneAccessoryRegistration?
        // Keep the capture connection without attaching a camera image to either screen.
        private var connection: AVCaptureVideoPreviewLayer?
        private var failure: (@MainActor () -> Void)?

        func start(failed: @escaping @MainActor () -> Void) {
            failure = failed
            NotificationCenter.default.addObserver(self, selector: #selector(cameraError(_:)),
                                                   name: AVCaptureSession.runtimeErrorNotification, object: camera)
            let config = UISceneConfiguration(name: nil, sessionRole: .windowCameraCaptureAccessory)
            config.delegateClass = CoverDelegate.self
            registration = registerSceneAccessory(.cameraCapture(sceneConfiguration: config, userInfo: feed))
            registration?.isEnabled = true
            let camera = camera
            view.backgroundColor = .clear
            view.isUserInteractionEnabled = false
            connection = AVCaptureVideoPreviewLayer(session: camera)
            Self.queue.async { [weak self] in
                camera.automaticallyConfiguresApplicationAudioSession = false
                if camera.canSetSessionPreset(.low) { camera.sessionPreset = .low }
                if let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back),
                   let input = try? AVCaptureDeviceInput(device: device), camera.canAddInput(input) {
                    camera.addInput(input)
                    camera.startRunning()
                }
                if !camera.isRunning {
                    self?.cameraError()
                }
            }
        }

        @objc nonisolated private func cameraError(_ notification: Notification? = nil) {
            Task { @MainActor [weak self] in self?.failure?() }
        }

        func stop() {
            NotificationCenter.default.removeObserver(self, name: AVCaptureSession.runtimeErrorNotification, object: camera)
            failure = nil
            feed.page = nil
            if let registration { unregisterSceneAccessory(registration) }
            registration = nil
            let camera = camera
            Self.queue.async { camera.stopRunning() }
        }
    }
}

@available(iOS 27.1, *)
private final class CoverDelegate: NSObject, UIWindowSceneDelegate {
    var window: UIWindow?

    func supportedInterfaceOrientations(for windowScene: UIWindowScene) -> UIInterfaceOrientationMask { .portrait }

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
        guard let scene = scene as? UIWindowScene, let feed = options.sceneAccessoryUserInfo as? CoverFeed else { return }
        let window = UIWindow(windowScene: scene)
        window.isUserInteractionEnabled = false
        let host = CoverHost()
        window.rootViewController = host
        host.install(feed)
        feed.window = window
        feed.matchBackground()
        self.window = window
        window.isHidden = false
    }
}

@available(iOS 27.1, *)
private final class CoverHost: UIViewController {
    override var supportedInterfaceOrientations: UIInterfaceOrientationMask { .portrait }
    override var prefersInterfaceOrientationLocked: Bool { true }
    override var prefersStatusBarHidden: Bool { true }

    func install(_ feed: CoverFeed) {
        let child = UIHostingController(rootView: CoverDisplay(feed: feed))
        child.safeAreaRegions = []
        addChild(child)
        view.addSubview(child.view)
        child.didMove(toParent: self)
    }

    override func viewWillLayoutSubviews() {
        super.viewWillLayoutSubviews()
        guard let fixed = view.window?.windowScene?.screen.fixedCoordinateSpace,
              let canvas = children.first?.view else { return }
        // Align with the physical camera edge even during an inner display rotation.
        let origin = view.convert(CGPoint.zero, from: fixed)
        let right = view.convert(CGPoint(x: 1, y: 0), from: fixed)
        let angle = atan2(right.y - origin.y, right.x - origin.x)
        let quarter = CGFloat.pi / 2
        // Intermediate layout passes must not start a second rotation of the cover.
        UIView.performWithoutAnimation {
            canvas.bounds = fixed.bounds
            canvas.center = CGPoint(x: view.bounds.midX, y: view.bounds.midY)
            canvas.transform = CGAffineTransform(rotationAngle: (angle / quarter).rounded() * quarter)
        }
    }
}

private struct CoverDisplay: View {
    let feed: CoverFeed
    var body: some View { CoverPage(page: feed.page, theme: feed.theme) }
}

private struct CoverPage: View {
    let page: OuterContent?
    let theme: TerminalTheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage("outer.compact") private var compact = false
    private var ink: Ink { theme.ink }

    private var title: String {
        switch page {
        case .chat: "/global"
        case .play: "/global + /cd"
        case .who: "/who"
        case .beetle: "/beetle"
        case .layer: "/layer 777"
        case .profile: "/profile"
        case .clock: "/clock"
        case nil: ""
        }
    }

    var body: some View {
        ZStack {
            ink.bg.ignoresSafeArea()
            if let page {
                VStack(spacing: 16) {
                    HStack(spacing: 14) {
                        PixelTitle().frame(width: 82, height: 20)
                        Text(title).foregroundStyle(ink.accent).bold()
                        Spacer(minLength: 0)
                        if case .clock = page {
                            Text("[24H]").foregroundStyle(ink.dim)
                        } else {
                            TimelineView(.everyMinute) { tick in
                                Text(tick.date, style: .time).foregroundStyle(ink.dim)
                            }
                        }
                    }.font(.system(size: 17, weight: .medium, design: .monospaced))
                    .lineLimit(1).minimumScaleFactor(0.7)
                    ink.rule.frame(height: 1)
                    switch page {
                    case .layer(let stats, let card): layer(stats, card)
                    case .profile(let handle, let picture): profile(handle, picture)
                    case .clock: clock
                    case .who(let players, let until): roster(players, until: until)
                    case .chat(let lines, let stats):
                        if let stats { layerStrip(stats) }
                        chat(lines)
                    case .play(let lines, let timers):
                        chat(lines)
                        if let timers { cooldowns(timers, small: true) }
                        else { Text("Open /cd to load timers").foregroundStyle(ink.dim) }
                    case .beetle(let level, let xp, let shelf, let timers):
                        beetle(level, xp, shelf, timers)
                    }
                }
                .padding(.horizontal, 22).padding(.top, 62).padding(.bottom, 34)
                .font(.system(.body, design: .monospaced)).foregroundStyle(ink.text)
                .environment(\.ink, ink)
            }
        }.allowsHitTesting(false)
    }

    private func label(_ title: String) -> some View {
        Text(title.uppercased()).font(.system(size: 14, weight: .semibold, design: .monospaced))
            .tracking(2).foregroundStyle(ink.dim).lineLimit(1).minimumScaleFactor(0.7)
    }

    private var beetleSprite: some View {
        ZStack {
            Canvas { c, size in
                let step: CGFloat = 16
                for x in stride(from: step/2, to: size.width, by: step) {
                    for y in stride(from: step/2, to: size.height, by: step) {
                        c.fill(Path(CGRect(x:x, y:y, width:2, height:2)), with: .color(ink.rule))
                    }
                }
                for (x,y) in [(0.15,0.3),(0.83,0.62),(0.73,0.15),(0.26,0.83)] {
                    let a = size.width*x, b = size.height*y
                    c.fill(Path(CGRect(x:a-6,y:b-2,width:12,height:4)), with:.color(ink.accent))
                    c.fill(Path(CGRect(x:a-2,y:b-6,width:4,height:12)), with:.color(ink.accent))
                }
            }
            CoverBeetle(ink: ink).padding(10)
        }.background(ink.bar)
    }

    @ViewBuilder private func profile(_ handle: String, _ picture: CGImage?) -> some View {
        Spacer(minLength: 0)
        if let picture {
            Image(decorative: picture, scale: 1)
                .resizable().scaledToFit()
                .clipShape(.rect(cornerRadius: 22))
                .frame(maxHeight: 380)
        }
        Text(verbatim: "~" + handle)
            .font(.system(size: 54, weight: .bold, design: .monospaced))
            .foregroundStyle(ink.accent).lineLimit(1).minimumScaleFactor(0.3)
            .layoutPriority(1)
        label("remilia.net")
        Spacer(minLength: 0)
    }

    private func meter(_ percent: Double) -> some View {
        Capsule().fill(ink.rule)
            .overlay {
                Capsule().fill(LinearGradient(colors: [ink.link, ink.accent], startPoint: .leading, endPoint: .trailing))
                    .scaleEffect(x: percent / 100, y: 1, anchor: .leading)
            }
            .frame(height: 9)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.38), value: percent)
    }

    private func experience(_ percent: Double) -> some View {
        HStack(spacing: 12) {
            meter(percent)
            Text("XP \(percent, specifier: "%.1f")%").bold().fixedSize()
        }
    }

    private func layerStrip(_ stats: LayerSnapshot) -> some View {
        VStack(spacing: 9) {
            HStack(spacing: 14) {
                Text("/layer").foregroundStyle(ink.accent)
                if let level = stats.level { Text("LV \(level)").bold() }
                Spacer(minLength: 0)
                if let timer = stats.golden {
                    Text(stats.upcoming ? "Gold in \(timer)" : "Gold left \(timer)").foregroundStyle(ink.palette[2])
                } else if let bugs = stats.bugs {
                    Text("Nearby bugs · \(bugs)").foregroundStyle(ink.link)
                } else if let count = stats.online {
                    Text("● \(count) online").foregroundStyle(ink.link)
                } else {
                    Text("\(stats.elapsed / 60)m active").foregroundStyle(ink.dim)
                }
            }
            if let progress = stats.progress { experience(progress) }
            if stats.fishing != nil || stats.tide != nil {
                HStack(spacing: 8) {
                    if let fish = stats.fishing {
                        Image(systemName: "fish.fill")
                        Text(fish.title).bold()
                        Text(fish.value).foregroundStyle(fish.warning ? ink.alert : ink.text)
                    }
                    Spacer(minLength: 0)
                    if let tide = stats.tide { Text(tide).foregroundStyle(ink.link) }
                }.font(.system(size: 16, design: .monospaced)).foregroundStyle(ink.accent)
            }
        }
        .font(.system(size: 18, design: .monospaced)).lineLimit(1).minimumScaleFactor(0.65)
        .padding(14).background(ink.bar, in: .rect(cornerRadius: 12))
    }

    @ViewBuilder private func layer(_ stats: LayerSnapshot?, _ card: OuterContent.LayerCard?) -> some View {
        if let card {
            HStack(spacing: 16) {
                portrait(card.picture, handle: card.handle, size: 88)
                Text(verbatim: "~" + card.handle)
                    .font(.system(size: 35, weight: .bold, design: .monospaced))
                    .foregroundStyle(ink.accent).lineLimit(1).minimumScaleFactor(0.45)
                Spacer(minLength: 0)
            }
        }
        if let stats {
            HStack(alignment: .lastTextBaseline) {
                if let level = stats.level {
                    Text("LV \(level)").font(.system(size: 48, weight: .bold, design: .monospaced))
                }
                Spacer()
                if let count = stats.online {
                    Text("● \(count) online").bold().foregroundStyle(ink.accent)
                }
            }.lineLimit(1).minimumScaleFactor(0.65)
            if let progress = stats.progress { experience(progress) }
            if let tide = stats.tide, stats.fishing == nil {
                Label(tide, systemImage: "water.waves").foregroundStyle(ink.link)
            } else if let bugs = stats.bugs {
                Label("Nearby bugs · \(bugs)", systemImage: "ladybug").foregroundStyle(ink.link)
            } else if stats.level == nil && stats.online == nil && stats.golden == nil && stats.fishing == nil {
                label("Layer connected")
                Text("Show the in-game status bar for level and XP.").foregroundStyle(ink.dim)
            }
        }
        if let fish = stats?.fishing {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Label("Fishing", systemImage: "fish.fill").foregroundStyle(ink.accent)
                    Spacer()
                    if let tide = stats?.tide { Text(tide).foregroundStyle(ink.link) }
                }
                HStack {
                    Text(fish.title)
                    Spacer()
                    Text(fish.value).foregroundStyle(fish.warning ? ink.alert : ink.accent)
                }.font(.title2.monospaced().bold())
                if let percent = fish.progress {
                    meter(Double(percent))
                } else if let depth = fish.depth {
                    VStack(spacing: 0) {
                        ForEach(0..<3) { band in
                            Rectangle().fill(band == depth ? ink.link : ink.rule).frame(height: 2)
                                .frame(height: 18)
                        }
                    }
                    .overlay {
                        Image(systemName: "fish.fill").font(.title2)
                            .foregroundStyle(fish.warning ? ink.alert : ink.link)
                            .padding(.horizontal, 6).background(ink.bar)
                            .offset(y: CGFloat(depth - 1) * 18)
                    }
                    .accessibilityHidden(true)
                }
            }
            .lineLimit(1).minimumScaleFactor(0.7)
            .padding(16).background(ink.bar, in: .rect(cornerRadius: 12))
            .animation(reduceMotion ? nil : .easeOut(duration: 0.25), value: fish)
        } else if let card, !card.totals.isEmpty {
            label("777 totals")
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                ForEach(OuterContent.LayerCard.counters, id: \.self) { name in
                    if let value = card.totals[name] {
                        HStack {
                            Text(name == "Beetles caught" ? "Beetles" : name).foregroundStyle(ink.dim)
                            Spacer(minLength: 4)
                            Text(value, format: .number).bold()
                        }
                        .lineLimit(1).minimumScaleFactor(0.65).padding(12).background(ink.bar)
                    }
                }
            }
        }
        Spacer(minLength: 0)
        if let stats {
            if let time = stats.golden {
                HStack {
                    CoverBeetle(ink: ink).frame(width: 56, height: 56)
                    VStack(alignment: .leading, spacing: 5) {
                        Text("Golden Beetle").bold().foregroundStyle(ink.palette[2])
                        label(stats.upcoming ? "Starts in" : "Time left")
                    }
                    Spacer()
                    Text(verbatim: time).font(.system(size: 33, weight: .bold, design: .monospaced))
                }.lineLimit(1).minimumScaleFactor(0.65).padding(12).background(ink.bar)
            }
            HStack {
                label("Active play")
                Spacer()
                Text(verbatim: String(format: "%d:%02d:%02d", stats.elapsed / 3600, stats.elapsed / 60 % 60, stats.elapsed % 60))
                    .font(.title2.monospaced().bold())
            }
        } else {
            Spacer()
            Text("Waiting for Layer").font(.title2.monospaced().bold())
            Text("Open the game inside 7CLI. Your level and XP appear when the HUD is visible.")
                .multilineTextAlignment(.center).foregroundStyle(ink.dim)
            Spacer()
        }
    }

    @ViewBuilder private func beetle(_ level: Int?, _ xp: Int?, _ shelf: Int?, _ timers: [BeetleAction: Date]?) -> some View {
        beetleSprite
        HStack {
            if let level { Text("LV \(level)").foregroundStyle(ink.accent) }
            Spacer()
            if let xp { Text("\(xp) XP") }
            Spacer()
            if let shelf { Text("Shelf \(shelf)").foregroundStyle(ink.link).accessibilityLabel("\(shelf) beetles") }
        }.font(.title2.monospaced().bold()).lineLimit(1).minimumScaleFactor(0.65)
        if let timers { cooldowns(timers, small: false) }
        else { Text("Open /cd to load your shelf and timers.").foregroundStyle(ink.dim) }
    }

    private func cooldowns(_ timers: [BeetleAction: Date], small: Bool) -> some View {
        TimelineView(.periodic(from: .now, by: 1)) { tick in
            LazyVGrid(columns: [GridItem(.flexible()),GridItem(.flexible())], spacing: 8) {
                ForEach(BeetleAction.allCases, id: \.self) { action in
                    let time = BeetleStatus.remaining(until: timers[action], now: tick.date)
                    let ready = time == "ready"
                    VStack(alignment: .leading, spacing: small ? 4 : 8) {
                        HStack {
                            Text(action.command).foregroundStyle(ink.dim)
                            Spacer()
                            Text(ready ? "◆" : "◇").foregroundStyle(ready ? ink.accent : ink.dim)
                        }.font(.system(size: small ? 14 : 17, weight: .semibold, design: .monospaced))
                        Text(ready ? "READY" : time)
                            .font(.system(size: small ? 23 : 31, weight: .bold, design: .monospaced))
                            .foregroundStyle(ready ? ink.accent : ink.text)
                    }
                    .lineLimit(1).minimumScaleFactor(0.6).padding(small ? 10 : 15)
                    .background(ink.bar)
                    .overlay(alignment: .leading) { (ready ? ink.accent : ink.rule).frame(width: 3) }
                }
            }
        }
    }

    private func portrait(_ image: CGImage?, handle: String, size: CGFloat) -> some View {
        ZStack {
            if let image {
                Image(decorative: image, scale: 1).resizable().scaledToFill()
            } else {
                ink.name(handle).opacity(0.16)
                Text(verbatim: String(handle.prefix(1)).uppercased())
                    .font(.system(size: size * 0.55, weight: .bold, design: .monospaced))
                    .lineLimit(1).minimumScaleFactor(0.5).foregroundStyle(ink.name(handle))
            }
        }
        .frame(width: size, height: size).clipShape(.rect(cornerRadius: size * 0.24))
        .accessibilityHidden(true)
    }

    @ViewBuilder private func chat(_ lines: [OuterContent.Line]) -> some View {
        if lines.isEmpty {
            CoverLandscape(ink: ink).frame(maxHeight: 180)
            Spacer()
            label("Waiting for chat")
            Spacer()
        } else {
            GeometryReader { proxy in
                VStack(alignment: .leading, spacing: compact ? 8 : 14) {
                    ForEach(lines) { line in
                        let name = Text(verbatim: "~" + line.handle + "› ").foregroundColor(ink.name(line.handle)).bold()
                        HStack(alignment: .top, spacing: compact ? 7 : 10) {
                            portrait(line.picture, handle: line.handle, size: compact ? 22 : 32)
                            VStack(alignment: .leading, spacing: 6) {
                                Text("\(name)\(Text(verbatim: line.text))").lineLimit(compact ? 2 : 3)
                                if !line.reactions.isEmpty {
                                    Text(verbatim: line.reactions).font(.callout.monospaced())
                                        .foregroundStyle(ink.dim).padding(.horizontal, 8).padding(.vertical, 4).background(ink.bar)
                                }
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .transition(.asymmetric(insertion: .opacity.combined(with: .offset(y: 8)), removal: .identity))
                    }
                }
                .animation(reduceMotion ? nil : .easeOut(duration: 0.22), value: lines.last?.id)
                .font(.system(size: compact ? 16 : 20, design: .monospaced))
                .frame(width: proxy.size.width, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
                .frame(height: proxy.size.height, alignment: .bottom).clipped()
                .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.06)],
                                     startPoint: .top, endPoint: .bottom))
            }
        }
    }

    private func roster(_ players: [OuterContent.Player], until: Date) -> some View {
        TimelineView(.periodic(from: .now, by: 10)) { tick in
            VStack(spacing: 10) {
                HStack {
                    label("Recent players")
                    Spacer()
                    Text("[\(tick.date < until ? players.count : 0)]").foregroundStyle(ink.accent)
                }
                if players.isEmpty || tick.date >= until {
                    Spacer()
                    CoverLandscape(ink: ink).frame(maxHeight: 180)
                    Text("No recent players sharing activity.").foregroundStyle(ink.dim)
                } else {
                    ForEach(players, id: \.handle) { player in
                        HStack(spacing: 12) {
                            portrait(player.picture, handle: player.handle, size: 46)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(verbatim: "~" + player.handle).font(.headline.monospaced()).foregroundStyle(ink.name(player.handle))
                                if !player.details.isEmpty {
                                    Text(verbatim: player.details).font(.footnote.monospaced()).foregroundStyle(ink.dim)
                                }
                            }
                            Spacer(minLength: 2)
                            Text(verbatim: "[" + player.badge + "]").foregroundStyle(ink.link)
                        }
                        .lineLimit(1).minimumScaleFactor(0.7).padding(9).background(ink.bar)
                    }
                }
                Spacer(minLength: 0)
            }
        }
    }

    private var clock: some View {
        TimelineView(.everyMinute) { tick in
            let parts = Calendar.current.dateComponents([.hour, .minute], from: tick.date)
            let minute = parts.minute ?? 0
            VStack(spacing: 12) {
                Spacer(minLength: 0)
                Text(tick.date, format: .dateTime.weekday(.wide).month().day())
                    .textCase(.uppercase).tracking(3).foregroundStyle(ink.dim)
                Text(verbatim: String(format: "%02d:%02d", parts.hour ?? 0, minute))
                    .font(.system(size: 152, weight: .bold, design: .monospaced))
                    .lineLimit(1).minimumScaleFactor(0.4).foregroundStyle(ink.accent)
                HStack(spacing: 2) {
                    ForEach(0..<60, id: \.self) { mark in
                        Rectangle().fill(mark < minute ? ink.accent : ink.rule)
                            .frame(height: mark.isMultiple(of: 5) ? 20 : 10)
                    }
                }
                Spacer(minLength: 0)
                CoverLandscape(ink: ink).frame(maxHeight: 205)
            }
        }
    }
}

// Each shape snaps to the same grid so the scene scales with the physical panel.
private struct CoverLandscape: View {
    let ink: Ink
    var body: some View {
        Canvas { c, size in
            let w = size.width / 144, h = size.height / 58
            func box(_ x: Int, _ y: Int, _ dx: Int, _ dy: Int, _ color: Color) {
                let x0 = (CGFloat(x) * w).rounded(), y0 = (CGFloat(y) * h).rounded()
                let x1 = (CGFloat(x+dx) * w).rounded(), y1 = (CGFloat(y+dy) * h).rounded()
                c.fill(Path(CGRect(x: x0, y: y0, width: x1-x0, height: y1-y0)), with: .color(color),
                       style: FillStyle(antialiased: false))
            }
            c.fill(Path(CGRect(origin: .zero, size: size)),
                   with: .linearGradient(Gradient(colors: [ink.bg, ink.link.opacity(0.27), ink.accent.opacity(0.48)]),
                                         startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)))
            for n in 0..<54 {
                let x = (n * 79 + 4) % 144, y = (n*n*17 + 7*n + 9) % 27
                box(x,y,1,1,ink.text.opacity(0.65))
                if n % 11 == 0 {
                    box(x-1,y,3,1,ink.link)
                    box(x,y-1,1,3,ink.link)
                }
            }
            for j in -10...10 {
                let half = Int(sqrt(Double(110 - j*j)))
                box(106-half,17+j,2*half,1,ink.accent)
            }
            for (x,y,length) in [(6,14,23),(30,21,18),(86,19,23),(110,23,22)] {
                box(x,y,length,2,ink.bar)
                box(x+5,y-2,7,2,ink.bar)
                box(x+2,y+2,length-6,1,ink.link.opacity(0.65))
            }
            for (x,peak) in [(6,23),(37,14),(82,24),(124,17)] {
                for y in peak..<56 {
                    let side = (y-peak)*4/3
                    box(x-side,y,side+1,1,ink.rule)
                    box(x+1,y,side,1,ink.bar)
                    if y-peak < 5 { box(x-side,y,side+2,1,ink.link.opacity(0.65)) }
                }
            }
            for x in 0..<144 {
                let y = 42 + Int(sin(Double(x)/15)*4)
                box(x,y,1,58-y,ink.bg)
                if x % 2 == 0 { box(x,y-1,2,1,ink.accent.opacity(0.6)) }
            }
            func pine(_ x: Int, _ y: Int, _ r: Int) {
                box(x-1,y-4*r,2,4*r,ink.bg)
                for tier in 0..<3 {
                    for k in 0...r+tier {
                        box(x-k,y-4*r+tier*r+k,2*k+1,1,ink.bg)
                        if k > 1 { box(x-k,y-4*r+tier*r+k,1,1,ink.link.opacity(0.6)) }
                    }
                }
            }
            for (x,r) in [(0,7),(10,5),(22,7),(33,4),(75,4),(85,5),(93,3),(121,4),(132,7),(143,9)] {
                pine(x,51,r)
            }
            // Cabin, lit windows and chimney.
            box(43,34,23,12,ink.bg)
            box(60,24,3,9,ink.bg)
            for i in 0...10 {
                box(54-i,24+i,i*2+4,1,ink.bg)
                box(53-i,24+i,3,1,ink.accent)
                box(57+i,24+i,2,1,ink.link)
            }
            for x in [46,50,60] {
                box(x,37,3,4,ink.palette[2])
                box(x,39,3,1,ink.bg)
            }
            box(54,30,3,3,ink.palette[2])
            box(55,38,3,7,ink.link.opacity(0.5))
            for i in 0...4 { box(56+i*i,46+2*i,4+i,1,ink.accent.opacity(0.55)) }
            for i in 0..<7 { box(61+i/2,22-2*i,2,1,ink.dim.opacity(0.6)) }
        }
        .accessibilityHidden(true)
    }
}

private struct CoverBeetle: View {
    let ink: Ink
    var body: some View {
        Canvas { ctx, size in
            let palette: [Color] = [ink.bg, ink.text, ink.accent, ink.link, ink.palette[2], ink.alert, ink.bar]
            let beetle = [
                "    1    ","   12  1 ","  122 12 ","  123122 ","  12322  ","   123  0",
                " 1  00111","  1012222","   024112","  0012333"," 03000000","030122221",
                "0 0212233","  0122336"," 00223366","020223664","0 0223664"," 03023666",
                " 03 02336"," 0   0223"," 0    000"
            ]
            let unit = min(size.width / 20, size.height / 21)
            for (row, line) in beetle.enumerated() {
                for (col, pixel) in line.enumerated() {
                    guard let n = pixel.wholeNumberValue else { continue }
                    for pos in [col,17-col] {
                        let x = size.width/2 + CGFloat(pos-9)*unit
                        let y = size.height/2 + (CGFloat(row)-10.5)*unit
                        ctx.fill(Path(CGRect(x:x, y:y, width:unit, height:unit)), with: .color(palette[n]),
                                 style: FillStyle(antialiased: false))
                    }
                }
            }
        }.accessibilityHidden(true)
    }
}

struct OuterSettings: View {
    let session: Session
    @Environment(\.dismiss) private var dismiss
    @Environment(\.ink) private var ink
    @AppStorage("outer.theme") private var themeChoice = ""
    @AppStorage("outer.compact") private var compact = false
    @Binding var selection: OuterMode?
    private var mode: OuterMode { selection ?? session.outerSelection }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("7CLI /outer").bold()
                Spacer()
                Text("[\(session.outerMode.rawValue)]").foregroundStyle(ink.accent)
                Button("Close") { dismiss() }.frame(minHeight: 48)
            }.padding(.horizontal).background(ink.bar)
            GeometryReader { proxy in
                let wide = proxy.size.width >= 550
                let layout = wide ? AnyLayout(HStackLayout(spacing: 24)) : AnyLayout(VStackLayout(spacing: 16))
                ScrollView {
                    layout {
                        VStack(spacing: 10) {
                            CoverPage(page: session.outerContent(for: mode), theme: TerminalTheme(rawValue: themeChoice) ?? session.theme)
                                .frame(width: 466, height: 678)
                                .environment(\.dynamicTypeSize, .large)
                                .scaleEffect(0.5)
                                .frame(width: 233, height: 339)
                                .clipShape(.rect(cornerRadius: 22))
                                .overlay { RoundedRectangle(cornerRadius: 22).stroke(ink.rule, lineWidth: 2) }
                                .accessibilityElement(children: .ignore)
                                .accessibilityLabel("Cover preview, \(mode.rawValue)")
                            Text(mode == session.outerMode ? "SELECTED" : "PREVIEW")
                                .font(.caption.monospaced()).tracking(2).foregroundStyle(ink.dim)
                        }
                        controls
                    }.padding(18).frame(maxWidth: .infinity, minHeight: proxy.size.height)
                }
            }
            actions
        }
        .font(.subheadline.monospaced()).foregroundStyle(ink.text)
        .background(ink.bg).tint(ink.accent).preferredColorScheme(ink.scheme)
    }

    private var controls: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("COVER PAGE").font(.caption).tracking(2).foregroundStyle(ink.dim)
                Spacer()
                Menu {
                    ForEach(OuterMode.morePages) { page in
                        Button { selection = page } label: {
                            if mode == page { Label(page.rawValue.capitalized, systemImage: "checkmark") }
                            else { Text(page.rawValue.capitalized) }
                        }
                    }
                } label: {
                    HStack(spacing: 6) {
                        Text(OuterMode.morePages.contains(mode) ? mode.rawValue.capitalized : "More")
                        Image(systemName: "chevron.down")
                    }.frame(minHeight: 44)
                }.accessibilityLabel("More cover pages")
            }
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())]) {
                ForEach(OuterMode.mainPages) { page in
                    Button {
                        selection = page
                    } label: {
                        HStack {
                            Text(page.rawValue.capitalized).bold().lineLimit(1).minimumScaleFactor(0.72)
                            Spacer()
                            if mode == page { Image(systemName: "checkmark") }
                        }
                        .foregroundStyle(mode == page ? ink.bg : ink.text)
                        .padding(.horizontal, 12).frame(minHeight: 44)
                        .background(mode == page ? ink.accent : ink.bar, in: .rect(cornerRadius: 8))
                    }.accessibilityAddTraits(mode == page ? .isSelected : [])
                }
            }
            Text(mode.detail).foregroundStyle(ink.dim).fixedSize(horizontal: false, vertical: true)
            if mode.showsLayerHUD {
                Text("Fishing appears automatically. Open Album → Tide Pools in Layer to track the next tide change.")
                    .font(.footnote).foregroundStyle(ink.link).fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                Text("Cover theme")
                Spacer()
                Picker("Cover theme", selection: $themeChoice) {
                    Text("Match app").tag("")
                    ForEach(TerminalTheme.allCases, id: \.self) { theme in
                        Text(theme.title).tag(theme.rawValue)
                    }
                }.labelsHidden().pickerStyle(.menu)
            }.frame(minHeight: 44)
            if mode == .auto || mode == .chat || mode == .play {
                Toggle("Compact chat", isOn: $compact)
            }
        }
    }

    private var actions: some View {
        VStack(spacing: 6) {
            if session.outerMode == .off {
                Text("Anyone facing you can see the cover. The rear camera runs while unfolded and active. No camera image is shown, saved or sent.")
                    .font(.caption.monospaced()).foregroundStyle(ink.dim)
            }
            if session.outerMode == .off || mode != session.outerMode {
                Button {
                    session.outerMode = mode
                    dismiss()
                } label: {
                    Text(session.outerMode == .off ? "Enable camera and cover" : "Show " + mode.rawValue.capitalized + " on cover")
                        .bold().foregroundStyle(ink.bg).frame(maxWidth: .infinity, minHeight: 48)
                        .background(ink.accent, in: .rect(cornerRadius: 8))
                }
            }
            if session.outerMode != .off {
                Button {
                    session.requestOuter(.off)
                    dismiss()
                } label: {
                    Text("Turn off Outer").foregroundStyle(ink.alert).frame(maxWidth: .infinity, minHeight: 44)
                }
            }
        }.padding(.horizontal, 18).padding(.vertical, 8).background(ink.bar)
    }
}
