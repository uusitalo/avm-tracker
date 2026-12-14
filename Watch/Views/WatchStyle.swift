import SwiftUI
import WatchKit

extension Team {
    var color: Color {
        switch self {
        case .none: return .gray
        case .red: return .red
        case .yellow: return .yellow
        case .blue: return .blue
        }
    }
}

extension MarkerType {
    var color: Color {
        switch self {
        case .hit: return .red
        case .kill: return .orange
        case .highlight: return .yellow
        case .note: return .teal
        case .fish: return .green
        case .bite: return .cyan
        }
    }
}

enum ZoneColor {
    static func color(bpm: Double, maxHR: Double) -> Color {
        switch HRZones.zone(bpm: bpm, maxHR: maxHR) {
        case 0: return .gray
        case 1: return .blue
        case 2: return .green
        case 3: return .yellow
        case 4: return .orange
        default: return .red
        }
    }
}

/// Double tap (Series 9 / Ultra 2 and newer, watchOS 11+) presses this button.
struct PrimaryActionShortcut: ViewModifier {
    func body(content: Content) -> some View {
        if #available(watchOS 11.0, *) {
            content.handGestureShortcut(.primaryAction)
        } else {
            content
        }
    }
}

// MARK: - (1.6.0) the new look: shared pieces

enum WatchLook {
    static let zoneColors: [Color] = [.gray, .blue, .green, .yellow, .orange, .red]

    static func zoneColor(_ z: Int) -> Color { zoneColors[max(0, min(5, z))] }

    /// A soft glow of a colour behind a page.
    static func backdrop(_ color: Color) -> some View {
        LinearGradient(colors: [color.opacity(0.35), color.opacity(0.08), .black], startPoint: .top, endPoint: .bottom)
            .ignoresSafeArea()
    }
}

/// Five segments, the current zone lit, a dot where the heart rate is inside it.
struct ZoneBar: View {
    let bpm: Double
    let maxHR: Double

    var body: some View {
        let z = HRZones.zone(bpm: bpm, maxHR: maxHR)
        GeometryReader { geo in
            let w = (geo.size.width - 8) / 5
            ZStack(alignment: .leading) {
                HStack(spacing: 2) {
                    ForEach(1...5, id: \.self) { i in
                        Capsule()
                            .fill(WatchLook.zoneColor(i).opacity(i == z ? 1 : 0.28))
                            .frame(width: w, height: i == z ? 6 : 4)
                    }
                }
                if bpm > 0, maxHR > 0 {
                    let f = bpm / maxHR
                    let pos = max(0, min(1, (f - 0.5) / 0.5))
                    Circle().fill(.white).frame(width: 7, height: 7)
                        .shadow(color: .black.opacity(0.6), radius: 1)
                        .offset(x: pos * (geo.size.width - 7))
                }
            }
            .frame(height: 8)
        }
        .frame(height: 8)
    }
}

/// The last minutes of heart rate as a small line with a soft fill.
struct HRSparkline: View {
    let points: [(t: Double, bpm: Double)]
    let color: Color

    var body: some View {
        Canvas { ctx, size in
            guard points.count > 1, let lo0 = points.map(\.bpm).min(), let hi0 = points.map(\.bpm).max(),
                  let t0 = points.first?.t, let t1 = points.last?.t, t1 > t0 else { return }
            let lo = lo0 - 5, hi = max(hi0 + 5, lo + 20)
            func pt(_ p: (t: Double, bpm: Double)) -> CGPoint {
                CGPoint(x: (p.t - t0) / (t1 - t0) * size.width, y: size.height - (p.bpm - lo) / (hi - lo) * size.height)
            }
            var line = Path()
            line.move(to: pt(points[0]))
            for p in points.dropFirst() { line.addLine(to: pt(p)) }
            var area = line
            area.addLine(to: CGPoint(x: size.width, y: size.height))
            area.addLine(to: CGPoint(x: 0, y: size.height))
            area.closeSubpath()
            ctx.fill(area, with: .linearGradient(Gradient(colors: [color.opacity(0.45), color.opacity(0)]),
                                                 startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)))
            ctx.stroke(line, with: .color(color), style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
            if let last = points.last {
                let p = pt(last)
                ctx.fill(Path(ellipseIn: CGRect(x: p.x - 3, y: p.y - 3, width: 6, height: 6)), with: .color(.white))
            }
        }
    }
}

/// A small rounded chip: icon + value.
struct StatChip: View {
    let icon: String
    let value: String
    var color: Color = .white

    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: icon).font(.system(size: 10, weight: .bold)).foregroundStyle(color)
            Text(tr(value)).font(.system(size: 13, weight: .semibold, design: .rounded)).monospacedDigit()
                .lineLimit(1).minimumScaleFactor(0.7)
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 4)
        .frame(maxWidth: .infinity)
        .background { ChamferShape(cut: 4).fill(Color.white.opacity(0.12)) }
    }
}

/// A big round control like the Workout app's.
struct RoundControl: View {
    let title: String
    let icon: String
    let color: Color
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.system(size: 22, weight: .bold))
                    .foregroundStyle(color)
                    .frame(width: 50, height: 46)
                    .background { TechPlate(accent: color, cut: 8) }
                Text(tr(title)).font(.caption2).foregroundStyle(.secondary)
            }
        }
        .buttonStyle(.plain)
    }
}

// MARK: - (1.8.0) Liquid Glass on watchOS 26 (the look before stays on watchOS 10–11)
//
// Glass only on the functional layer: buttons, marker tiles, controls and the GPS chip over the map. The numbers, the
// heart-rate line, the stat chips and the info cards are content and keep plain fills.

/// Groups nearby custom glass so it renders together (watchOS 26+); plain content earlier.
struct GlassGroup<Content: View>: View {
    var spacing: CGFloat = 6
    @ViewBuilder var content: Content

    var body: some View {
        if #available(watchOS 26.0, *) {
            GlassEffectContainer(spacing: spacing) { content }
        } else {
            content
        }
    }
}

extension View {
    /// The primary action of a page: tinted Liquid Glass on watchOS 26+, the bordered tinted button before.
    @ViewBuilder
    func primaryGlassButton(_ tint: Color) -> some View {
        if #available(watchOS 26.0, *) {
            self.buttonStyle(.glassProminent).tint(tint)
        } else {
            self.tint(tint)
        }
    }

    /// A secondary button: Liquid Glass on watchOS 26+, unchanged before.
    @ViewBuilder
    func secondaryGlassButton() -> some View {
        if #available(watchOS 26.0, *) {
            self.buttonStyle(.glass)
        } else {
            self
        }
    }

    /// A custom tappable shape (inside a `.plain` button): interactive glass on watchOS 26+, the given fill before.
    @ViewBuilder
    func glassTile<S: Shape>(_ shape: S, fallback: Color) -> some View {
        if #available(watchOS 26.0, *) {
            self.glassEffect(.regular, in: shape)      // (1.28.3) not .interactive(): it could hold on to a swipe
        } else {
            self.background(shape.fill(fallback))
        }
    }
}

/// (1.9.0) Time in each heart-rate zone as one segmented bar (the summary).
struct WatchZoneStrip: View {
    let zoneSeconds: [Double]

    var body: some View {
        let total = max(1, zoneSeconds.reduce(0, +))
        GeometryReader { geo in
            HStack(spacing: 2) {
                ForEach(zoneSeconds.indices, id: \.self) { z in
                    if zoneSeconds[z] / total > 0.01 {
                        Capsule().fill(WatchLook.zoneColor(z))
                            .frame(width: max(3, (geo.size.width - 10) * zoneSeconds[z] / total))
                    }
                }
            }
        }
        .frame(height: 7)
        .accessibilityLabel("Time in heart-rate zones")
    }
}

// MARK: - (1.11.0) glass everywhere on the recording page, the live heartbeat behind it

extension View {
    /// A small capsule: Liquid Glass on watchOS 26, a soft fill before.
    @ViewBuilder
    func glassChip() -> some View {
        if #available(watchOS 26.0, *) {
            self.glassEffect(.regular, in: Capsule())
        } else {
            self.background { Capsule().fill(Color.white.opacity(0.12)) }
        }
    }

    /// The quick-marker button: clear glass with no team chosen, glass tinted in the team's colour with one.
    @ViewBuilder
    func quickGlassButton(team: Color?) -> some View {
        if #available(watchOS 26.0, *) {
            if let team {
                self.buttonStyle(.glassProminent).tint(team.opacity(0.8))
            } else {
                self.buttonStyle(.glass)
            }
        } else {
            if let team { self.tint(team) } else { self }
        }
    }
}

/// Icon + value on a glass capsule.
struct GlassStat: View {
    let icon: String
    let value: String
    var color: Color = .white

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: icon).font(.system(size: 11, weight: .bold)).foregroundStyle(color)
            Text(tr(value)).font(.system(size: 14, weight: .semibold, design: .rounded)).monospacedDigit()
                .foregroundStyle(.primary).lineLimit(1).minimumScaleFactor(0.7)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity)
        .glassChip()
    }
}

/// The live heartbeat: an ECG-style line that runs across the whole screen at your heart rate, with the last
/// five minutes' trend as a faint fill under it. Stops when the screen dims (battery).
struct HeartbeatBackdrop: View {
    let bpm: Double
    let color: Color
    let trend: [(t: Double, bpm: Double)]
    var active = true                    // (1.19.1) false: the page is off screen – no drawing
    @Environment(\.isLuminanceReduced) private var dimmed
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        // (1.17.0) Settings › Power › Live heartbeat off: the line stands still (no 24-times-a-second drawing)
        TimelineView(.animation(minimumInterval: 1.0 / 24.0, paused: !active || dimmed || reduceMotion || bpm <= 0 || !WatchSettings.liveHeartbeat)) { ctx in
            Canvas { g, size in
                let w = size.width, h = size.height
                // the trend: a faint area along the bottom
                if trend.count > 1, let lo0 = trend.map(\.bpm).min(), let hi0 = trend.map(\.bpm).max(),
                   let t0 = trend.first?.t, let t1 = trend.last?.t, t1 > t0 {
                    let lo = lo0 - 5, hi = max(hi0 + 5, lo + 25)
                    var area = Path()
                    area.move(to: CGPoint(x: 0, y: h))
                    for p in trend {
                        area.addLine(to: CGPoint(x: (p.t - t0) / (t1 - t0) * w, y: h - (p.bpm - lo) / (hi - lo) * h * 0.32))
                    }
                    area.addLine(to: CGPoint(x: w, y: h))
                    area.closeSubpath()
                    g.fill(area, with: .linearGradient(Gradient(colors: [color.opacity(0.28), color.opacity(0.02)]),
                                                       startPoint: CGPoint(x: 0, y: h * 0.68), endPoint: CGPoint(x: 0, y: h)))
                }
                // the beat: three seconds of trace, newest at the right
                let mid = h * 0.52, amp = h * 0.2
                let now = ctx.date.timeIntervalSinceReferenceDate
                let rate = max(0, bpm) / 60
                var line = Path()
                let steps = Int(w / 1.5)
                for i in 0...max(1, steps) {
                    let x = Double(i) / Double(max(1, steps)) * w
                    let tau = now - (1 - x / w) * 3
                    let y = mid - (rate > 0 ? HeartbeatBackdrop.wave(tau * rate) : 0) * amp
                    if i == 0 { line.move(to: CGPoint(x: x, y: y)) } else { line.addLine(to: CGPoint(x: x, y: y)) }
                }
                let fade = Gradient(stops: [.init(color: color.opacity(0), location: 0), .init(color: color.opacity(0.35), location: 0.45),
                                            .init(color: color.opacity(0.85), location: 1)])
                g.stroke(line, with: .linearGradient(fade, startPoint: .zero, endPoint: CGPoint(x: w, y: 0)),
                         style: StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round))
                // the glowing head of the trace
                let headY = mid - (rate > 0 ? HeartbeatBackdrop.wave(now * rate) : 0) * amp
                g.fill(Path(ellipseIn: CGRect(x: w - 5, y: headY - 3, width: 6, height: 6)), with: .color(color))
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// One heartbeat, phase 0…1 → −0.3…1 (P bump, the QRS spike, T bump).
    static func wave(_ phase: Double) -> Double {
        let p = phase - phase.rounded(.down)
        func bump(_ c: Double, _ wd: Double, _ a: Double) -> Double {
            let d = (p - c) / wd
            return a * exp(-d * d)
        }
        return bump(0.18, 0.035, 0.12) + bump(0.305, 0.012, -0.18) + bump(0.33, 0.014, 1.0) + bump(0.36, 0.014, -0.28) + bump(0.56, 0.06, 0.22)
    }
}

// MARK: - (1.13.0) the stop countdown, big on the screen

/// Counts 5…0 before a round or the recording is stopped; shown over every page.
final class StopCountdown: ObservableObject {
    static let shared = StopCountdown()
    @Published var count: Int?
    @Published var title = ""
    @Published var cancellable = false      // true: started with the End button (tap Cancel); false: while holding the big button
    private var task: Task<Void, Never>?

    /// The End button: counts by itself, Cancel stops it.
    @MainActor func run(title: String, then action: @escaping () -> Void) {
        task?.cancel()
        self.title = title
        cancellable = true
        task = Task { @MainActor in
            for n in stride(from: 5, through: 1, by: -1) {
                self.count = n
                WKInterfaceDevice.current().play(.click)
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                if Task.isCancelled { return }
            }
            self.count = nil
            action()
        }
    }

    @MainActor func cancel() {
        task?.cancel()
        task = nil
        count = nil
    }

    // (1.36.2) "End & save?" after holding the big button: the hold alone ends nothing.
    @Published var asking = false
    @Published var armed = false            // touches count only after a second, so the finger that held cannot answer
    private var onYes: (() -> Void)?
    private var askTask: Task<Void, Never>?

    /// Asks before ending. No answer in 12 seconds: the recording goes on.
    @MainActor func ask(then action: @escaping () -> Void) {
        askTask?.cancel()
        onYes = action
        armed = false
        asking = true
        WKInterfaceDevice.current().play(.notification)
        askTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_000_000_000)
            if Task.isCancelled { return }
            self.armed = true
            try? await Task.sleep(nanoseconds: 11_000_000_000)
            if Task.isCancelled { return }
            self.asking = false
            self.onYes = nil
        }
    }

    @MainActor func answer(_ yes: Bool) {
        askTask?.cancel()
        askTask = nil
        let action = onYes
        onYes = nil
        asking = false
        if yes { action?() }
    }
}

struct StopCountdownOverlay: View {
    @ObservedObject private var stop = StopCountdown.shared

    var body: some View {
        if stop.asking {
            // (1.36.2) the question after a hold: End & save is its own, smaller button at the top; Keep recording is the big one
            ZStack {
                Color.black.ignoresSafeArea()
                VStack(spacing: 8) {
                    Text("End & save?").font(Tech.mono(14, .heavy)).textCase(.uppercase).foregroundStyle(.red)
                    Button { stop.answer(true) } label: {
                        Label("End & save", systemImage: "stop.fill").font(Tech.mono(13, .heavy)).textCase(.uppercase)
                            .frame(maxWidth: .infinity).padding(.vertical, 9)
                            .background { ChamferShape(cut: 7).fill(Color.red.opacity(0.30)) }
                            .overlay { ChamferShape(cut: 7).stroke(Color.red, lineWidth: 1) }
                    }
                    .buttonStyle(.plain)
                    Button { stop.answer(false) } label: {
                        Text("Keep recording").font(Tech.mono(14, .heavy)).textCase(.uppercase)
                            .frame(maxWidth: .infinity).padding(.vertical, 18)
                            .background { ChamferShape(cut: 8).fill(Color.white.opacity(0.12)) }
                            .overlay { ChamferShape(cut: 8).stroke(Color.white.opacity(0.45), lineWidth: 1) }
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 8)
            }
            .allowsHitTesting(stop.armed)
            .transition(.opacity)
        } else if let n = stop.count {
            ZStack {
                Color.black.ignoresSafeArea()
                VStack(spacing: 2) {
                    Text(tr(stop.title)).font(Tech.mono(13, .heavy)).textCase(.uppercase).foregroundStyle(.secondary)
                    Text("\(n)")
                        .font(Tech.mono(84, .heavy))
                        .monospacedDigit()
                        .foregroundStyle(.red)
                        .contentTransition(.numericText(countsDown: true))
                    if stop.cancellable {
                        Button { stop.cancel() } label: {
                            Text("Cancel").font(Tech.mono(13, .heavy)).textCase(.uppercase)
                                .padding(.horizontal, 18).padding(.vertical, 8)
                                .background { ChamferShape(cut: 7).fill(Color.white.opacity(0.10)) }
                                .overlay { ChamferShape(cut: 7).stroke(Color.white.opacity(0.35), lineWidth: 1) }
                        }
                        .buttonStyle(.plain)
                    } else {
                        Text("Let go to cancel").font(.caption2).foregroundStyle(.secondary)
                    }
                }
            }
            .allowsHitTesting(stop.cancellable)
            .transition(.opacity)
        }
    }
}

// MARK: - (1.35.4) GAME ON: 1 · 2 · 3 · ARM:ed

/// Counts 1, 2, 3 big on the screen when a round is started with GAME ON, then shows the ARM logo ("ARM:ed") as the
/// round begins. A tap during the count cancels it. Settings › Game › Start countdown turns it off.
final class ArmCountdown: ObservableObject {
    static let shared = ArmCountdown()
    /// 1, 2, 3 while counting; 4 = armed (the round has started)
    @Published var step: Int?
    private var task: Task<Void, Never>?

    /// `ready` says whether a round can start right now (1.35.5): if it cannot – the session is still starting –
    /// nothing is counted, so the screen never says ARM:ed without a round.
    @MainActor func run(ready: @escaping () -> Bool = { true }, then start: @escaping () -> Void) {
        guard WatchSettings.startCountdown else { start(); return }
        guard step == nil else { return }          // already counting
        guard ready() else { WKInterfaceDevice.current().play(.failure); return }
        task = Task { @MainActor in
            for n in 1...3 {
                withAnimation(.easeOut(duration: 0.15)) { self.step = n }
                WKInterfaceDevice.current().play(.click)
                try? await Task.sleep(nanoseconds: 800_000_000)
                if Task.isCancelled { return }
            }
            guard ready() else {                     // the session ended or stopped during the count
                self.step = nil; self.task = nil
                WKInterfaceDevice.current().play(.failure)
                return
            }
            start()                                  // the round starts exactly when the screen says ARM:ed
            withAnimation(.spring(duration: 0.3)) { self.step = 4 }
            try? await Task.sleep(nanoseconds: 1_300_000_000)
            withAnimation(.easeIn(duration: 0.25)) { self.step = nil }
            self.task = nil
        }
    }

    @MainActor func cancel() {
        guard let s = step, s < 4 else { return }   // once armed the round is on
        task?.cancel()
        task = nil
        step = nil
        WKInterfaceDevice.current().play(.failure)
    }
}

/// (1.35.4) Airsoft Rental Matriarkka's look: its cyan, and the open bracket frame of its logo.
enum ArmLook {
    static let cyan = Color(red: 0, green: 1, blue: 1)
}

/// The frame of the ARM logo: a line along the top and down the left, another along the bottom and up the right,
/// open at the top-right and bottom-left corners.
struct ArmFrame: Shape {
    var gap: CGFloat = 9
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.maxY - gap))
        p.addLine(to: CGPoint(x: r.minX, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX - gap, y: r.minY))
        p.move(to: CGPoint(x: r.maxX, y: r.minY + gap))
        p.addLine(to: CGPoint(x: r.maxX, y: r.maxY))
        p.addLine(to: CGPoint(x: r.minX + gap, y: r.maxY))
        return p
    }
}

struct ArmCountdownOverlay: View {
    @ObservedObject private var arm = ArmCountdown.shared
    private let cyan = ArmLook.cyan

    var body: some View {
        if let n = arm.step {
            ZStack {
                Color.black.ignoresSafeArea()
                if n < 4 {
                    VStack(spacing: 0) {
                        Text("GAME ON").font(Tech.mono(12, .heavy)).foregroundStyle(Tech.dim)
                        Text("\(n)")
                            .font(Tech.mono(92, .heavy)).monospacedDigit()
                            .foregroundStyle(Tech.orange)
                            .contentTransition(.numericText())
                            .id(n)
                            .transition(.scale(scale: 1.5).combined(with: .opacity))
                        HStack(spacing: 5) {
                            ForEach(1...3, id: \.self) { i in
                                ChamferShape(cut: 2).fill(i <= n ? Tech.orange : Color.white.opacity(0.15)).frame(width: 26, height: 6)
                            }
                        }
                        Text("Tap to cancel").font(.caption2).foregroundStyle(.secondary).padding(.top, 8)
                    }
                } else {
                    VStack(spacing: 6) {
                        HStack(alignment: .lastTextBaseline, spacing: 2) {
                            Image("ARMLogo").resizable().scaledToFit().frame(width: 96)
                                .alignmentGuide(.lastTextBaseline) { d in d[.bottom] - d.height * 0.2 }
                            Text(verbatim: ":ed").font(.system(size: 30, weight: .heavy)).foregroundStyle(cyan)
                        }
                        .shadow(color: cyan.opacity(0.55), radius: 10)
                        Text("GAME ON").font(Tech.mono(13, .heavy)).foregroundStyle(.green)
                    }
                    .transition(.scale(scale: 0.6).combined(with: .opacity))
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Armed. Game on.")
                }
            }
            .contentShape(Rectangle())
            .onTapGesture { arm.cancel() }
            .transition(.opacity)
        }
    }
}

// MARK: - (1.18.1) double-tap the screen = Highlight

/// A double tap anywhere on the recording page (not on a button) does what Settings › Double-tap screen says (1.31.0):
/// Highlight (as before), Hit, Kill, Note, the big button's action, or nothing – with its symbol big for a moment.
struct DoubleTapHighlight: ViewModifier {
    @EnvironmentObject private var manager: WorkoutManager
    @AppStorage(WatchSettings.Keys.screenDoubleTapAction) private var action = WatchSettings.screenDoubleTapAction
    @AppStorage(WatchSettings.Keys.doubleTap) private var quick = MarkerType.highlight.rawValue
    @State private var flash: (symbol: String, color: Color)?

    func body(content: Content) -> some View {
        content
            .contentShape(Rectangle())
            .onTapGesture(count: 2) {
                guard action != "off", manager.phase == .running || manager.phase == .paused else { return }
                if action == "big" {
                    if manager.activity.isAirsoft && !manager.inRound {
                        if WatchSettings.startCountdown {
                            ArmCountdown.shared.run(ready: { manager.canToggleRound }) { manager.toggleRound() }      // (1.35.4) 1 · 2 · 3 · ARM:ed
                        } else {
                            manager.toggleRound()
                            show("play.fill", .green)
                        }
                    } else {
                        let q = manager.activity == .fishing ? MarkerType.fish : (MarkerType(rawValue: quick) ?? .highlight)
                        manager.mark(q, by: "screen-double-tap")
                        show(q.symbol, q.color)
                    }
                } else {
                    let m = MarkerType(rawValue: action) ?? .highlight
                    manager.mark(m, by: "screen-double-tap")
                    show(m.symbol, m.color)
                }
            }
            .overlay {
                if let f = flash {
                    Image(systemName: f.symbol)
                        .font(.system(size: 64, weight: .bold))
                        .foregroundStyle(f.color)
                        .shadow(color: .black.opacity(0.6), radius: 6)
                        .transition(.scale.combined(with: .opacity))
                        .allowsHitTesting(false)
                }
            }
    }

    private func show(_ symbol: String, _ color: Color) {
        withAnimation(.easeOut(duration: 0.15)) { flash = (symbol, color) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) { withAnimation(.easeIn(duration: 0.3)) { flash = nil } }
    }
}

extension View {
    func doubleTapHighlight() -> some View { modifier(DoubleTapHighlight()) }
}

// MARK: - (1.35.0) the technical look: angled plates, monospace readouts, AVM orange

enum Tech {
    static let orange = Color(red: 1, green: 0.54, blue: 0)
    static let plateTop = Color(red: 0.115, green: 0.125, blue: 0.14)
    static let plateBottom = Color(red: 0.08, green: 0.085, blue: 0.1)
    static let dim = Color(red: 0.42, green: 0.44, blue: 0.48)
    static func mono(_ size: CGFloat, _ weight: Font.Weight = .medium) -> Font { .system(size: size, weight: weight, design: .monospaced) }
}

/// A plate with two cut corners (top left, bottom right).
struct ChamferShape: Shape {
    var cut: CGFloat = 8
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.minX + cut, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.maxY - cut))
        p.addLine(to: CGPoint(x: r.maxX - cut, y: r.maxY))
        p.addLine(to: CGPoint(x: r.minX, y: r.maxY))
        p.addLine(to: CGPoint(x: r.minX, y: r.minY + cut))
        p.closeSubpath()
        return p
    }
}

/// Graphite plate, a colour stripe on the left edge, a thin light line on top.
struct TechPlate: View {
    var accent: Color = Tech.dim
    var cut: CGFloat = 8
    var flash: Double = 0
    var body: some View {
        ChamferShape(cut: cut)
            .fill(LinearGradient(colors: [Tech.plateTop, Tech.plateBottom], startPoint: .top, endPoint: .bottom))
            .overlay(alignment: .leading) { Rectangle().fill(accent).frame(width: 3) }
            .overlay(alignment: .top) { Rectangle().fill(Color.white.opacity(0.16)).frame(height: 1) }
            .overlay { ChamferShape(cut: cut).fill(accent.opacity(flash)) }
            .clipShape(ChamferShape(cut: cut))
    }
}

/// A solid colour plate with fine vertical lines: the main button of a page.
struct TechHero: View {
    var color: Color = Tech.orange
    var cut: CGFloat = 12
    var body: some View {
        ChamferShape(cut: cut)
            .fill(color)
            .overlay {
                Canvas { ctx, size in
                    var x: CGFloat = 0
                    while x < size.width {
                        ctx.fill(Path(CGRect(x: x, y: 0, width: 1, height: size.height)), with: .color(.black.opacity(0.09)))
                        x += 7
                    }
                }
            }
            .overlay { LinearGradient(colors: [.white.opacity(0.22), .clear, .black.opacity(0.1)], startPoint: .top, endPoint: .bottom) }
            .clipShape(ChamferShape(cut: cut))
    }
}

extension View {
    /// A settings row on its own plate.
    func techRow(_ accent: Color = Tech.dim) -> some View {
        listRowBackground(TechPlate(accent: accent, cut: 7).padding(.vertical, 1))
    }
}

/// "// UNIT" style section header.
extension Color {
    /// (1.35.4) true when white text reads better than black on this colour (dark red, navy, dark green…)
    var isDarkPlate: Bool {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        guard UIColor(self).getRed(&r, green: &g, blue: &b, alpha: &a) else { return false }
        return 0.2126 * r + 0.7152 * g + 0.0722 * b < 0.30
    }
}

struct TechHeader: View {
    let text: LocalizedStringKey
    init(_ text: LocalizedStringKey) { self.text = text }
    var body: some View {
        HStack(spacing: 3) {
            Text("//")
            Text(text).textCase(.uppercase)
        }
        .font(Tech.mono(10)).foregroundStyle(Tech.dim)
    }
}
